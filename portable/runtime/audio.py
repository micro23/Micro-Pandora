"""Qt Multimedia runs on the GUI thread. The bridge owns track lifetimes."""
import sys
from http.client import HTTPException
from ssl import SSLCertVerificationError
from threading import Event, Condition
from pathlib import Path
from time import monotonic
from contextlib import suppress
from urllib.error import HTTPError
from urllib.request import build_opener

from PySide6.QtCore import QObject, QFile, QBuffer, QIODevice, QTimer, Signal, Slot, Qt, QUrl

from native_pandora import (AudioControl, AudioUrlExpired, ConnectionUnavailable, MediaRedirects,
                            PandoraError, allowed_host, media_url)
from spectrum_feed import BAR_COUNT, RATE, WINDOW
from personal_music import display_credit, network_music, local_audio

if sys.platform == "darwin":
    from apple_spectrum import mac_spectra as pcm_spectra
else:
    from spectrum_feed import pcm_spectra

# Four seconds of the same 56 bands shown in the phone player. Only the
# levels cross the bridge, never song samples or a second audio stream.
ARTWORK_BYTES = 4 * RATE // (WINDOW // 2) * BAR_COUNT

# Reuse the decimal byte strings for the 56-band QML display signal.
_LEVEL_TEXT = tuple(map(str, range(256)))


class TrackBuffer:
    """One validated HTTP response. Only the decoder can wait for bytes."""

    def __init__(self, size):
        self.size = size
        self.content = bytearray()
        self.changed = Condition()
        self.closed = False

    def append(self, data):
        with self.changed:
            if self.closed:
                return
            if len(self.content) + len(data) > self.size:
                raise OSError("Invalid track length")
            self.content.extend(data)
            self.changed.notify_all()

    def abort(self):
        with self.changed:
            self.closed = True
            self.changed.notify_all()

    def read(self, offset, count):
        with self.changed:
            end = min(self.size, offset + count)
            if offset >= end:
                return b""
            self.changed.wait_for(lambda: self.closed or len(self.content) > offset)
            if self.closed:
                return b""
            return bytes(memoryview(self.content)[offset:end])


class TrackDevice(QIODevice):
    """FFmpeg can seek within the in-memory response, including during probing."""

    def __init__(self, buffer, parent):
        super().__init__(parent)
        self.buffer = buffer
        self.open(QIODevice.ReadOnly | QIODevice.Unbuffered)

    def size(self):
        return self.buffer.size

    def readData(self, count):
        return self.buffer.read(self.pos(), count)


class Track(AudioControl):
    def __init__(self, engine):
        super().__init__()
        self.engine = engine
        self.done = Event()
        self.failed = False
        self.feed = None
        self.start_feed = None
        self.resume_ms = 0
        self.live_url = ""
        self.live_us = self.live_reported = 0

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
        if self.feed:
            self.feed.abort()
        self.done.set()
        self.engine.changed.emit(self)


class DownloadProgress:
    """Per-attempt network measurements. Never retain a URL or an audio buffer."""
    def __init__(self):
        self.started = monotonic()
        self.first_ms = None
        self.received = 0
        self.expected = 0

    def record(self, count):
        if self.first_ms is None:
            self.first_ms = round((monotonic() - self.started) * 1000)
        self.received += count

    def describe(self):
        if self.first_ms is None:
            return "Waiting for first audio bytes"
        size = (f"{min(100, self.received * 100 // self.expected)}%" if self.expected
                else f"{self.received // 1024} KiB")
        return f"First audio bytes · {self.first_ms} ms\nDownloaded · {size}"


def _download(url, control):
    if control.cancelled:
        return b""
    control.download_progress = progress = DownloadProgress()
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
        progress.expected = getattr(response, "length", None) or 0
        expected = response.length
        control.feed = None
        limit = 64 * 1024 * 1024
        if expected and expected > limit:
            raise PandoraError("The audio track exceeds the player’s memory limit.")
        # Stream only large finite tracks. Live radio, personal files, small
        # tracks and servers without a known length keep their existing paths.
        feed = None
        if getattr(control, "start_feed", None) and expected and expected >= 512 * 1024:
            feed = TrackBuffer(expected)
            control.feed = feed
        content = bytearray()
        # Return after a single buffered read so a station change need not
        # wait for a full 64 KiB block on a slow connection.
        read = getattr(response, "read1", response.read)
        while not control.cancelled and not (feed and feed.closed):
            chunk = read(65536)
            if control.cancelled or (feed and feed.closed):
                break
            if not chunk:
                if response.length or (feed and len(feed.content) != expected):
                    raise OSError("Incomplete track")
                return feed or bytes(content)
            progress.record(len(chunk))
            if feed:
                first = len(feed.content) < 192 * 1024
                feed.append(chunk)
                if first and len(feed.content) >= 192 * 1024:
                    control.source_bytes = expected
                    control.start_feed(feed)
                continue
            content.extend(chunk)
            if len(content) > limit:
                raise PandoraError("The audio track exceeds the player’s memory limit.")
    return b""


def download(url, control):
    try:
        return _download(url, control)
    except (OSError, HTTPException) as error:
        # A final read may time out after Stop or a decoder rejection.
        # Leave render() to handle the original outcome without retrying.
        if control.cancelled or control.failed:
            return b""
        if isinstance(getattr(error, "reason", error), SSLCertVerificationError):
            raise PandoraError("Could not verify Pandora’s audio server.") from None
        raise ConnectionUnavailable("Waiting for a connection to Pandora.") from None


def prepare_live(url, control):
    # Station selection supplies a trusted catalog URL. Keep file paths,
    # credentials and plain HTTP away from both platform decoders.
    if not allowed_host(url):
        raise PandoraError("This radio station has no supported secure stream.")
    # The bridge retries a dropped connection on the same track control.
    control.done.clear()
    if control.cancelled:
        return False
    control.failed = False
    control.live_url = url
    return True


def wait_for_live(control):
    control.done.wait()
    if not control.cancelled:
        # End-of-stream is a disconnect for live radio, never a Pandora skip.
        raise ConnectionUnavailable("Waiting for the radio station to reconnect.")


class AudioEngine(QObject):
    prepareOutput = Signal(object)
    begin = Signal(object, object, object)
    changed = Signal(object)
    interrupted = Signal(object)
    level = Signal(str, float)
    spectrum = Signal(str)
    transport = Signal(object, bool)
    artworkReady = Signal(str, bytes, float)

    def __init__(self):
        super().__init__()
        self.track = None
        self.equalizer = None
        self.player = None
        self.source = None
        self.pending_seek = 0
        self.volume = 1.0
        self._output = None
        self.capture = False
        self.artwork_stream = ""
        self.artwork = bytearray()
        self.meter = None
        self.radio_tags = None
        self.video = None
        self.video_timer = QTimer(self, interval=150)
        self.video_timer.timeout.connect(self.update_video)
        self.pending = bytearray()
        self.spectra = None
        self.analysis = QTimer(self)
        self.analysis.setSingleShot(True)
        self.analysis.timeout.connect(self.analyze)
        self.live_timeout = QTimer(self, interval=15000, singleShot=True)
        self.live_timeout.timeout.connect(self.live_stalled)
        self.transport.connect(self.apply_transport)
        self.prepareOutput.connect(self.prepare_output, Qt.QueuedConnection)
        self.begin.connect(self.start, Qt.QueuedConnection)
        self.changed.connect(self.update, Qt.QueuedConnection)
        self.interrupted.connect(self.abort_feed, Qt.QueuedConnection)
        self.level.connect(self.set_level, Qt.QueuedConnection)

    @property
    def output(self):
        # Import Qt Multimedia and enumerate devices on the GUI thread only
        # when playback first needs them. Browsing stations needs neither.
        if self._output is None:
            from PySide6.QtMultimedia import QAudioOutput, QMediaDevices
            self._output = QAudioOutput(self)
            self.devices = QMediaDevices(self)
            self.devices.audioOutputsChanged.connect(self.follow_default_output)
        return self._output

    @Slot(object)
    def prepare_output(self, control):
        # Overlap first-use media imports and device enumeration with the
        # first track download. Never open an output for library browsing.
        if not control.cancelled and self._output is None:
            _ = self.output

    @Slot()
    def follow_default_output(self):
        device = self.devices.defaultAudioOutput()
        if not device.isNull() and device.id() != self.output.device().id():
            self.output.setDevice(device)

    def render(self, url, progress, *, control):
        if self._output is None and url.startswith("https://"):
            self.prepareOutput.emit(control)
        if getattr(control, "personal", False):
            if url.startswith("https://"):
                data = network_music(url, control)
            else:
                data = Path(url)
                if not local_audio(data):
                    raise PandoraError("Personal audio is no longer available at this location.")
        else:
            control.start_feed = lambda feed: self.begin.emit(control, feed, progress)
            try:
                data = download(url, control)
            except Exception:
                feed = control.feed
                if feed:
                    feed.abort()
                    self.interrupted.emit(feed)
                raise
            finally:
                control.start_feed = None
        if control.cancelled:
            return
        if control.failed:
            raise PandoraError("The audio decoder could not play this song.")
        if not isinstance(data, TrackBuffer):
            if isinstance(data, Path):
                # Open on the worker. Hand Qt a seekable device so FFmpeg's
                # input dump never sees the listener's directory or filename.
                source = QFile(str(data))
                if not source.open(QIODevice.ReadOnly):
                    raise PandoraError("Personal audio is no longer readable.")
                control.source_bytes = source.size()
                if control.cancelled:
                    source.close()
                    return
                source.moveToThread(self.thread())
                data = source
            else:
                control.source_bytes = len(data)
            self.begin.emit(control, data, progress)
        del data
        control.done.wait()
        if control.failed:
            raise PandoraError("The audio decoder could not play this song.")

    def render_live(self, url, progress, *, control):
        if prepare_live(url, control):
            self.begin.emit(control, None, progress)
            wait_for_live(control)

    def live_stalled(self):
        if self.track and self.track.live_url:
            self.finish(self.track, True)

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

    @Slot(object)
    def abort_feed(self, feed):
        if self.player and isinstance(self.source, TrackDevice) and self.source.buffer is feed:
            self.release()

    def stream_details(self):
        """Read Qt's own media ranges on demand. Never infer time from byte counts."""
        player = self.player
        if not player:
            return []
        details = []
        from PySide6.QtMultimedia import QMediaMetaData
        # stringValue avoids a missing PySide converter for QMediaFormat::AudioCodec.
        name = player.metaData().stringValue(QMediaMetaData.AudioCodec)
        if name and name != "Unspecified":
            details.append("Audio codec · " + name)
        at = player.position()
        for interval in player.bufferedTimeRange().intervals():
            if interval.start() <= at <= interval.end():
                details.append(f"Buffered ahead · {(interval.end() - at) / 1000:.1f} s")
                break
        return details

    def release(self):
        if self.equalizer:
            self.equalizer.detach()
        self.live_timeout.stop()
        if self.video:
            self.video_timer.stop()
            self.video.stopCarVideo()
        if self.player:
            player = self.player
            if isinstance(self.source, TrackDevice):
                self.source.buffer.abort()
            self.track = self.player = None
            player.stop()
            player.setAudioOutput(None)
            player.deleteLater()
            self.source = None
        self.reset_analysis()

    def reset_analysis(self):
        self.analysis.stop()
        self.pending.clear()
        self.artwork.clear()
        self.spectra = None

    @Slot(object, object, object)
    def start(self, track, data, progress):
        if track.cancelled or (isinstance(data, TrackBuffer) and data.closed):
            return
        self.release()
        self.track = track
        self.progress = progress
        from PySide6.QtMultimedia import QAudioBufferOutput, QAudioFormat, QMediaPlayer
        self.player = player = QMediaPlayer(self)
        self.source = None
        if isinstance(data, TrackBuffer):
            self.source = TrackDevice(data, player)
        elif isinstance(data, QFile):
            self.source = data
            data.setParent(player)
        elif not track.live_url:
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
        if self.equalizer:
            self.equalizer.mount()
        if not track.live_url:
            def advanced(ms):
                if ms and self.player is player and not self.video_timer.isActive():
                    track.resume_ms = ms
                    progress(ms)
            player.positionChanged.connect(advanced)
        # A seek issued before LoadedMedia is silently ignored by some
        # backends. Keep playback stopped until the retry can actually seek.
        self.pending_seek = track.resume_ms if not track.live_url else 0

        def media_changed(status):
            if self.player is not player:
                return
            if self.pending_seek and status == QMediaPlayer.LoadedMedia:
                position, self.pending_seek = self.pending_seek, 0
                player.setPosition(position)
                self.update(track)
            else:
                self.status(track, status)

        player.mediaStatusChanged.connect(media_changed)
        player.errorOccurred.connect(lambda *_: self.finish(track, True) if self.player is player else None)
        if getattr(track,"personal",False):
            track.reported_tags = {}
            track.cover_sent = False
            player.metaDataChanged.connect(lambda: self.personal_metadata(track))
            player.durationChanged.connect(lambda _: self.personal_metadata(track))
        if track.live_url:
            track.reported_tags = None
            player.metaDataChanged.connect(lambda: self.live_metadata(track, player))
            self.update(track)
            return
        player.setSourceDevice(self.source)
        self.update(track)

    def live_metadata(self, track, player):
        from PySide6.QtMultimedia import QMediaMetaData
        if (track is not self.track or player is not self.player or not self.radio_tags
                or track.paused or track.cancelled):
            return
        tags = player.metaData()
        title = tags.value(QMediaMetaData.Title)
        artist = tags.value(QMediaMetaData.ContributingArtist) or tags.value(QMediaMetaData.AlbumArtist)
        if isinstance(artist, (tuple, list)):
            artist = ", ".join(map(str, artist))
        pair = (title if isinstance(title, str) else "", artist if isinstance(artist, str) else "")
        if pair != track.reported_tags:
            track.reported_tags = pair
            self.radio_tags(track, pair)

    def personal_metadata(self, track):
        from PySide6.QtMultimedia import QMediaMetaData
        if track is not self.track or self.player is None:
            return
        tags = self.player.metaData()
        def label(key):
            value = tags.value(key)
            if isinstance(value, (tuple,list)):
                value = ", ".join(map(str,value))
            return display_credit(value)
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
            if isinstance(self.source, TrackDevice) and self.source.buffer.closed:
                return
            track.failed = failed
            if failed and track.feed:
                track.feed.abort()
            if track.live_url:
                self.release()
            track.done.set()

    def status(self, track, status):
        from PySide6.QtMultimedia import QMediaPlayer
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
        if self.pending_seek:
            return
        if self.equalizer:
            self.equalizer.pause(paused)
        if self.video_timer.isActive():
            self.update_video(paused=paused)
        elif track.live_url:
            if paused:
                self.live_timeout.stop()
                self.reset_analysis()
                self.player.stop()
                self.player.setSource(QUrl())
            elif self.player.source().isEmpty():
                self.live_timeout.start()
                player = self.player
                player.setSource(QUrl(track.live_url))
                if player is self.player:
                    player.play()
        elif paused:
            self.reset_analysis()
            self.player.pause()
        elif self.player.playbackState() != self.player.PlaybackState.PlayingState:
            self.player.play()

    def car_video(self, action, stream):
        if not self.video or not self.track or self.track.cancelled or self.track.stream_name != stream:
            return
        if action == "render" and self.source:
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

    def update_video(self, start=-1.0, paused=None):
        if not self.track or self.track.cancelled:
            return
        seconds = self.video.carVideoClock(start, self.track.paused if paused is None else paused, self.volume)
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

    def collecting_artwork(self):
        return (self.artwork_stream and self.track and self.track.stream_name == self.artwork_stream
                and not self.track.cancelled and len(self.artwork) < ARTWORK_BYTES)

    def on_buffer(self, buffer):
        collect = self.collecting_artwork()
        analyze = self.capture or self.meter or collect
        if not self.track or not buffer.isValid():
            return
        samples = None
        if self.equalizer and self.equalizer.tap is not None:
            if self.sender() != self.equalizer.tap:
                return
            samples = self.equalizer.accept(buffer)
            if samples is None:
                return
        elif self.sender() != self.tap:
            return
        if not (analyze or self.track.live_url):
            return
        if self.track.live_url:
            # Continuous radio streams may never expose a seekable position.
            # Only decoded audio confirms that the station has started.
            if self.track.paused or self.player.source().isEmpty():
                return
            self.track.live_us += buffer.duration()
            if not self.track.live_reported or self.track.live_us - self.track.live_reported >= 250000:
                self.live_timeout.start()
                self.track.live_reported = self.track.live_us
                self.progress(max(1, self.track.live_us // 1000))
        if not analyze:
            return
        if samples is None:
            samples = bytes(buffer.constData())
        if self.meter:
            self.meter(samples, len(samples))
        if not (self.capture or collect):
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
        collect = self.collecting_artwork()
        if not (self.capture or collect) or not self.player or self.player.playbackState() != self.player.PlaybackState.PlayingState:
            self.reset_analysis()
            return
        if self.spectra is None:
            self.spectra = pcm_spectra(self)
        latest = None
        while len(self.pending) >= 2 * WINDOW:
            latest = next(self.spectra)
            if collect:
                self.artwork.extend(latest)
                if len(self.artwork) == ARTWORK_BYTES:
                    collect = False
                    self.artworkReady.emit(self.artwork_stream, bytes(self.artwork), self.player.position() / 1000)
        if latest is not None and self.capture:
            self.spectrum.emit(";".join([_LEVEL_TEXT[value] for value in latest]))
