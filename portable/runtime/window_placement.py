"""Remember the normal desktop player in Qt logical, display-relative units."""
import json

from PySide6.QtCore import QObject, QIODevice, QRect, QSaveFile, QTimer, Qt
from PySide6.QtGui import QGuiApplication, QWindow


def read_layout(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if (isinstance(data, dict) and isinstance(data.get("name"), str)
                and isinstance(data.get("serial"), str)
                and all(type(data[k]) is int and abs(data[k]) < 100000
                        for k in ("x", "y", "width", "height"))
                and min(data["width"], data["height"]) > 0):
            return data
    except (OSError, ValueError, KeyError):
        pass
    return None


def screen_identity(screen):
    bounds = screen.geometry()
    return dict(name=screen.name(), serial=screen.serialNumber(),
                origin=[bounds.x(), bounds.y()])


def target_screen(screens, saved):
    if saved:
        if saved["serial"]:
            matches = [s for s in screens if s.serialNumber() == saved["serial"]]
        else:
            matches = [s for s in screens if s.name() == saved["name"]]
        if matches:
            # Identical monitors can share a name and have no reported serial.
            # Use their desktop locations to break ties, when available.
            named = [s for s in matches if s.name() == saved["name"]]
            candidates = named or matches
            return next((s for s in candidates
                         if screen_identity(s)["origin"] == saved.get("origin")), candidates[0])
    return None


def placement(screen, minimum, margins, saved, same_screen):
    bounds = screen.geometry()
    area = screen.availableGeometry().marginsRemoved(margins)
    width = min(area.width(), max(minimum.width(), saved["width"] if saved else 1449))
    height = min(area.height(), max(minimum.height(), saved["height"] if saved else 917))
    if saved and same_screen:
        x, y = saved["x"], saved["y"]
    elif not saved and (bounds.width(), bounds.height()) == (1710, 1112):
        # Match the chosen Retina layout exactly, in logical points.
        x, y = 133, 92
    else:
        # Center the outer window in the usable desktop, including its frame.
        x = area.x() - bounds.x() + (area.width() - width) // 2
        y = area.y() - bounds.y() + (area.height() - height) // 2
    return QRect(max(area.x(), min(bounds.x() + x, area.x() + area.width() - width)),
                 max(area.y(), min(bounds.y() + y, area.y() + area.height() - height)),
                 width, height)


class WindowPlacement(QObject):
    def __init__(self, window, path):
        super().__init__(window)
        self.window = window
        self.path = path
        saved = read_layout(path)
        match = target_screen(QGuiApplication.screens(), saved)
        screen = match or QGuiApplication.primaryScreen()
        window.setScreen(screen)
        window.create()  # Include native Windows caption and borders before showing.
        rect = placement(screen, window.minimumSize(), window.frameMargins(), saved, bool(match))
        window.setGeometry(rect)
        self.normal_geometry = QRect(rect)
        # Remember the initial display even if the user never drags the player.
        # A temporary fallback for a missing monitor must not replace its record.
        self.pending = None
        self.record_first_show = saved is None or (match is not None and "origin" not in saved)
        self.timer = QTimer(self, interval=400, singleShot=True)
        self.timer.timeout.connect(self.flush)
        # Cocoa can resize before reporting the maximized/fullscreen state.
        # Keep the previous normal frame until the native event has settled.
        self.settle = QTimer(self, interval=0, singleShot=True)
        self.settle.timeout.connect(self.capture)
        for signal in (window.xChanged, window.yChanged, window.widthChanged,
                       window.heightChanged, window.screenChanged):
            signal.connect(self.schedule)
        window.visibleChanged.connect(self.visibility_changed)
        # Qt can move a window several times during a single display change.
        # Let the window manager settle before checking the usable desktop.
        self.recovery = QTimer(self, interval=250, singleShot=True)
        self.recovery.timeout.connect(self.recover)
        self.recovered_frame = None
        app = QGuiApplication.instance()
        for screen in app.screens():
            self.watch_screen(screen)
        app.screenAdded.connect(self.watch_screen)
        app.screenRemoved.connect(self.schedule_recovery)
        app.aboutToQuit.connect(self.finish)

    def watch_screen(self, screen):
        screen.availableGeometryChanged.connect(self.schedule_recovery)
        screen.geometryChanged.connect(self.schedule_recovery)

    def schedule_recovery(self, *_):
        self.settle.stop()
        self.recovery.start()

    def recover(self):
        w = self.window
        if (w.property("displayFullscreen") or w.visibility() != QWindow.Windowed
                or w.windowStates() != Qt.WindowNoState):
            return
        screens = QGuiApplication.screens()
        if not screens:
            return
        screen = w.screen() if w.screen() in screens else QGuiApplication.primaryScreen()
        if not screen or screen.availableGeometry().isEmpty():
            return
        rect = w.geometry()
        if not any(s.availableGeometry().contains(w.frameGeometry()) for s in screens):
            offset = rect.topLeft() - screen.geometry().topLeft()
            saved = dict(x=offset.x(), y=offset.y(), width=rect.width(), height=rect.height())
            rect = placement(screen, w.minimumSize(), w.frameMargins(), saved, True)
            w.setGeometry(rect)
        # Preserve the saved display until the user moves or resizes the player.
        self.recovered_frame = QRect(w.geometry())
        self.normal_geometry = QRect(self.recovered_frame)

    def schedule(self, *_):
        if self.window.isVisible():
            self.settle.start()

    def finish(self):
        if self.settle.isActive():
            self.settle.stop()
            self.capture()
        self.flush()

    def visibility_changed(self, visible):
        if visible and self.record_first_show:
            self.record_first_show = False
            self.schedule()
        elif not visible:
            self.finish()

    def capture(self):
        w = self.window
        if self.recovery.isActive() or self.recovered_frame == w.geometry():
            return
        if (w.property("displayFullscreen") or w.visibility() not in (QWindow.Windowed, QWindow.Hidden)
                or w.windowStates() != Qt.WindowNoState):
            return
        screen = w.screen()
        if not screen or not screen.geometry().intersects(w.geometry()):
            return
        self.recovered_frame = None
        self.normal_geometry = QRect(w.geometry())
        pos = self.normal_geometry.topLeft() - screen.geometry().topLeft()
        self.pending = dict(**screen_identity(screen), x=pos.x(), y=pos.y(), width=w.width(), height=w.height())
        self.timer.start()

    def flush(self):
        if self.pending is None:
            return
        file = QSaveFile(str(self.path))
        if file.open(QIODevice.WriteOnly):
            file.write(json.dumps(self.pending).encode())
            if file.commit():
                self.pending = None


class MacDisplayFullscreen(QObject):
    """Fill one display on shared macOS Spaces without creating a fullscreen Space."""
    def __init__(self, window, separate_spaces, placement=None, screens=QGuiApplication.screens):
        super().__init__(window)
        self.window = window
        self.separate_spaces = separate_spaces
        self.placement = placement
        self.screens = screens
        self.previous = None
        self.screen = None
        window.screenChanged.connect(self.screen_changed)

    def toggle(self):
        if self.previous is not None:
            self.restore()
            return True
        # Native fullscreen is safe on a single screen or when each display
        # has a Space of its own. If the native query is unavailable, prefer
        # the non-blanking fallback on multi-display Cocoa desktops.
        if len(self.screens()) < 2 or (self.separate_spaces and self.separate_spaces()):
            return False
        w = self.window
        screen = w.screen()
        if not screen or screen.availableGeometry().isEmpty():
            return False
        maximized = bool(w.windowStates() & Qt.WindowMaximized)
        before = self.placement.normal_geometry if maximized and self.placement else w.geometry()
        self.previous = QRect(before), maximized
        self.screen = screen
        w.setProperty("displayFullscreen", True)
        screen.availableGeometryChanged.connect(self.resize)
        if maximized:
            w.showNormal()
        self.resize()
        return True

    def resize(self, *_):
        if self.screen is not None and not self.screen.availableGeometry().isEmpty():
            # The window is already frameless. Leave the menu bar and Dock
            # under macOS control instead of hiding them on every display.
            self.window.setGeometry(self.screen.availableGeometry())

    def screen_changed(self, screen):
        if self.previous is not None and screen != self.screen:
            # If the original display disappeared, restore on the available
            # replacement rather than following it with an enlarged window.
            self.restore()

    def restore(self):
        w = self.window
        rect, maximized = self.previous
        screen = self.screen
        self.previous = self.screen = None
        if screen in self.screens():
            screen.availableGeometryChanged.disconnect(self.resize)
        if not any(s.availableGeometry().intersects(rect) for s in self.screens()):
            current = w.screen()
            if current:
                rect = placement(current, w.minimumSize(), w.frameMargins(), None, False)
        w.setGeometry(rect)
        if maximized:
            w.showMaximized()
        w.setProperty("displayFullscreen", False)
