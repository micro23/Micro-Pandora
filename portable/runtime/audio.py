"""Qt Multimedia runs on the GUI thread. The bridge owns track lifetimes."""
from http.client import HTTPException
from ssl import SSLCertVerificationError
from threading import Event
from pathlib import Path
from contextlib import suppress
from urllib.error import HTTPError
from urllib.request import build_opener

from PySide6.QtCore import QObject, QBuffer, QIODevice, QTimer, Signal, Slot, Qt, QUrl
from PySide6.QtMultimedia import QAudioBufferOutput, QAudioFormat, QAudioOutput, QMediaDevices, QMediaPlayer, QMediaMetaData

from native_pandora import AudioControl, AudioUrlExpired, ConnectionUnavailable, MediaRedirects, PandoraError, media_url
from spectrum_feed import pcm_spectra, RATE, WINDOW
from personal_music import network_music, local_audio


class Track(AudioControl):
    def __init__(self, engine):
        super().__init__()
        self.engine = engine
        self.done = Event()
        self.failed = False

    def local_transport(self, action):
        if self.cancelled or self.done.is_set():
            return
        if action in ("pause", "stop") or (action == "resume" and self.paused):
            self.engine.transport.emit(self, action != "resume")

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
    transport = Signal(object, bool)

    def __init__(self):
        super().__init__()
        self.track = None
        self.player = None
        self.volume = 1.0
        self.output = QAudioOutput(self)
        self.devices = QMediaDevices(self)
        self.devices.audioOutputsChanged.connect(self.follow_default_output)
        self.capture = False
        self.meter = None
        self.pending = bytearray()
        self.spectra = None
        self.analysis = QTimer(self)
        self.analysis.setSingleShot(True)
        self.analysis.timeout.connect(self.analyze)
        self.transport.connect(self.apply_transport)
        self.begin.connect(self.start, Qt.QueuedConnection)
        self.changed.connect(self.update, Qt.QueuedConnection)
        self.level.connect(self.set_level, Qt.QueuedConnection)

    @Slot()
    def follow_default_output(self):
        device = QMediaDevices.defaultAudioOutput()
        if not device.isNull() and device.id() != self.output.device().id():
            self.output.setDevice(device)

    def render(self, url, progress, *, control):
        if getattr(control, "personal", False):
            if url.startswith("https://"):
                data = network_music(url, control)
            else:
                data = Path(url)
                if not local_audio(data):
                    raise PandoraError("Personal audio is no longer available at this location.")
        else:
            data = download(url, control)
        if control.cancelled:
            return
        control.source_bytes = data.stat().st_size if isinstance(data,Path) else len(data)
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
        if self.player:
            player = self.player
            self.track = self.player = None
            player.stop()
            player.setAudioOutput(None)
            player.deleteLater()
        self.reset_analysis()

    def reset_analysis(self):
        self.analysis.stop()
        self.pending.clear()
        self.spectra = None

    @Slot(object, object, object)
    def start(self, track, data, progress):
        if track.cancelled:
            return
        self.release()
        self.track = track
        self.player = player = QMediaPlayer(self)
        self.source = None
        if not isinstance(data,Path):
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
        player.positionChanged.connect(lambda ms: progress(ms) if ms and self.track is track else None)
        player.mediaStatusChanged.connect(lambda status: self.status(track, status))
        player.errorOccurred.connect(lambda *_: self.finish(track, True))
        if getattr(track,"personal",False):
            track.reported_tags = {}
            track.cover_sent = False
            player.metaDataChanged.connect(lambda: self.personal_metadata(track))
            player.durationChanged.connect(lambda _: self.personal_metadata(track))
        if isinstance(data,Path):
            player.setSource(QUrl.fromLocalFile(str(data)))
        else:
            player.setSourceDevice(self.source)
        self.update(track)

    def personal_metadata(self, track):
        if track is not self.track or self.player is None:
            return
        tags = self.player.metaData()
        def label(key):
            value = tags.value(key)
            if isinstance(value, (tuple,list)):
                value = ", ".join(map(str,value))
            return value[:400] if isinstance(value,str) else ""
        def integer(value):
            try:
                return max(0,int(value))
            except (TypeError,ValueError):
                return 0
        meta = {
            "name":label(QMediaMetaData.Title),
            "artist": label(QMediaMetaData.ContributingArtist) or label(QMediaMetaData.AlbumArtist),
            "album":label(QMediaMetaData.AlbumTitle),
            "duration":integer(self.player.duration()),
            "bitrate":integer(tags.value(QMediaMetaData.AudioBitRate))//1000,
        }
        image = None
        if not track.cover_sent:
            for key in (QMediaMetaData.CoverArtImage,QMediaMetaData.ThumbnailImage):
                art = tags.value(key)
                if hasattr(art,"isNull") and not art.isNull():
                    if max(art.width(),art.height())>960:
                        art=art.scaled(960,960,Qt.KeepAspectRatio,Qt.SmoothTransformation)
                    image = art.toImage().copy() if hasattr(art,"toImage") else art.copy()
                    track.cover_sent = True
                    break
        if image is not None or meta != track.reported_tags:
            track.reported_tags = meta
            track.metadata((meta,image))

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
        else:
            self.apply_transport(track, track.paused)

    @Slot(object, bool)
    def apply_transport(self, track, paused):
        if track is not self.track or track.done.is_set() or track.cancelled:
            return
        if paused:
            self.reset_analysis()
            self.player.pause()
        elif self.player.playbackState() != QMediaPlayer.PlayingState:
            self.player.play()

    def read(self, size):
        chunk = self.pending[:size]
        del self.pending[:size]
        return chunk

    def on_buffer(self, buffer):
        if not (self.capture or self.meter) or not buffer.isValid() or self.sender() != self.tap:
            return
        samples = bytes(buffer.constData())
        if self.meter:
            self.meter(samples, len(samples))
        if not self.capture:
            return
        self.pending.extend(samples)
        # Keep only the latest analysis window after a UI stall. The output
        # device receives the complete, unmodified audio stream independently.
        if len(self.pending) > 4 * WINDOW:
            del self.pending[:-4 * WINDOW]
            self.spectra = None
        if len(self.pending) >= 2 * WINDOW and not self.analysis.isActive():
            self.analysis.start(0)

    @Slot()
    def analyze(self):
        if not self.capture or not self.player or self.player.playbackState() != QMediaPlayer.PlayingState:
            self.reset_analysis()
            return
        if self.spectra is None:
            self.spectra = pcm_spectra(self)
        latest = None
        while len(self.pending) >= 2 * WINDOW:
            latest = next(self.spectra)
        if latest is not None:
            self.spectrum.emit(";".join(map(str, latest)))
