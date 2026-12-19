"""iPhone audio transport. Only the optional spectrum display needs a Qt event loop."""
import ctypes as ct
from itertools import count
from threading import Event

from PySide6.QtCore import QObject, QTimer, Signal

from audio import ARTWORK_BYTES, download
from native_pandora import AudioControl, PandoraError


class IPhoneTrack(AudioControl):
    def __init__(self, engine, token):
        super().__init__()
        self.engine = engine
        self.token = token
        self.done = Event()
        self.failed = False
        self.progress = None
        self.position = 0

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
    artworkReady = Signal(str, bytes, float)
    _tokens = count(1)
    _callback = ct.CFUNCTYPE(None, ct.c_uint64, ct.c_char_p, ct.c_int64)

    def __init__(self, session_event, api=None):
        super().__init__()
        self.track = None
        self.volume = 1.0
        self.video = None
        self._capture = False
        self._artwork_stream = ""
        self.artwork = bytearray()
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
        self.timer.setInterval(32)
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
            if position > 0:
                track.position = position
                if track.progress:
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

    def car_video(self, action, stream):
        track = self.track
        if self.video and track and not track.cancelled and track.stream_name == stream:
            self.video.radioCarVideo(track.token, action.encode())

    def restore_audio(self):
        track = self.track
        if self.video and track:
            self.video.radioCarVideo(track.token, b"audioOnly")

    @property
    def capture(self):
        return self._capture

    @capture.setter
    def capture(self, active):
        self._capture = active
        self._update_timer()

    @property
    def artwork_stream(self):
        return self._artwork_stream

    @artwork_stream.setter
    def artwork_stream(self, stream):
        if stream != self._artwork_stream:
            self._artwork_stream = stream
            self.artwork.clear()
            self._update_timer()

    def _update_timer(self):
        if self._capture or (self.artwork_stream and len(self.artwork) < ARTWORK_BYTES):
            if not self.timer.isActive():
                self.timer.start()
        else:
            self.timer.stop()

    def _visualize(self):
        track = self.track
        if not track or track.cancelled or not self.api.radioSpectrum(self.bands):
            return
        if self._capture or not self.artwork_stream:
            self.spectrum.emit(";".join(map(str, self.bands)))
        if (self.artwork_stream and self.artwork_stream == track.stream_name
                and len(self.artwork) < ARTWORK_BYTES):
            self.artwork.extend(self.bands)
            if len(self.artwork) == ARTWORK_BYTES:
                self._update_timer()
                self.artworkReady.emit(self.artwork_stream, bytes(self.artwork), track.position / 1000)

    def release(self):
        self.timer.stop()
        if self.track:
            self.track.stop()
