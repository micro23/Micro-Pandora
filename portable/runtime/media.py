"""System media commands use the same serialized queue as the player."""
import ctypes as ct
from pathlib import Path
import sys
import unicodedata

from PySide6.QtCore import QAbstractNativeEventFilter, QEvent, QObject, QPoint, Qt, Slot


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
        api.updateStatusItem.argtypes = [ct.c_char_p, ct.c_char_p, ct.c_bool, ct.c_bool, ct.c_bool]
        api.updateStatusItem.restype = None
        api.statusBackground.argtypes = [ct.c_bool]
        api.statusBackground.restype = None
        api.updateNotch.argtypes = [ct.c_char_p, ct.c_bool, ct.c_bool]
        api.updateNotch.restype = None
        api.notchAudio.argtypes = [ct.c_char_p, ct.c_size_t]
        api.notchAudio.restype = None
        host.audio.meter = api.notchAudio
        api.statusAnchor.restype = None
        api.removeStatusItem.restype = None
        api.installStatusItem(self.action, bytes(Path(__file__).parent / "assets" / "micro-pandora.png"))
        self.update({})
        full.installEventFilter(self)
        full.visibilityChanged.connect(self.background)
        self.background()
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

    @Slot()
    def background(self):
        self.api.statusBackground(not self.full.isVisible() or bool(self.full.windowStates() & Qt.WindowMinimized))

    @Slot(object)
    def update(self, data):
        artist, title = data.get("artist", ""), data.get("title", "")
        label = title if artist.casefold() == title.casefold() else " — ".join(filter(None, (artist, title)))
        self.api.updateStatusItem((label or "Micro-Pandora").encode(), title.encode(),
                                  bool(data.get("stationPath")),
                                  data.get("status") == "Playing", bool(data.get("canGoNext")))

        status = data.get("status")
        self.api.updateNotch(data.get("artUrl", "").encode(),
                             bool(title) and status in ("Playing", "Paused"), status == "Playing")

    def anchor(self):
        x, y = ct.c_int(), ct.c_int()
        self.api.statusAnchor(ct.byref(x), ct.byref(y))
        return QPoint(x.value, y.value)


def now_playing_fields(data):
    """Keep the original spelling, omitting duplicate artist and album lines."""
    seen = set()
    fields = []
    for key in ("title", "artist", "album"):
        value = data[key].strip()
        normalized = unicodedata.normalize("NFC", " ".join(value.casefold().split()))
        fields.append("" if normalized in seen else value)
        seen.add(normalized)
    return fields


class AppleMedia(QObject):
    def __init__(self, host):
        super().__init__(host)
        self.host = host
        library = Path(__file__).parent / "media.dylib"
        self.api = ct.CDLL(None if sys.platform == "ios" else str(library))
        self.rate_track = ""
        self.handler = ct.CFUNCTYPE(None, ct.c_char_p)(self.command)
        self.api.registerCommands.argtypes = [type(self.handler)]
        self.api.registerCommands.restype = None
        self.api.registerCommands(self.handler)
        self.api.updateNowPlaying.argtypes = [ct.c_char_p] * 4 + [ct.c_double] * 2 + [ct.c_bool] * 2
        self.api.updateNowPlaying.restype = None
        if sys.platform == "ios":
            self.api.updateFeedback.argtypes = [ct.c_bool] * 3
            self.api.updateFeedback.restype = None
        host.metadata.connect(self.update)
        if sys.platform == "ios" and hasattr(self.api, "registerWidgetHandler"):
            self.widget_handler = ct.CFUNCTYPE(None, ct.c_char_p, ct.c_char_p)(
                lambda action, value: host.playerRequested.emit(action.decode(), value.decode()))
            self.api.registerWidgetHandler.argtypes = [type(self.widget_handler)]
            self.api.registerWidgetHandler.restype = None
            self.api.updateWidgetState.argtypes = [ct.c_char_p, ct.c_char_p]
            self.api.updateWidgetState.restype = None
            host.widgetStateChanged.connect(self.update_widget)
            self.api.registerWidgetHandler(self.widget_handler)
            host.enable_widgets()
        if sys.platform == "ios" and hasattr(self.api, "registerCarPlayActionHandler"):
            self.carplay_handler = ct.CFUNCTYPE(None, ct.c_char_p, ct.c_char_p)(self.carplay_action)
            self.api.registerCarPlayActionHandler.argtypes = [type(self.carplay_handler)]
            self.api.registerCarPlayActionHandler.restype = None
            for setter in (self.api.updateCarPlayStations, self.api.updateCarPlayState):
                setter.argtypes = [ct.c_char_p]
                setter.restype = None
            host.carPlayStationsChanged.connect(self.update_carplay_stations)
            host.carPlayStateChanged.connect(self.update_carplay_state)
            self.api.registerCarPlayActionHandler(self.carplay_handler)

    def command(self, command):
        if command in (b"like", b"dislike", b"unrate"):
            track = self.rate_track
            if track:
                rating = {b"like": "UP", b"dislike": "DOWN", b"unrate": ""}[command]
                self.host.media("rate", {"track": track, "rating": rating})
        else:
            self.host.media(command.decode())

    def carplay_action(self, action, value):
        action = action.decode("utf-8", "replace") if action else ""
        value = value.decode("utf-8", "replace") if value else ""
        self.host.carplay_action(action, value)

    def update_carplay_stations(self, value):
        self.api.updateCarPlayStations(value.encode())

    def update_carplay_state(self, value):
        self.api.updateCarPlayState(value.encode())

    @Slot(str, str)
    def update_widget(self, state, cover):
        self.api.updateWidgetState(state.encode(), cover.encode())

    @Slot(object)
    def update(self, data):
        if sys.platform == "ios":
            self.rate_track = data["trackId"] if data["canRate"] else ""
            self.api.updateFeedback(data["canRate"], data["loved"], data["thumbedDown"])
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
