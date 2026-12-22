"""Display-scoped fullscreen fixture; no physical screen or OS setting changes."""
from types import SimpleNamespace

from PySide6.QtCore import QObject, QRect, QMargins, QSize, Qt, Signal
from PySide6.QtGui import QGuiApplication

from runtime.window_placement import MacDisplayFullscreen


class Display(QObject):
    availableGeometryChanged = Signal(QRect)

    def __init__(self, bounds):
        super().__init__()
        self.bounds = bounds

    def geometry(self):
        return self.bounds

    def availableGeometry(self):
        return self.bounds


class Window(QObject):
    screenChanged = Signal(object)

    def __init__(self, screen, frame, maximized=False):
        super().__init__()
        self.display = screen
        self.frame = frame
        self.state = Qt.WindowMaximized if maximized else Qt.WindowNoState
        self.normal_calls = self.maximized_calls = 0
        self.setProperty("displayFullscreen", False)

    def screen(self):
        return self.display

    def geometry(self):
        return self.frame

    def setGeometry(self, rect):
        # The persistence guard must already be set before filling the screen.
        assert self.property("displayFullscreen")
        self.frame = QRect(rect)

    def minimumSize(self):
        return QSize(560, 400)

    def frameMargins(self):
        return QMargins()

    def windowStates(self):
        return self.state

    def showNormal(self):
        self.normal_calls += 1
        self.state = Qt.WindowNoState

    def showMaximized(self):
        self.maximized_calls += 1
        self.state = Qt.WindowMaximized


def check():
    app = QGuiApplication([])
    left = Display(QRect(-1280, 27, 1280, 740))
    right = Display(QRect(0, 37, 1920, 1000))
    screens = [right, left]
    current = lambda: screens
    normal = QRect(-1180, 90, 800, 600)
    w = Window(left, normal)
    sibling = Window(right, QRect(100, 100, 500, 500))
    untouched = sibling.frame
    assert not MacDisplayFullscreen(w, lambda: True, screens=current).toggle()
    assert not MacDisplayFullscreen(w, lambda: False, screens=lambda: [left]).toggle()
    local = MacDisplayFullscreen(w, lambda: False, screens=current)
    assert local.toggle() and w.frame == left.bounds and sibling.frame == untouched
    assert w.property("displayFullscreen") and w.state == Qt.WindowNoState
    left.bounds = QRect(-1440, 27, 1440, 850)
    left.availableGeometryChanged.emit(left.bounds)
    assert w.frame == left.bounds
    assert local.toggle() and w.frame == normal and not w.property("displayFullscreen")
    assert sibling.frame == untouched and not sibling.property("displayFullscreen")

    zoom = Window(left, left.bounds, maximized=True)
    local = MacDisplayFullscreen(zoom, None, SimpleNamespace(normal_geometry=normal), screens=current)
    assert local.toggle() and zoom.normal_calls == 1 and zoom.frame == left.bounds
    assert local.toggle() and zoom.frame == normal and zoom.maximized_calls == 1

    # An undocked display must never leave a window at its offline position.
    assert local.toggle()
    screens.remove(left)
    zoom.display = right
    zoom.screenChanged.emit(right)
    assert not zoom.property("displayFullscreen") and right.bounds.contains(zoom.frame)
    assert zoom.maximized_calls == 2
    print("Mac display-relative fullscreen and geometry restoration passed")


if __name__ == "__main__":
    check()
