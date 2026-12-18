"""Qt Multimedia runs on the GUI thread. The bridge owns track lifetimes."""
from http.client import HTTPException
from ssl import SSLCertVerificationError
from threading import Event
from urllib.error import HTTPError
from urllib.request import build_opener

from PySide6.QtCore import QObject, QBuffer, QIODevice, QTimer, Signal, Slot, Qt
from PySide6.QtMultimedia import QAudioBufferOutput, QAudioFormat, QAudioOutput, QMediaDevices, QMediaPlayer

from native_pandora import AudioControl, AudioUrlExpired, ConnectionUnavailable, MediaRedirects, PandoraError, media_url
from spectrum_feed import BAR_COUNT, pcm_spectra, RATE, WINDOW

# Four seconds of the same 56 bands shown in the phone player. Only the
# levels cross the bridge, never song samples or a second audio stream.
ARTWORK_BYTES = 4 * RATE // (WINDOW // 2) * BAR_COUNT


class Track(AudioControl):
    def __init__(self, engine):
        super().__init__()
        self.engine = engine
        self.done = Event()
        self.failed = False

    def set_paused(self, paused):
        self.paused = paused
        self.last_progress = None
        self.engine.changed.emit(self)

    def stop(self):
        self.cancelled = True
        self.done.set()
        self.engine.changed.emit(self)


def _download(url, control):
    # Keep validated CDN URLs out of the decoder, logs and persistent storage.
    try:
        response = build_opener(MediaRedirects()).open(media_url(url), timeout=12)
    except HTTPError as error:
        with error:
            if error.code in (401, 403, 410):
                raise AudioUrlExpired("Pandora’s audio link expired.") from None
            if error.code == 408 or 500 <= error.code < 600:
                raise ConnectionUnavailable("Pandora’s audio server is unavailable.") from None
        raise PandoraError("Pandora could not open the audio stream.") from None
    with response:
        content = bytearray()
        while not control.cancelled:
            chunk = response.read(65536)
            if not chunk:
                if response.length:
                    raise OSError("Incomplete track")
                return bytes(content)
            content.extend(chunk)
            if len(content) > 64 * 1024 * 1024:
                raise PandoraError("The audio track exceeds the player’s memory limit.")
    return b""


def download(url, control):
    try:
        return _download(url, control)
    except (OSError, HTTPException) as error:
        if isinstance(getattr(error, "reason", error), SSLCertVerificationError):
            raise PandoraError("Could not verify Pandora’s audio server.") from None
        raise ConnectionUnavailable("Waiting for a connection to Pandora.") from None


class AudioEngine(QObject):
    begin = Signal(object, object, object)
    changed = Signal(object)
    level = Signal(str, float)
    spectrum = Signal(str)
    artworkReady = Signal(str, bytes, float)

    def __init__(self):
        super().__init__()
        self.track = None
        self.player = None
        self.volume = 1.0
        self.output = QAudioOutput(self)
        self.devices = QMediaDevices(self)
        self.devices.audioOutputsChanged.connect(self.follow_default_output)
        self.capture = False
        self.artwork_stream = ""
        self.artwork = bytearray()
        self.meter = None
        self.video = None
        self.video_timer = QTimer(self, interval=150)
        self.video_timer.timeout.connect(self.update_video)
        self.pending = bytearray()
        self.spectra = None
        self.begin.connect(self.start, Qt.QueuedConnection)
        self.changed.connect(self.update, Qt.QueuedConnection)
        self.level.connect(self.set_level, Qt.QueuedConnection)

    @Slot()
    def follow_default_output(self):
        device = QMediaDevices.defaultAudioOutput()
        if not device.isNull() and device.id() != self.output.device().id():
            self.output.setDevice(device)

    def render(self, url, progress, *, control):
        data = download(url, control)
        if control.cancelled:
            return
        control.source_bytes = len(data)
        self.begin.emit(control, data, progress)
        del data
        control.done.wait()
        if control.failed:
            raise PandoraError("The audio decoder could not play this song.")

    def adjust_volume(self, name, target):
        if target is not None:
            self.level.emit(name, target)
            return target
        return self.volume

    @Slot(str, float)
    def set_level(self, name, target):
        if self.track and self.track.stream_name == name:
            self.volume = target
            self.output.setVolume(target)

    def release(self):
        if self.video:
            self.video_timer.stop()
            self.video.stopCarVideo()
        if self.player:
            player = self.player
            self.track = self.player = None
            player.stop()
            player.setAudioOutput(None)
            player.deleteLater()
        self.pending.clear()
        self.artwork.clear()
        self.spectra = None

    @Slot(object, object, object)
    def start(self, track, data, progress):
        if track.cancelled:
            return
        self.release()
        self.track = track
        self.progress = progress
        self.player = player = QMediaPlayer(self)
        self.source = QBuffer(player)
        self.source.setData(data)
        self.source.open(QIODevice.ReadOnly)
        player.setAudioOutput(self.output)
        fmt = QAudioFormat()
        fmt.setChannelCount(2)
        fmt.setSampleRate(RATE)
        fmt.setSampleFormat(QAudioFormat.Int16)
        self.tap = QAudioBufferOutput(fmt, player)
        self.tap.audioBufferReceived.connect(self.on_buffer)
        player.setAudioBufferOutput(self.tap)
        player.positionChanged.connect(lambda ms: progress(ms) if ms and self.track is track
                                       and not self.video_timer.isActive() else None)
        player.mediaStatusChanged.connect(lambda status: self.status(track, status))
        player.errorOccurred.connect(lambda *_: self.finish(track, True))
        player.setSourceDevice(self.source)
        self.update(track)

    def finish(self, track, failed):
        if self.track is track and not track.done.is_set():
            track.failed = failed
            track.done.set()

    def status(self, track, status):
        if status in (QMediaPlayer.EndOfMedia, QMediaPlayer.InvalidMedia):
            self.finish(track, status == QMediaPlayer.InvalidMedia)

    @Slot(object)
    def update(self, track):
        if self.track is not track:
            return
        if track.cancelled:
            self.release()
        elif self.video_timer.isActive():
            self.update_video()
        elif track.paused:
            self.player.pause()
        else:
            self.player.play()

    def car_video(self, action, stream):
        if not self.video or not self.track or self.track.cancelled or self.track.stream_name != stream:
            return
        if action == "render":
            data = bytes(self.source.data())
            self.video.prepareCarVideo(data, len(data))
        elif action == "watch" and not self.video_timer.isActive():
            # Suspend Qt only once the matching movie is ready. Keep its
            # original, already buffered source for a network-free return.
            self.player.pause()
            self.video_timer.start()
            self.update_video(self.player.position() / 1000)
        elif action == "audioOnly":
            self.restore_audio()

    def restore_audio(self):
        if not self.video:
            return
        seconds = self.video.stopCarVideo()
        if self.video_timer.isActive():
            self.video_timer.stop()
            if seconds >= 0:
                self.player.setPosition(round(seconds * 1000))
            self.update(self.track)

    def update_video(self, start=-1.0):
        if not self.track or self.track.cancelled:
            return
        seconds = self.video.carVideoClock(start, self.track.paused, self.volume)
        if seconds == -2:
            self.video_timer.stop()
            self.video.stopCarVideo()
            self.finish(self.track, False)
        elif seconds < 0:
            self.restore_audio()
        elif not self.track.paused:
            self.progress(round(seconds * 1000))

    def read(self, size):
        chunk = self.pending[:size]
        del self.pending[:size]
        return chunk

    def on_buffer(self, buffer):
        collect = (self.artwork_stream and self.track and self.track.stream_name == self.artwork_stream
                   and not self.track.cancelled and len(self.artwork) < ARTWORK_BYTES)
        if not (self.capture or self.meter or collect) or not buffer.isValid() or self.sender() != self.tap:
            return
        samples = bytes(buffer.constData())
        if self.meter:
            self.meter(samples, len(samples))
        if not (self.capture or collect):
            return
        self.pending.extend(samples)
        if self.spectra is None:
            self.spectra = pcm_spectra(self)
        while len(self.pending) >= WINDOW // 2 * 4:
            levels = next(self.spectra)
            if self.capture:
                self.spectrum.emit(";".join(map(str, levels)))
            if collect:
                self.artwork.extend(levels)
                if len(self.artwork) == ARTWORK_BYTES:
                    collect = False
                    self.artworkReady.emit(self.artwork_stream, bytes(self.artwork), self.player.position() / 1000)
