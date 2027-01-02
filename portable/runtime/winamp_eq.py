"""Optional, player-local desktop EQ. The decoder and transport remain in AudioEngine."""
import ctypes as ct
from pathlib import Path
import sys

from PySide6.QtCore import QObject, Property, QTimer, Signal, Slot


class Filters:
    def __init__(self):
        filename = {"win32":"winamp_eq.dll", "darwin":"media.dylib"}.get(sys.platform, "libwinamp_eq.so")
        lib = self.lib = ct.CDLL(str(Path(__file__).with_name(filename)))
        lib.winampCreate.argtypes = []
        lib.winampCreate.restype = ct.c_void_p
        lib.winampFree.argtypes = [ct.c_void_p]
        lib.winampFree.restype = None
        lib.winampSet.argtypes = [ct.c_void_p, ct.POINTER(ct.c_int), ct.c_int]
        lib.winampSet.restype = None
        lib.winampProcess.argtypes = [ct.c_void_p, ct.c_char_p, ct.c_int, ct.c_void_p, ct.c_void_p]
        lib.winampProcess.restype = ct.c_int
        self.state = lib.winampCreate()
        if not self.state:
            raise MemoryError

    def close(self):
        if self.state:
            self.lib.winampFree(self.state)
            self.state = None

    def set(self, gains, balance):
        if not self.state or len(gains) != 11 or any(abs(v)>12 for v in gains) or abs(balance)>100:
            raise ValueError("Invalid EQ levels")
        self.lib.winampSet(self.state, (ct.c_int*11)(*gains), balance)

    def process(self, pcm):
        if not self.state or len(pcm)%4 or len(pcm)>96000:
            raise ValueError("Invalid EQ packet")
        out = ct.create_string_buffer(len(pcm))
        meter = ct.create_string_buffer(len(pcm)+8)
        frames = self.lib.winampProcess(self.state, pcm, len(pcm)//4, out, meter)
        return out.raw, meter.raw[:frames*4]


class DesktopEQ(QObject):
    changed = Signal()

    def __init__(self, audio):
        super().__init__(audio)
        self.audio = audio
        self._enabled = False
        self._message = ""
        self.levels = [0]*11
        self.balance = 0
        self.sink = self.tap = self.filters = self.device = None
        self.queue = bytearray()
        self.pump = QTimer(self, interval=8)
        self.pump.timeout.connect(self.flush)
        self.watch = QTimer(self, interval=2000, singleShot=True)
        self.watch.timeout.connect(self.timeout)
        self.paused = False
        self.frames = 0

    @Property(bool, notify=changed)
    def engaged(self):
        return self._enabled

    @Property(str, notify=changed)
    def message(self):
        return self._message

    @Slot(bool, "QVariantList", int)
    def configure(self, on, gains, balance):
        if not on:
            self.off()
            return
        try:
            values = [int(value) for value in gains]
            if len(values)!=11 or any(abs(v)>12 for v in values) or abs(balance)>100:
                raise ValueError
        except (ValueError, TypeError, OverflowError):
            self.off("Invalid equalizer settings")
            return
        self.levels, self.balance = values, balance
        if self.filters:
            self.filters.set(values, balance)
            return
        self._enabled, self._message = True, ""
        self.mount()
        self.changed.emit()

    def mount(self):
        a = self.audio
        if not self._enabled or not a.player or self.tap:
            return
        from PySide6.QtMultimedia import QAudioBufferOutput, QAudioFormat, QAudioSink
        try:
            self.filters = Filters()
            self.filters.set(self.levels, self.balance)
            fmt = QAudioFormat()
            fmt.setChannelCount(2)
            fmt.setSampleRate(48000)
            fmt.setSampleFormat(QAudioFormat.Int16)
            device = a.output.device()
            if device.isNull() or not device.isFormatSupported(fmt):
                self.off("EQ requires a 48 kHz stereo output")
                return
            self.sink = QAudioSink(device, fmt, self)
            self.sink.setBufferSize(48000)  # 250 ms capacity, no prefill
            self.sync_volume()
            self.device = self.sink.start()
            if not self.device:
                self.off("Could not open EQ output")
                return
            a.output.volumeChanged.connect(self.sync_volume)
            a.output.mutedChanged.connect(self.sync_volume)
            a.output.deviceChanged.connect(self.device_changed)
            self.tap = QAudioBufferOutput(fmt, a.player)
            self.tap.audioBufferReceived.connect(a.on_buffer)
            self.frames = 0
            # Only one path may feed the speakers. Keep the original output
            # object as the authority for the current volume and mute state.
            # Set the tap first. Removing an output posts its destruction
            # to Qt's renderer, which may need the GIL during disconnect.
            # Never block waiting for that renderer immediately afterward.
            a.player.setAudioBufferOutput(self.tap)
            a.player.setAudioOutput(None)
            self.pause(a.track.paused)
        except (AttributeError, OSError, RuntimeError, MemoryError, ValueError):
            self.off("EQ unavailable on this output")

    @Slot()
    def sync_volume(self):
        if self.sink:
            output = self.audio.output
            self.sink.setVolume(0.0 if output.isMuted() else output.volume())

    @Slot()
    def device_changed(self):
        if self.tap:
            self.off("Output changed · enable EQ to reconnect")

    def pause(self, paused):
        if not self.tap:
            return
        self.paused = paused
        if paused:
            self.watch.stop()
            self.pump.stop()
            if self.audio.track.live_url:
                self.queue.clear()
                self.sink.reset()
                self.device = None
            else:
                self.sink.suspend()
        else:
            if self.device is None:
                self.device = self.sink.start()
                if not self.device:
                    self.off("EQ output unavailable")
                    return
            elif self.sink.state().name == "SuspendedState":
                self.sink.resume()
            if self.queue:
                self.pump.start()
            self.watch.start()

    def timeout(self):
        if self.tap and not self.paused:
            if self.audio.track.done.is_set() or self.audio.track.cancelled:
                return
            if self.audio.player.playbackState() != self.audio.player.PlaybackState.PlayingState:
                self.watch.start()
                return
            self.off("EQ input stalled · original output restored")

    def accept(self, buffer):
        if self.paused or self.audio.track.cancelled or self.audio.track.done.is_set():
            return None
        if buffer.format() != self.tap.format() or buffer.byteCount()>96000 or buffer.byteCount()%4:
            self.off("Unsupported EQ format")
            return None
        self.watch.start()
        pcm, analysis = self.filters.process(bytes(buffer.constData()))
        if len(self.queue)+len(pcm)>96000:
            self.off("EQ output could not keep up")
            return None
        self.queue.extend(pcm)
        self.frames += len(pcm)//4
        self.flush()
        return analysis

    def flush(self):
        if not self.device or self.paused:
            return
        from PySide6.QtMultimedia import QtAudio
        if self.sink.error() not in (QtAudio.Error.NoError, QtAudio.Error.UnderrunError):
            self.off("EQ output interrupted")
            return
        count = min(self.sink.bytesFree(), len(self.queue))
        if count > 0:
            written = self.device.write(bytes(self.queue[:count]))
            if written < 0:
                self.off("EQ output failed")
                return
            del self.queue[:written]
        if not self.queue:
            self.pump.stop()
        elif not self.pump.isActive():
            self.pump.start()

    def detach(self, restore=False):
        self.watch.stop()
        self.pump.stop()
        self.queue.clear()
        a = self.audio
        tap, self.tap = self.tap, None
        if tap:
            a.output.volumeChanged.disconnect(self.sync_volume)
            a.output.mutedChanged.disconnect(self.sync_volume)
            a.output.deviceChanged.disconnect(self.device_changed)
        if self.sink:
            self.sink.reset()
            self.sink.deleteLater()
            self.sink = self.device = None
        if self.filters:
            self.filters.close()
            self.filters = None
        if tap:
            if a.player:
                a.player.setAudioBufferOutput(a.tap if restore else None)
                if restore:
                    a.player.setAudioOutput(a.output)
                tap.deleteLater()

    @Slot()
    def off(self, reason=""):
        self.detach(restore=True)
        self._enabled, self._message = False, reason
        self.changed.emit()
