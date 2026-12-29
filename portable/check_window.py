"""Run with QT_QPA_PLATFORM=cocoa or windows for native window checks."""
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from PySide6.QtCore import QMargins, QRect, QSize, Qt
from PySide6.QtGui import QGuiApplication, QWindow
from PySide6.QtTest import QTest

from runtime.window_placement import WindowPlacement, placement, read_layout, screen_identity, target_screen


def display(name, serial, bounds, work):
    return SimpleNamespace(name=lambda: name, serialNumber=lambda: serial,
                           geometry=lambda: bounds, availableGeometry=lambda: work)


def check_layout():
    mac = display("Built-in", "", QRect(0, 0, 1710, 1112), QRect(0, 38, 1710, 1013))
    left = display("External", "123", QRect(-1280, 0, 1280, 800), QRect(-1280, 0, 1280, 760))
    minimum = QSize(850, 600)
    assert placement(mac, minimum, QMargins(), None, False) == QRect(133, 92, 1449, 917)
    wide = display("Desktop", "456", QRect(0, 0, 1920, 1080), QRect(0, 0, 1920, 1040))
    assert placement(wide, minimum, QMargins(8, 32, 8, 8), None, False) == QRect(235, 73, 1449, 917)
    custom = dict(x=174, y=109, width=1440, height=900)
    assert placement(mac, minimum, QMargins(), custom, True) == QRect(174, 109, 1440, 900)
    saved = dict(name="Old port", serial="123", x=100, y=60, width=960, height=640)
    assert target_screen([mac, left], saved) is left
    assert target_screen([mac], saved) is None
    twins = [display("Same model", "", s.geometry(), s.availableGeometry()) for s in (wide, left)]
    identity = screen_identity(twins[1])
    assert target_screen(twins, identity) is twins[1]
    assert target_screen(twins[::-1], identity) is twins[1]
    assert target_screen([left, wide], dict(identity, serial="456")) is wide
    frame = QMargins(8, 32, 8, 8)
    assert placement(left, minimum, frame, saved, True) == QRect(-1180, 60, 960, 640)
    saved.update(x=-500, y=2000, width=2300, height=1800)
    assert placement(left, minimum, frame, saved, True) == QRect(-1272, 32, 1264, 720)


def check_window():
    app = QGuiApplication([])
    with TemporaryDirectory() as directory:
        path = Path(directory) / "window.json"
        path.write_text('{"width": 0}')
        assert read_layout(path) is None
        expected = None
        for _ in range(2):
            win = QWindow()
            win.setFlags(Qt.Window | Qt.FramelessWindowHint)
            win.setOpacity(0)
            tracker = WindowPlacement(win, path)
            win.show()
            QTest.qWait(100)
            if expected is not None:
                assert win.geometry() == expected, win.geometry()
                win.hide()
                break
            tracker.finish()
            assert read_layout(path)["origin"] == screen_identity(win.screen())["origin"]
            original = win.geometry()
            previous = read_layout(path)
            tracker.schedule_recovery()
            win.setGeometry(original.translated(-2 * original.width(), 0))
            QTest.qWait(350)
            tracker.finish()
            assert win.screen().availableGeometry().contains(win.geometry()), win.geometry()
            assert read_layout(path) == previous
            expected = original.adjusted(40, 30, -50, -60)
            win.setGeometry(expected)
            QTest.qWait(100)
            win.showMaximized()
            QTest.qWait(600)
            tracker.finish()
            assert read_layout(path)["width"] == expected.width(), path.read_text()
            win.hide()
            win.close()


if __name__ == "__main__":
    check_layout()
    check_window()
    print("Passed desktop placement and reopening checks")
