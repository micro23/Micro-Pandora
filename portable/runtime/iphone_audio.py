"""iPhone audio transport. Only the optional spectrum display needs a Qt event loop."""
import ctypes as ct
from itertools import count
from threading import Event

from PySide6.QtCore import QObject, QTimer, Signal

from audio import download
from native_pandora import AudioControl, PandoraError


class IPhoneTrack(AudioControl):
    def __init__(self, engine, token):
        super().__init__()
        self.engine = engine
        self.token = token
        self.done = Event()
        self.failed = False
        self.progress = None

    def local_transport(self, action):
        # Leave the logical pause state and Pandora reporting to the worker.
        # Native operations are token-checked and idempotent.
        if self.cancelled or self.done.is_set():
            return
        if action in ("pause", "stop") or (action == "resume" and self.paused):
            self.engine.api.radioPause(self.token, action != "resume")

    def set_paused(self, paused):
        if not self.cancelled:
            self.paused = paused
            self.last_progress = None
            self.engine.api.radioPause(self.token, paused)

    def retire_for_next_track(self):
        # radioSelect replaces the native player, keeping the session and
        # finite background task alive across the server-confirmed handoff.
        self.cancelled = True
        self.done.set()

    def stop(self):
        self.retire_for_next_track()
        if self.engine.track is self:
            self.engine.track = None
            self.engine.api.radioSelect(0, 0)


class IPhoneAudioEngine(QObject):
    spectrum = Signal(str)
    _tokens = count(1)
    _callback = ct.CFUNCTYPE(None, ct.c_uint64, ct.c_char_p, ct.c_int64)

    def __init__(self, session_event, api=None):
        super().__init__()
        self.track = None
        self.volume = 1.0
        self.session_event = session_event
        self.api = api or ct.CDLL(None)
        self.handler = self._callback(self._event)
        for name, args, result in (
            ("registerRadioAudio", [self._callback], None),
            ("radioSelect", [ct.c_uint64, ct.c_float], None),
            ("radioPlay", [ct.c_uint64, ct.c_char_p, ct.c_size_t], None),
            ("radioPause", [ct.c_uint64, ct.c_bool], None),
            ("radioVolume", [ct.c_uint64, ct.c_float], None),
            ("radioSpectrum", [ct.POINTER(ct.c_uint8)], ct.c_bool),
            ("radioOutput", [ct.POINTER(ct.c_int)], ct.c_double),
        ):
            function = getattr(self.api, name)
            function.argtypes = args
            function.restype = result
        self.api.registerRadioAudio(self.handler)
        self.bands = (ct.c_uint8 * 56)()
        self.timer = QTimer(self)
        self.timer.setInterval(33)
        self.timer.timeout.connect(self._visualize)

    def new_track(self):
        self.track = track = IPhoneTrack(self, next(self._tokens))
        self.api.radioSelect(track.token, self.volume)
        return track

    def render(self, url, progress, *, control):
        # Same allowlist, redirect checks and size limit as the desktop player.
        data = download(url, control)
        if control.cancelled:
            return
        control.source_bytes = len(data)
        control.progress = progress
        self.api.radioPlay(control.token, data, len(data))
        del data
        control.done.wait()
        if control.failed:
            raise PandoraError("The audio decoder could not play this song.")

    def _event(self, token, event, position):
        # Called by the native main dispatch queue, never the audio render thread.
        track = self.track
        if not track or track.token != token or track.cancelled:
            return
        if event in (b"progress", b"finished", b"failed"):
            if track.done.is_set():
                return
            if position > 0 and track.progress:
                track.progress(position)
            if event != b"progress":
                track.failed = event == b"failed"
                track.done.set()
        else:
            self.session_event(track, event.decode("ascii"))

    def adjust_volume(self, name, target):
        track = self.track
        if target is not None and track and track.stream_name == name:
            self.volume = target
            self.api.radioVolume(track.token, target)
        return self.volume

    def output_description(self):
        channels = ct.c_int()
        rate = self.api.radioOutput(ct.byref(channels))
        return f"{rate / 1000:g} kHz · {channels.value} channels" if rate and channels.value else ""

    @property
    def capture(self):
        return self.timer.isActive()

    @capture.setter
    def capture(self, active):
        if active:
            self.timer.start()
        else:
            self.timer.stop()

    def _visualize(self):
        if self.api.radioSpectrum(self.bands):
            self.spectrum.emit(";".join(map(str, self.bands)))

    def release(self):
        self.timer.stop()
        if self.track:
            self.track.stop()
