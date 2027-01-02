"""Route the plugin's fixed helper operations to in-process platform services."""
from contextlib import contextmanager, nullcontext
from hashlib import sha256
from http.client import HTTPException
import json
import os
from math import ceil, exp
import subprocess
import sys
from pathlib import Path
from queue import Full
from threading import Event, Lock, Thread
from urllib.request import build_opener

from PySide6.QtCore import QObject, Property, QIODevice, QRect, QSaveFile, QSettings, QTimer, QUrl, Signal, Slot, Qt
from PySide6.QtGui import QDesktopServices, QImage, QPainter

from audio import AudioEngine, Track
from cover_art import cover_decoder, palette_from_rgba, prune_cache
from native_pandora_art import CoverRedirects, MAX_COVER_BYTES, supported_url
from native_pandora_bridge import PlaybackBridge
from music_bridge import MusicPlaybackBridge
from radio_logos import RadioLogos
from personal_music import PersonalLibrary
from station_art_cache import StationArtCache
from native_pandora_rest import DirectPandora
from pins_store import set_pin
from vault import vault


def watch_player_preference(settings, platform):
    return platform == "ios" and settings.value("watchPlayer", True, type=bool)


def save_image(image, target):
    file = QSaveFile(str(target))
    if not file.open(QIODevice.WriteOnly) or not image.save(file, "PNG") or not file.commit():
        raise OSError


def smooth_backdrop(cover):
    """Separable Gaussian in the artwork worker, independent of the screen or GPU."""
    w, h = cover.width(), cover.height()
    sigma = max(1, min(w, h) * 0.008)
    radius = ceil(3 * sigma)
    weights = [exp(-0.5 * (i / sigma) ** 2) for i in range(-radius, radius + 1)]
    # Each source replaces its fraction of the running weighted average.
    cumulative = 0
    taps = []
    for i, weight in enumerate(weights):
        cumulative += weight
        taps.append((i, round(256 * weight / cumulative) / 256))

    # Extend edge pixels to avoid a dark frame. Keep fractional color values
    # between passes, especially for the very dark gradients behind the text.
    fmt = QImage.Format_RGBA64_Premultiplied
    image = cover.convertToFormat(fmt)
    for dx, dy in ((1, 0), (0, 1)):
        x, y = dx * radius, dy * radius
        padded = QImage(w + 2 * x, h + 2 * y, fmt)
        with QPainter(padded) as painter:
            painter.setCompositionMode(QPainter.CompositionMode_Source)
            painter.drawImage(x, y, image)
            if dx:
                painter.drawImage(QRect(0, 0, x, h), image, QRect(0, 0, 1, h))
                painter.drawImage(QRect(w + x, 0, x, h), image, QRect(w - 1, 0, 1, h))
            else:
                painter.drawImage(QRect(0, 0, w, y), image, QRect(0, 0, w, 1))
                painter.drawImage(QRect(0, h + y, w, y), image, QRect(0, h - 1, w, 1))
        image.fill(Qt.transparent)
        with QPainter(image) as painter:
            painter.setCompositionMode(QPainter.CompositionMode_Source)
            for i, opacity in taps:
                painter.setOpacity(opacity)
                painter.drawImage(-i * dx, -i * dy, padded)
    return image.convertToFormat(QImage.Format_RGBA8888)


def artwork(cache, url, *, mobile=False, access=nullcontext):
    try:
        key = sha256(supported_url(url).encode()).hexdigest()
        cache.mkdir(parents=True, exist_ok=True)
        cover = cache / (key + ".cover.png")
        # Reuse the original download but never display an old 65px thumbnail.
        style = "phone-gaussian-640:" if mobile else "gaussian-v2:"
        backdrop = cache / (sha256((style + key).encode()).hexdigest() + ".backdrop.png")
        with access():
            image = QImage(str(cover)) if cover.is_file() else QImage()
        if image.isNull():
            # Never wait on this network request when closing the application.
            with build_opener(CoverRedirects()).open(url, timeout=6) as response:
                data = response.read(MAX_COVER_BYTES + 1)
            if len(data) > MAX_COVER_BYTES:
                return {}
            cover_decoder(data)
            with access():
                image = QImage.fromData(data)
                if image.isNull() or max(image.size().toTuple()) > 8 * min(image.size().toTuple()):
                    return {}
                if max(image.size().toTuple()) > 960:
                    image = image.scaled(960, 960, Qt.KeepAspectRatio, Qt.SmoothTransformation)
                save_image(image, cover)
            prune_cache(cache, ".cover.png", 23, cover)
        with access():
            sample = image.scaled(96, 96, Qt.KeepAspectRatio).convertToFormat(QImage.Format_RGBA8888)
        result = {"artUrl": cover.as_uri(), "artPalette": palette_from_rgba(bytes(sample.constBits()))}
    except (OSError, ValueError, HTTPException):
        return {}
    try:
        if not backdrop.exists():
            # Only the blurred background needs a smaller working surface.
            # Keep the original sharp for the player, widgets and lock screen.
            with access():
                if mobile and max(image.size().toTuple()) > 640:
                    image = image.scaled(640, 640, Qt.KeepAspectRatio, Qt.SmoothTransformation)
                save_image(smooth_backdrop(image), backdrop)
            prune_cache(cache, ".backdrop.png", 23, backdrop)
        result["backdropUrl"] = backdrop.as_uri()
    except OSError:
        pass  # The cover stays usable even if the effect cannot be cached.
    return result


def embedded_artwork(cache, image):
    try:
        sample=image.scaled(96,96,Qt.KeepAspectRatio).convertToFormat(QImage.Format_RGBA8888)
        rgba=bytes(sample.constBits())
        key=sha256(b"personal-cover-v1:"+rgba).hexdigest()
        cache.mkdir(parents=True,exist_ok=True)
        cover=cache/(key+".cover.png")
        backdrop=cache/(key+".backdrop.png")
        if not cover.exists():
            save_image(image,cover)
            prune_cache(cache,".cover.png",23,cover)
        if not backdrop.exists():
            save_image(smooth_backdrop(image),backdrop)
            prune_cache(cache,".backdrop.png",23,backdrop)
        return {"artUrl":cover.as_uri(),"backdropUrl":backdrop.as_uri(),"artPalette":palette_from_rgba(rgba)}
    except (OSError,ValueError):
        return {}


class Platform(QObject):
    quitRequested = Signal()
    routeOfflineChanged = Signal()

    @Property(bool, notify=routeOfflineChanged)
    def routeOffline(self):
        return self._route_offline

    notifyRequested = Signal(str, str)
    layoutRequested = Signal(bool)
    trayAction = Signal(str)
    metadata = Signal(object)
    playerRequested = Signal(str, str)
    widgetsEnabledChanged = Signal()
    watchPlayerChanged = Signal()
    widgetStateChanged = Signal(str, str)
    widgetStationPicked = Signal(str)
    phoneMediaChanged = Signal(str)
    carPlayAvailableChanged = Signal()
    carPlayConnectedChanged = Signal()
    carPlayStationsChanged = Signal(str)
    carPlayStateChanged = Signal(str)
    themeModeChanged = Signal()

    @Property(bool)
    def quitInProgress(self):
        return self._quit_in_progress

    @Slot()
    def requestQuit(self):
        self._quit_in_progress = True
        self.quitRequested.emit()

    @Property(bool)
    def trayAvailable(self):
        return getattr(self, "tray", None) is not None

    @Property(bool, constant=True)
    def nativeLinuxUpdateAvailable(self):
        if sys.platform != "linux" or self.is_tv or self.is_mobile:
            return False
        import release_update
        return bool(release_update.linux_install_root())

    def __init__(self, state, cache, mobile, client=None, tv=False):
        super().__init__()
        self._quit_in_progress = False
        self.directory = state
        self.update_cache = cache / "updates"
        self.directory.mkdir(parents=True, exist_ok=True)
        self.pins = state / "pins.json"
        self.files = {"micro-pandora-native-pins.json": self.pins,
                      "micro-pandora-window.json": state / "window.json"}
        self.is_mobile = mobile
        self.is_tv = tv
        self._carplay_connected = False
        self._carplay_available = False
        self._widgets_enabled = False
        self._watch_player = watch_player_preference(QSettings(), sys.platform)
        self._widget_lock = Lock()
        self._widget_preferences = None
        self._widget_track = None
        self.media_swatches = []
        self._widget_position = ("", 0)
        self._last_widget = None
        self.last_metadata = None
        self.art_url = ""
        self.media_track = ""
        self._route_offline = False
        self.network_online = None
        self._theme_mode = "album"
        if sys.platform == "ios":
            from iphone_audio import IPhoneAudioEngine
            self.audio = IPhoneAudioEngine(self.audio_session)
            audio_control = self.audio.new_track
        else:
            self.audio = AudioEngine()
            if not mobile and not tv:
                from winamp_eq import DesktopEQ
                self.audio.equalizer = DesktopEQ(self.audio)
            self.audio.radio_tags = self.audio_session
            audio_control = lambda: Track(self.audio)
        self.backend = None
        self.stopping = Event()
        self._artwork_lock = Lock()
        self.client = client or DirectPandora(
            session_store=None if "--smoke-test" in sys.argv else vault(state),
            station_cache=(state if mobile else cache) / "station-library" / "stations.json")
        # Mobile OSes may purge their cache directory when the app is not running.
        # Saved artwork is bounded and pruned with the library, so keep it in app data.
        station_cache = None if client is not None else StationArtCache(
            (state if mobile else cache) / "station-art")
        if station_cache is not None and mobile:
            station_cache.adopt(cache / "station-art")
        options=dict(render=self.audio.render, artwork=lambda url: artwork(cache, url, mobile=mobile, access=self._artwork_access),
                     volume=self.audio.adjust_volume, audio_control=audio_control,
                     station_art_cache=station_cache)
        self.bridge = (PlaybackBridge(self.client,self.emit_message,**options) if mobile or tv else
                       MusicPlaybackBridge(self.client,self.emit_message,
                           directory=state, render_live=self.audio.render_live, metadata=client is None,
                           logos=RadioLogos(cache / "radio-logos" / "station-art", bundled=True) if client is None else None,
                           personal=PersonalLibrary(state/"personal-music.json"),
                           embedded_art=lambda image:self._embedded_art(cache/"personal-art",image),
                           **options))
        self.worker = Thread(target=self.serve, daemon=True)
        # Only overlap an explicitly enabled desktop restore. Never probe a
        # signed-out account, a personal library, or a missing preference.
        if (client is None and not (mobile or tv or self.bridge.in_personal)
                and self.client.session_store is not None):
            settings = QSettings(str(state / "micro-pandora-native-session.ini"), QSettings.IniFormat)
            if settings.value("Session/signedOutOrigins") == "[]" and settings.status() == QSettings.NoError:
                self.client.prefetch_restore()

    @contextmanager
    def _artwork_access(self):
        with self._artwork_lock:
            if self.stopping.is_set():
                raise OSError("Player is closing")
            yield

    def _embedded_art(self, cache, image):
        try:
            with self._artwork_access():
                return embedded_artwork(cache, image)
        except OSError:
            return {}

    @Slot(QObject, result=bool)
    def toggleDisplayFullscreen(self, window):
        # Only the standalone, Cocoa main player installs this controller.
        controller = getattr(self, "mac_fullscreen", None)
        return bool(controller and window is controller.window and controller.toggle())

    @Slot(QObject)
    def restorePlayerWindow(self, window):
        from PySide6.QtGui import QGuiApplication
        if (self.is_mobile or self.is_tv or "--smoke-test" in sys.argv
                or QGuiApplication.platformName() not in ("windows", "cocoa")):
            return
        from window_placement import WindowPlacement
        self.placement = WindowPlacement(window, self.directory / "player-geometry.json")

    @Property(str, constant=True)
    def stateDirectory(self):
        return self.directory.as_posix()

    @Property(str, constant=True)
    def stateUrl(self):
        return self.directory.as_uri()

    @Property(bool, constant=True)
    def mobile(self):
        return self.is_mobile

    @Property(bool, constant=True)
    def musicSourcesSupported(self):
        return not self.is_mobile and not self.is_tv

    @Slot(bool)
    def openMusicSources(self, restore_pandora):
        if self.musicSourcesSupported and not self.stopping.is_set():
            # Return from the QML handler before entering any modal native picker.
            QTimer.singleShot(0, lambda: self.show_music_sources(restore_pandora))

    def queue_music_source(self, action, value):
        if self.backend and not self.stopping.is_set():
            self.backend.sendCommand({"action": action, "value": value})

    def show_music_sources(self, restore_pandora):
        from PySide6.QtWidgets import (QApplication,QDialog,QDialogButtonBox,QFileDialog,
                                       QInputDialog,QLabel,QPushButton,QVBoxLayout)
        from personal_music import MAX_INPUTS
        if self.stopping.is_set():
            return
        parent=QApplication.focusWindow()
        dialog=QDialog()
        dialog.setWindowTitle("Music Sources")
        dialog.setWindowModality(Qt.ApplicationModal)
        dialog.setMinimumWidth(395)
        if parent:
            dialog.winId()
            dialog.windowHandle().setTransientParent(parent)
        choices=QVBoxLayout(dialog)
        current="Personal Library" if self.bridge.in_personal else "Pandora"
        note=QLabel("Now using "+current+". Pick another source or add music.")
        note.setWordWrap(True)
        choices.addWidget(note)
        for index,title in enumerate(("Pandora","Personal Library","Add a folder or USB drive…",
                                      "Pick audio files…","Add an HTTPS file or M3U playlist…"),1):
            button=QPushButton(title,dialog)
            choices.addWidget(button)
            button.clicked.connect(lambda _=False, choice=index: dialog.done(choice))
        actions=QDialogButtonBox(QDialogButtonBox.Close,dialog)
        actions.rejected.connect(dialog.reject)
        choices.addWidget(actions)
        picked=dialog.exec()
        if picked in (1,2):
            self.queue_music_source("music-source",{"source":"pandora" if picked==1 else "personal",
                                                    "restore":bool(restore_pandora)})
        if picked==3:
            path=QFileDialog.getExistingDirectory(None,"Choose a music folder")
            if path:
                self.queue_music_source("music-add",{"kind":"folder",
                    "locations":[QUrl.fromLocalFile(path).toString(QUrl.FullyEncoded)]})
        if picked==4:
            paths,_=QFileDialog.getOpenFileNames(None,"Choose audio files","",
                "Audio files (*.aac *.aif *.aiff *.alac *.amr *.flac *.m4a *.mp3 *.oga *.ogg *.opus *.wav *.wma)")
            if len(paths)>MAX_INPUTS:
                self.notify("Music Sources",f"Pick at most {MAX_INPUTS:,} files at a time.")
                return
            if paths:
                self.queue_music_source("music-add",{"kind":"files",
                    "locations":[QUrl.fromLocalFile(path).toString(QUrl.FullyEncoded) for path in paths]})
        if picked==5:
            url,ok=QInputDialog.getText(None,"Add a network source","HTTPS audio file or M3U playlist:")
            if ok and url.strip():
                self.queue_music_source("music-add",{"kind":"https","locations":[url.strip()]})

    @Property(bool, constant=True)
    def tv(self):
        return self.is_tv

    @Property(str, notify=themeModeChanged)
    def themeMode(self):
        return self._theme_mode

    @themeMode.setter
    def themeMode(self, mode):
        mode = mode if mode in ("album", "light", "dark") else "dark"
        if mode != self._theme_mode:
            self._theme_mode = mode
            self.themeModeChanged.emit()

    @Slot(QObject, result=str)
    def playbackDetails(self, window):
        # Query on demand. Avoid device names, track strings and stream URLs.
        details = []
        if window is not None and hasattr(window, "rendererInterface"):
            details.append("Renderer · " + window.rendererInterface().graphicsApi().name)
        if hasattr(self.audio, "output_description"):
            description = self.audio.output_description()
            if description:
                details.append("Output · " + description)
        elif getattr(self.audio, "player", None):
            details.extend(self.audio.stream_details())
            fmt = self.audio.output.device().preferredFormat()
            if fmt.isValid():
                details.append(f"Device preference · {fmt.sampleRate()/1000:g} kHz · {fmt.channelCount()} channels")
        progress = getattr(self.bridge.audio, "download_progress", None)
        if progress is not None:
            details.append(progress.describe())
        cache = self.bridge.station_art_cache
        stats = cache.statistics() if cache else None
        if stats is not None:
            files, size, hits, requests = stats
            details.append(f"Station artwork · {files} files · {(size + 1023) // 1024:,} KiB")
            if requests:
                details.append(f"Last library lookup · {hits} of {requests} covers cached")
        return "\n".join(details)

    @Property(QObject, constant=True)
    def desktopEqualizer(self):
        return getattr(self.audio, "equalizer", None)

    @Slot(str)
    def setThemeMode(self, mode):
        if mode != "winamp" and self.desktopEqualizer and self.desktopEqualizer.engaged:
            self.desktopEqualizer.off()
        self.themeMode = mode

    @Slot(str, str)
    def notify(self, title, message):
        self.notifyRequested.emit(title, message)

    @Slot(str, result="QVariantMap")
    def readFile(self, name):
        file = self.files.get(Path(name).name)
        if not file or not file.exists():
            return {"error": 0}
        try:
            return {"text": file.read_text(encoding="utf-8")}
        except (OSError, UnicodeError):
            return {"error": 1}

    @Slot(str, str, result=bool)
    def writeFile(self, name, text):
        if Path(name).name != "micro-pandora-window.json":
            return False
        file = QSaveFile(str(self.files[Path(name).name]))
        data = text.encode()
        return file.open(QIODevice.WriteOnly) and file.write(data) == len(data) and file.commit()

    def audio_session(self, track, event):
        try:
            self.bridge.inbox.put_nowait(("audio-session", track, event))
        except Full:
            # The native player has already paused on interruption/disconnect.
            Thread(target=self.bridge.inbox.put, args=(("audio-session", track, event),), daemon=True).start()

    def enqueue(self, kind, payload):
        # The network worker can still be acknowledging a previous command.
        # Respond locally without waiting for that POST on iPhone or desktop.
        audio = self.bridge.audio
        was_paused = audio.paused if audio else False
        self.bridge.inbox.put_nowait((kind, 0, payload))
        if not hasattr(audio, "local_transport") or self.bridge.retry or self.bridge.offline:
            return
        if kind == "input":
            try:
                request = payload if isinstance(payload, dict) else json.loads(payload)
            except (ValueError, RecursionError):
                return  # The serialized handler reports malformed input.
            action = request.get("action") if isinstance(request, dict) else None
        else:
            action, target = payload
            if kind == "widget" and target != self.bridge.track_key:
                return
        if audio is self.bridge.audio:
            # A headset or media key may send Toggle instead of Pause.
            # Snapshot before enqueue so a fast worker cannot invert it twice.
            if action == "toggle":
                if audio.paused != was_paused:
                    return
                action = "resume" if was_paused else "pause"
            audio.local_transport(action)

    def media(self, command, value=None):
        try:
            if command in ("network-lost", "network-ready"):
                offline = command == "network-lost"
                if self._route_offline != offline:
                    self._route_offline = offline
                    self.routeOfflineChanged.emit()
                # NWPathMonitor reports route changes during sleep and wake.
                # A fully buffered song needs no network. Actual failed requests
                # enter the normal retry path, which a ready hint can expedite.
                if self.is_mobile and command == "network-lost":
                    return
                # Keep the last path even if the event queue is temporarily full.
                self.network_online = command == "network-ready"
                self.bridge.inbox.put_nowait(("network", 0, self.network_online))
                return
            # Bind a repeated skip to the track the listener actually heard.
            if command == "next":
                value = self.media_track
            self.enqueue("media", (command, value))
        except Full:
            pass

    @Property(bool, notify=carPlayConnectedChanged)
    def carPlayConnected(self):
        return self._carplay_connected

    @Property(bool, notify=carPlayAvailableChanged)
    def carPlayAvailable(self):
        return self._carplay_available

    def enable_carplay(self):
        self._carplay_available = True
        self.carPlayAvailableChanged.emit()

    @Slot(str)
    def publishPhoneMedia(self, state):
        self.phoneMediaChanged.emit(state)

    @Property(bool, notify=widgetsEnabledChanged)
    def widgetsEnabled(self):
        return self._widgets_enabled

    @Property(bool, notify=watchPlayerChanged)
    def watchPlayer(self):
        return self._watch_player

    @watchPlayer.setter
    def watchPlayer(self, enabled):
        if self._watch_player == enabled:
            return
        if sys.platform == "ios":
            QSettings().setValue("watchPlayer", enabled)
        with self._widget_lock:
            self._watch_player = enabled
            self._publish_widget()
        self.watchPlayerChanged.emit()

    def enable_widgets(self):
        self._widgets_enabled = True
        self.widgetsEnabledChanged.emit()

    def widget_action(self, action, target):
        if action in ("addPin", "removePin"):
            self.playerRequested.emit(action, target)
            return True
        try:
            self.enqueue("widget", (action, target))
        except Full:
            return False
        if action == "play":
            self.widgetStationPicked.emit(target)
        return True

    @Slot(str)
    def publishWidgetPreferences(self, preferences):
        # Only the presentation and pin order belong to the QML scene.
        with self._widget_lock:
            self._widget_preferences = json.loads(preferences)
            self._publish_widget()

    def _publish_widget(self):
        if self._widget_preferences is None or self._widget_track is None:
            return
        data, cover, swatches = self._widget_track
        prefs = self._widget_preferences
        stations = prefs["stations"] if data["connected"] else []
        current = next((s for s in stations if s["path"] == data["stationPath"]), None)
        recent = prefs["recentStations"] if data["connected"] else []
        if data["playing"] and current:
            recent = [current, *(s for s in recent if s["path"] != current["path"])][:3]
        if not data["track"] and stations:
            cover = prefs.get("idleCover", "")
        state = dict(data, theme=prefs["theme"], watchPlayer=self._watch_player,
                     albumColors=swatches if data["connected"] and data["track"] else [],
                     liveStation=prefs["liveStation"], stations=stations, recentStations=recent,
                     lastStation=recent[0] if recent else None,
                     canPin=current is not None and prefs["canEditPins"], pinned=bool(current and current["pinned"]),
                     loading=data["loading"] or (not data["connected"] and prefs["restoring"]))
        if (state, cover) != self._last_widget:
            self._last_widget = state, cover
            # Preference and pin updates can arrive minutes after the track
            # started. Re-anchor the clock without reloading on every tick.
            track, position = self._widget_position
            elapsed = position / 1000 if track == state["track"] else 0
            self.widgetStateChanged.emit(json.dumps(dict(state, elapsed=elapsed)), cover)

    def _widget_metadata(self, data, changed):
        if not changed:
            with self._widget_lock:
                self._widget_position = self.media_track, data["positionMs"]
            return
        # No Qt timers, animated colors, remote URLs or per-tick progress.
        state = {k: data[k] for k in ("connected", "title", "artist", "stationPath", "reconnecting",
                                      "canRate", "canSnooze", "loved", "thumbedDown")}
        state.update(loading=data["stationsPending"], track=data["trackId"], station=data["stationName"],
                     duration=data["lengthMs"] / 1000,
                     playing=data["status"] == "Playing", canSkip=data["canGoNext"],
                     starting=bool(data["trackId"]) and data["status"] == "Stopped")
        state["album"] = data["album"] if data["album"].strip().casefold() not in (
            data["title"].strip().casefold(), data["artist"].strip().casefold()) else ""
        if state["artist"].strip().casefold() == state["title"].strip().casefold():
            state["artist"] = ""
        with self._widget_lock:
            # The GUI may publish changed pins/preferences at this moment.
            # Expose track, cover, palette and position as one coherent update.
            self._widget_position = self.media_track, data["positionMs"]
            self._widget_track = state, self.art_url, self.media_swatches
            self._publish_widget()

    @Slot(str)
    def publishCarPlayStations(self, value):
        if self.carPlayConnected:
            self.carPlayStationsChanged.emit(value)

    @Slot(str)
    def publishCarPlayState(self, value):
        if self.carPlayConnected:
            self.carPlayStateChanged.emit(value)

    def carplay_tap(self, action, value):
        # The grid and Now Playing buttons are toggles. Resolve the intended
        # action at tap time, before a queued request can change the result.
        if action in ("toggle", "love", "ban"):
            snapshot = self._widget_track
            if not snapshot or value != snapshot[0]["track"]:
                return
            state = snapshot[0]
            if action == "toggle":
                action = "pause" if state["playing"] or state["reconnecting"] or state["starting"] else "resume"
            elif action == "love" and state["loved"]:
                action = "unlove"
            elif action == "ban" and state["thumbedDown"]:
                action = "unban"
        self.carplay_action(action, value)

    def carplay_action(self, action, value=""):
        if action in ("connected", "disconnected"):
            self._carplay_connected = action == "connected"
            self.carPlayConnectedChanged.emit()
        elif not self.carPlayConnected:
            return
        elif action in ("pin", "visualizer", "style", "pinStation", "unpinStation", "cardSize", "keepCards", "refresh"):
            self.playerRequested.emit(action, value)
        elif action in ("play", "pause", "resume", "stop", "next", "love", "unlove", "ban", "unban", "snooze"):
            # CarPlay and WidgetKit share the token-checked transport even
            # when there is no interactive phone window.
            self.widget_action(action, value)

    def emit_message(self, kind, data):
        if not self.stopping.is_set() and self.backend:
            if kind == "state":
                # Artwork is a delta and can arrive after the first playing snapshot.
                if self.media_track != data["trackId"] or "artwork" in data:
                    art = data.get("artwork", {})
                    self.art_url = art.get("artUrl", "")
                    if self.is_mobile:
                        # Reuse the exact local cover swatches the visualizer uses.
                        swatches = art.get("artPalette", {}).get("swatches", [])[:5]
                        total = sum(s["weight"] for s in swatches)
                        self.media_swatches = [
                            {"rgb": int(s["color"][1:], 16), "weight": max(1, round(100 * s["weight"] / total))}
                            for s in swatches
                        ] if self.art_url and total else []
                self.media_track = data["trackId"]
                identity = (self.media_track, data.get("audioStream"), data["status"], data["canGoNext"], data["stationPath"],
                            data["title"], data["artist"], data["album"], data["lengthMs"], self.art_url,
                            data["canRate"], data["loved"], data["thumbedDown"], data["connected"],
                            data["stationsPending"], data["stationName"], data["reconnecting"], data["canSnooze"],
                            self.media_swatches)
                changed = self.last_metadata != identity
                if self.is_mobile:
                    self._widget_metadata(data, changed)
                if changed:
                    self.last_metadata = identity
                    self.metadata.emit({**data, "artUrl": self.art_url})
            self.backend.line.emit(json.dumps({"type": kind, **data}))

    def serve(self):
        try:
            self.bridge.snapshot()
            while not self.stopping.is_set():
                entry = self.bridge.inbox.get()
                if entry is None:
                    break
                self.bridge.dispatch(*entry)
                # Preserve the order of pause and network commands. Reconcile
                # a path change dropped by a full inbox once the backlog clears.
                online = self.network_online
                if (online is not None and not getattr(self.bridge,"in_personal",False)
                        and self.bridge.offline == online and self.bridge.inbox.empty()):
                    self.bridge.dispatch("network", 0, online)
                del entry
        finally:
            self.bridge.shutdown()

    @Slot()
    def shutdown(self):
        # Wait for a current Qt image write, never for a network response.
        with self._artwork_lock:
            self.stopping.set()
        self.audio.release()
        try:
            self.bridge.inbox.put_nowait(None)
        except Full:
            pass
        if self.worker.is_alive():
            self.worker.join(timeout=0.3)


class PortableTask(QObject):
    platform: Platform
    started = Signal()
    line = Signal(str)
    finished = Signal(int, str, str)
    completed = Signal(int, int, str, str)
    activeChanged = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.action = ""
        self.serial = 0
        self.offered_release = None
        self.completed.connect(self.complete, Qt.QueuedConnection)

    @Property(bool, notify=activeChanged)
    def active(self):
        return bool(self.action)

    @Slot("QVariantList", bool)
    def start(self, args, stdin):
        host = self.platform
        self.serial += 1
        index = {"timeout": 2, "python3": 2}.get(args[0], 0)
        if args[1:2] == ["-k"]:
            index = 4
        self.action = Path(args[index]).name
        self.activeChanged.emit()
        options = args[index + 1:]
        if self.action == "native_pandora_link.py":
            host.backend = self
            if not host.worker.is_alive():
                host.worker.start()
        self.started.emit()
        if stdin:
            return
        if self.action == "audio-monitor":
            if options[0] == "--stream-source":
                host.audio.capture = True
                host.audio.spectrum.connect(self.line)
                return
            self.complete(self.serial, 0, "player.monitor 1", "")
        elif self.action == "bash":
            self.complete(self.serial, 0, "opaque", "")
        elif self.action == "hyprctl":
            host.layoutRequested.emit('action = "unset"' in options[-1])
            self.complete(self.serial, 0, "", "")
        elif self.action == "setup-deps":
            folder = Path(sys.executable).resolve().parent
            if folder.name == "runtime":
                folder = Path(os.environ["MICRO_PANDORA_LAUNCHER"]).parent if os.environ.get("MICRO_PANDORA_LAUNCHER") else folder.parent
            elif folder.name == "MacOS":
                folder = folder.parents[2]
            ok = QDesktopServices.openUrl(QUrl.fromLocalFile(str(folder)))
            self.complete(self.serial, int(not ok), "", "")
        elif self.action == "native_pandora_pulse.py":
            if sys.platform == "ios":
                quality = host.audio.output_description()
            else:
                from PySide6.QtMultimedia import QMediaDevices
                fmt = QMediaDevices.defaultAudioOutput().preferredFormat()
                quality = f"{fmt.sampleRate() / 1000:g} kHz · {fmt.channelCount()} channels" if fmt.isValid() else ""
            self.complete(self.serial, 0, quality, "")
        else:
            self.background(options)

    def update(self, options):
        import release_update
        # Keep both origins pinned to the checked release across the user's
        # decision to install. Never reselect a version on a download retry.
        if options == ["check"]:
            self.offered_release = None
            release = release_update.latest_desktop_release()
            if sys.platform == "win32":
                import windows_update
                windows_update.prepare(self.platform.update_cache, release)
            self.offered_release = release
            return release["tag_name"][1:]
        if len(options) != 2 or options[0] != "install":
            raise ValueError("Check for updates before installing.")
        release = self.offered_release
        if not release or release["tag_name"] != "v" + options[1]:
            raise ValueError("The update offer changed. Check for updates again.")
        if sys.platform == "win32":
            import windows_update
            return windows_update.prepare(self.platform.update_cache, release, install=True)
        return release_update.install_update(release, options[1])

    def background(self, options):
        action, serial = self.action, self.serial

        def run():
            from zipfile import BadZipFile
            from tarfile import TarError
            try:
                if action == "lyrics":
                    import lyrics
                    request = lyrics.bounded_request(
                        lambda: self.action == action and serial == self.serial and not self.platform.stopping.is_set())
                    if len(options) == 4 and options[3] == "radio":
                        text = lyrics.radio_text(*options[:2], request=request)
                        result = "#plain\n" + text if text else ""
                    else:
                        record = lyrics.lookup(*options, request=request)
                        result = record["syncedLyrics"] if record else ""
                elif action == "release-update":
                    result = self.update(options)
                elif action == "pins_store.py":
                    result = json.dumps({"pins": set_pin(self.platform.pins, json.loads(options[0]))})
                else:
                    raise ValueError
                response = (0, result, "")
            except (ValueError, OSError, HTTPException, RecursionError, KeyError, TypeError, BadZipFile,
                    subprocess.SubprocessError, TarError) as error:
                detail = getattr(error, "stderr", None) or str(error)
                response = (1, "", detail.strip()[:200] or "Could not complete the request. Try again.")
            if not self.platform.stopping.is_set():
                self.completed.emit(serial, *response)
                if (response[0] == 0 and action == "release-update" and options[:1] == ["install"]
                        and (sys.platform in ("darwin", "win32") or self.platform.nativeLinuxUpdateAvailable)):
                    self.platform.requestQuit()

        Thread(target=run, daemon=True).start()

    @Slot("QVariantMap", result=bool)
    def sendCommand(self, request):
        if self.action != "native_pandora_link.py":
            return False
        try:
            self.platform.enqueue("input", request)
        except Full:
            self.line.emit(json.dumps({"type": "error", "message": "Player busy. Try again."}))
            return False
        return True

    @Slot(str)
    def write(self, line):
        if self.action == "native_pandora_link.py":
            self.sendCommand(line)
        elif self.action == "pins_store.py":
            self.background([line])

    @Slot(int, int, str, str)
    def complete(self, serial, code, output, errors):
        if self.action and serial == self.serial:
            self.action = ""
            self.activeChanged.emit()
            self.finished.emit(code, output, errors)

    @Slot()
    def cancel(self):
        if self.action == "audio-monitor":
            self.platform.audio.capture = False
            self.platform.audio.spectrum.disconnect(self.line)
        if self.action and self.action != "native_pandora_link.py":
            self.complete(self.serial, 1, "", "")
