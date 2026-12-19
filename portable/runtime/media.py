"""System media commands use the same serialized queue as the player."""
import ctypes as ct
import json
from pathlib import Path
import sys
from threading import Lock
import unicodedata

from PySide6.QtCore import QAbstractNativeEventFilter, QEvent, QObject, Slot, Qt


class MacStatus(QObject):
    def __init__(self, app, host, full, api):
        super().__init__(host)
        self.api = api
        self.full = full
        self.app = app
        self.host = host
        self.action = ct.CFUNCTYPE(None, ct.c_char_p)(
            lambda key: app.exit(0) if key == b"quit" else host.trayAction.emit(key.decode()))
        api.installStatusItem.restype = None
        api.updateNotch.argtypes = [ct.c_char_p, ct.c_bool, ct.c_bool]
        api.updateNotch.restype = None
        api.notchAudio.argtypes = [ct.c_char_p, ct.c_size_t]
        api.notchAudio.restype = None
        host.audio.meter = api.notchAudio
        api.placeMiniPlayer.argtypes = [ct.c_void_p]
        api.placeMiniPlayer.restype = None
        api.removeStatusItem.restype = None
        api.installStatusItem(self.action, bytes(Path(__file__).parent / "assets" / "micro-pandora.png"))
        self.update({})
        full.installEventFilter(self)
        host.metadata.connect(self.update)
        app.aboutToQuit.connect(self.remove)

    def eventFilter(self, obj, event):
        # Destroying a full-screen NSWindow also destroys the frame AppKit
        # needs to restore it. Keep that window until the app actually quits.
        if (event.type() == QEvent.Close and obj == self.full and self.full.isVisible()
                and not self.app.isSavingSession() and not self.host.stopping.is_set()):
            event.ignore()
            self.host.trayAction.emit("hide")
            return True
        return False

    @Slot()
    def remove(self):
        self.host.audio.meter = None
        self.api.removeStatusItem()

    @Slot(object)
    def update(self, data):
        title = data.get("title")
        status = data.get("status")
        self.api.updateNotch(data.get("artUrl", "").encode(),
                             bool(title) and status in ("Playing", "Paused"), status == "Playing")

    def place_mini(self, window):
        self.api.placeMiniPlayer(int(window.winId()))


def now_playing_fields(data):
    """Keep the original spelling, omitting duplicate artist and album lines."""
    seen = set()
    fields = []
    for key in ("title", "artist", "album"):
        value = data[key].strip()
        normalized = unicodedata.normalize("NFC", " ".join(value.casefold().split()))
        fields.append("" if normalized in seen else value)
        seen.add(normalized)
    # Compact Now Playing surfaces often show only two lines.
    station = data.get("stationName", "").strip()
    if fields[0] and not fields[1] and station and unicodedata.normalize(
            "NFC", " ".join(station.casefold().split())) not in seen:
        fields[1] = station
    return fields


class AppleMedia(QObject):
    def __init__(self, host):
        super().__init__(host)
        self.host = host
        self.phone = sys.platform == "ios"
        library = Path(__file__).parent / "media.dylib"
        self.api = ct.CDLL(None if sys.platform == "ios" else str(library))
        self.rate_track = ""
        self.pin_station = ""
        self.previous_station = ""
        self.handler = ct.CFUNCTYPE(None, ct.c_char_p)(self.command)
        self.api.registerCommands.argtypes = [type(self.handler)]
        self.api.registerCommands.restype = None
        self.api.registerCommands(self.handler)
        if self.phone:
            self.phone_lock = Lock()
            self.phone_track = None
            self.phone_view = {}
            self.api.updatePhoneNowPlaying.argtypes = [ct.c_char_p]
            self.api.updatePhoneNowPlaying.restype = ct.c_bool
            self.api.updatePhoneSpectrum.argtypes = [ct.c_char_p, ct.c_char_p, ct.c_size_t, ct.c_double]
            self.api.updatePhoneSpectrum.restype = None
            host.audio.artworkReady.connect(self.update_spectrum)
            host.phoneMediaChanged.connect(self.update_phone)
        else:
            self.api.updateNowPlaying.argtypes = [ct.c_char_p] * 4 + [ct.c_double] * 2 + [ct.c_bool] * 2
            self.api.updateNowPlaying.restype = None
        # iOS copies the snapshot on the worker and posts to Apple's main
        # dispatch queue. A locked phone may not service Qt's event loop.
        host.metadata.connect(self.update, Qt.DirectConnection if self.phone else Qt.AutoConnection)
        if sys.platform == "ios" and hasattr(self.api, "registerWidgetHandler"):
            self.widget_handler = ct.CFUNCTYPE(ct.c_int32, ct.c_char_p, ct.c_char_p)(
                lambda action, value: int(host.widget_action(action.decode(), value.decode())))
            self.api.registerWidgetHandler.argtypes = [type(self.widget_handler)]
            self.api.registerWidgetHandler.restype = None
            self.api.updateWidgetState.argtypes = [ct.c_char_p, ct.c_char_p]
            self.api.updateWidgetState.restype = None
            # The C entry point copies both strings and schedules its own main
            # queue work. A locked phone may not service queued Qt connections.
            host.widgetStateChanged.connect(self.update_widget, Qt.DirectConnection)
            self.api.registerWidgetHandler(self.widget_handler)
            host.enable_widgets()
        if sys.platform == "ios" and hasattr(self.api, "registerCarPlayActionHandler"):
            self.api.radioCarVideo.argtypes = [ct.c_uint64, ct.c_char_p]
            self.api.radioCarVideo.restype = None
            self.api.prepareCarVideo.argtypes = [ct.c_char_p, ct.c_size_t]
            self.api.prepareCarVideo.restype = None
            self.api.carVideoClock.argtypes = [ct.c_double, ct.c_bool, ct.c_double]
            self.api.carVideoClock.restype = ct.c_double
            self.api.stopCarVideo.argtypes = []
            self.api.stopCarVideo.restype = ct.c_double
            host.audio.video = self.api
            self.carplay_handler = ct.CFUNCTYPE(None, ct.c_char_p, ct.c_char_p)(self.carplay_action)
            self.api.registerCarPlayActionHandler.argtypes = [type(self.carplay_handler)]
            self.api.registerCarPlayActionHandler.restype = None
            for setter in (self.api.updateCarPlayStations, self.api.updateCarPlayState):
                setter.argtypes = [ct.c_char_p]
                setter.restype = None
            host.carPlayStationsChanged.connect(self.update_carplay_stations)
            host.carPlayStateChanged.connect(self.update_carplay_state)
            self.api.registerCarPlayActionHandler(self.carplay_handler)
            host.enable_carplay()

    def command(self, command):
        if command == b"previousStation":
            if self.previous_station:
                self.host.playerRequested.emit("play", self.previous_station)
        elif command in (b"addPin", b"removePin"):
            if self.pin_station:
                self.host.playerRequested.emit(command.decode(), self.pin_station)
        elif command in (b"like", b"dislike", b"unrate"):
            track = self.rate_track
            if track:
                rating = {b"like": "UP", b"dislike": "DOWN", b"unrate": ""}[command]
                self.host.media("rate", {"track": track, "rating": rating})
        else:
            self.host.media(command.decode())

    def carplay_action(self, action, value):
        action = action.decode("utf-8", "replace") if action else ""
        value = value.decode("utf-8", "replace") if value else ""
        if action == "disconnected":
            self.host.audio.restore_audio()
        if action in ("render", "watch", "audioOnly"):
            if self.host.carPlayConnected:
                self.host.audio.car_video(action, value)
            return
        self.host.carplay_tap(action, value)

    def update_carplay_stations(self, value):
        self.api.updateCarPlayStations(value.encode())

    def update_carplay_state(self, value):
        self.api.updateCarPlayState(value.encode())

    @Slot(str, str)
    def update_widget(self, state, cover):
        self.api.updateWidgetState(state.encode(), cover.encode())

    def _publish_phone(self, data):
        self.rate_track = data["track"] if data["canRate"] else ""
        self.pin_station = data["stationPath"] if data.get("canPin") else ""
        self.previous_station = data.get("previousStation", "") if data["track"] else ""
        return self.api.updatePhoneNowPlaying(json.dumps(data).encode())

    @Slot(str)
    def update_phone(self, state):
        view = json.loads(state)
        with self.phone_lock:
            # QML supplies styling, pins and history. Discard stale scene
            # events delivered after the worker has already changed songs.
            track = self.phone_track
            if track is not None:
                if view["track"] != track["track"] or view["stationPath"] != track["stationPath"]:
                    return
                elapsed = view["elapsed"]
                view.update(track)
                view["elapsed"] = max(elapsed, track["elapsed"])
            self.phone_view = view
            capture = self._publish_phone(view)
        self.host.audio.artwork_stream = view.get("stream", "") if capture and view["playing"] else ""

    @Slot(str, bytes, float)
    def update_spectrum(self, stream, levels, elapsed):
        if stream and stream == self.host.audio.artwork_stream:
            self.api.updatePhoneSpectrum(stream.encode(), levels, len(levels), elapsed)

    @Slot(object)
    def update(self, data):
        if self.phone:
            title, artist, album = now_playing_fields(data)
            track = {key: data[key] for key in ("stationPath", "artUrl", "canRate", "loved", "thumbedDown")}
            track.update(track=data["trackId"], title=title, artist=artist, album=album,
                         stream="" if data.get("isAd") else data.get("audioStream", ""),
                         station=data.get("stationName", ""), duration=data["lengthMs"] / 1000,
                         elapsed=data["positionMs"] / 1000, playing=data["status"] == "Playing",
                         canSkip=data["canGoNext"])
            with self.phone_lock:
                self.phone_track = track
                view = self.phone_view
                if view.get("stationPath") != track["stationPath"]:
                    view = {}
                elif view.get("track") != track["track"]:
                    # Never attach a previous song's backdrop to a new one.
                    view = {key: view[key] for key in ("previousStation", "canPin", "pinned") if key in view}
                self._publish_phone({**view, **track})
            return
        self.api.updateNowPlaying(*(field.encode() for field in now_playing_fields(data)), data["artUrl"].encode(),
                                  data["lengthMs"] / 1000, data["positionMs"] / 1000,
                                  data["status"] == "Playing", data["canGoNext"])


class WindowsKeys(QAbstractNativeEventFilter):
    keys = {0xB3: "toggle", 0xB0: "next", 0xB2: "stop"}

    def __init__(self, app, host):
        super().__init__()
        self.host = host
        self.registered = set()
        app.installNativeEventFilter(self)
        host.metadata.connect(self.update)
        app.aboutToQuit.connect(self.clear)

    def update(self, data):
        if not data["stationPath"]:
            self.clear()
            return
        for key in self.keys:
            if key not in self.registered and ct.windll.user32.RegisterHotKey(None, key, 0x4000, key):
                self.registered.add(key)

    def clear(self):
        for key in self.registered:
            ct.windll.user32.UnregisterHotKey(None, key)
        self.registered.clear()

    def nativeEventFilter(self, eventType, message):
        from ctypes.wintypes import MSG
        event = MSG.from_address(int(message))
        if event.message == 0x312 and event.wParam in self.registered:
            self.host.media(self.keys[event.wParam])
            return True, 0
        return False, 0
