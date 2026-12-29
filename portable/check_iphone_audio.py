"""macOS integration test for iPhone audio. Run after stage.py with ffmpeg on PATH."""
import ctypes as ct
from pathlib import Path
from queue import Empty
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Event, Thread
from time import monotonic, sleep
from unittest.mock import Mock, patch

from stage import HERE, STAGE

sys.path.insert(0, str(STAGE))
from iphone_audio import IPhoneAudioEngine
from native_pandora import Item
from native_pandora_bridge import PlaybackBridge
from tasks import Platform


def encoded_tone(kind, rate, frequency):
    # Stereo with opposite polarity checks that the spectrum survives mono cancellation.
    source = f"aevalsrc=0.4*sin(2*PI*{frequency}*t)|-0.4*sin(2*PI*{frequency}*t):s={rate}:d=1.2"
    return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", source,
                                    "-b:a", "192k", "-f", kind, "pipe:1"], timeout=10)


class Station:
    session = "fixture"

    def __init__(self):
        self.events = []
        self.ended = False

    def item(self, index):
        return Item("ST:1", index, str(index), "Test", "AudioAdItem" if index == 2 else "TrackItem",
                    "fixture", "Fixture", 1200, index != 2)

    def event(self, name, item, milliseconds):
        self.events.append((name, item.index, milliseconds))
        if name == "ended":
            sleep(0.15)  # server-confirmed advance, with no display or Qt timers running
            if item.index == 3:
                self.ended = True
                return None
            return self.item(item.index + 1)


class LockedPhone:
    """Real command path with no QML window or Qt event loop."""
    is_mobile = True
    _route_offline = False
    routeOfflineChanged = Mock()
    enqueue = Platform.enqueue
    media = Platform.media
    widget_action = Platform.widget_action


def verify(api):
    tracks = {"1": encoded_tone("mp3", 44100, 125), "2": encoded_tone("adts", 48000, 6000),
              "3": encoded_tone("mp3", 48000, 440)}
    station = Station()
    errors, spectra = [], []
    engine = IPhoneAudioEngine(lambda control, event: errors.append(event), api)
    engine.volume = 0  # app gain only, leave the Mac's system volume untouched
    bridge = PlaybackBridge(station, lambda name, data: errors.append(data) if name == "error" else None,
                            render=engine.render, audio_control=engine.new_track, volume=engine.adjust_volume)
    engine.spectrum.connect(lambda s: spectra.append((engine.track.token, list(map(int, s.split(";"))))))
    # Pump only Apple's run loop. No QML, QApplication, QTimer, or Qt media events.
    cf = ct.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    cf.CFRunLoopRunInMode.argtypes = [ct.c_void_p, ct.c_double, ct.c_bool]
    mode = ct.c_void_p.in_dll(cf, "kCFRunLoopDefaultMode")

    def worker():
        bridge._start(station.item(1))
        while not station.ended and not errors:
            try:
                bridge.dispatch(*bridge.inbox.get(timeout=1))
            except Empty:
                continue

    with patch("iphone_audio.download", side_effect=lambda url, _: tracks[url]):
        thread = Thread(target=worker, daemon=True)
        thread.start()
        deadline = monotonic() + 12
        while thread.is_alive() and monotonic() < deadline:
            cf.CFRunLoopRunInMode(mode, 0.033, False)
            if engine.track and engine.track.token <= 2:
                engine._visualize()
        assert not errors, errors
        assert not thread.is_alive(), station.events
        assert [(name, index) for name, index, _ in station.events] == [
            (event, i) for i in range(1, 4) for event in ("started", "ended")], station.events
        assert all(ms >= 1100 for name, _, ms in station.events if name == "ended"), station.events
        assert any(i == 1 and max(bars[:20]) > 35 and max(bars[40:]) < 15 for i, bars in spectra)
        assert any(i == 2 and max(bars[40:]) > 35 and max(bars[:20]) < 15 for i, bars in spectra)
        assert not engine.track
        cf.CFRunLoopRunInMode(mode, 0.1, False)
    print("Native handoffs passed without Qt events", station.events, len(spectra), "spectrum frames")

    # Block a server acknowledgement longer than the remaining audio. A direct
    # widget pause or headset toggle must work while the worker cannot drain its inbox.
    phone = LockedPhone()
    phone.bridge = bridge

    def delayed(name, item, milliseconds):
        station.events.append(name)
        if name == "started" and not reporting.is_set():
            reporting.set()
            unblock.wait(5)
        if name == "paused":
            paused.set()
        if name == "ended":
            station.ended = True

    def until(condition):
        deadline = monotonic() + 3
        while not condition() and monotonic() < deadline:
            cf.CFRunLoopRunInMode(mode, 0.02, False)
        assert condition(), station.events

    for trigger in ("widget", "headset"):
        reporting, unblock, paused = Event(), Event(), Event()
        station.ended = False
        station.events.clear()
        with patch("iphone_audio.download", return_value=tracks["1"]), patch.object(station, "event", delayed):
            thread = Thread(target=worker, daemon=True)
            thread.start()
            until(reporting.is_set)
            track = engine.track
            try:
                phone.media("network-lost")
                assert phone._route_offline and phone.routeOfflineChanged.emit.called
                assert phone.widget_action("pause", "stale-track")
                cf.CFRunLoopRunInMode(mode, 0.05, False)
                if trigger == "widget":
                    assert phone.widget_action("pause", bridge.track_key)
                else:
                    phone.media("toggle")
                cf.CFRunLoopRunInMode(mode, 1.35, False)
                assert not track.done.is_set() and not bridge.paused
            finally:
                unblock.set()
            until(paused.is_set)
            assert bridge.paused and engine.track is track
            phone.enqueue("input", '{"action":"resume"}')
            until(lambda: not thread.is_alive())
            assert station.events == ["started", "paused", "started", "ended"], station.events
            assert not errors and not engine.track
            cf.CFRunLoopRunInMode(mode, 0.1, False)
    print("Widget pause, headset toggle during delayed server response and phone resume passed without Qt events")


if __name__ == "__main__":
    with TemporaryDirectory() as folder:
        binary = Path(folder) / "radio.dylib"
        subprocess.run(["clang", "-dynamiclib", "-fobjc-arc", "-Wall", "-Wextra", "-Werror",
                        "-framework", "Foundation", "-framework", "AVFAudio", "-framework", "AudioToolbox",
                        "-framework", "Accelerate", HERE / "iphone_audio.m", HERE / "iphone_spectrum.m",
                        "-o", binary], check=True)
        verify(ct.CDLL(str(binary)))
