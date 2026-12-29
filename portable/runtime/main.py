"""Standalone Micro-Pandora entry point for Qt Quick."""
import json
import os
from pathlib import Path
import sys

from PySide6.QtCore import QEvent, QStandardPaths, Qt, QUrl, QTimer
from PySide6.QtGui import QCursor, QFontDatabase, QIcon, QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine, qmlRegisterType
from PySide6.QtQuick import QQuickWindow
from PySide6.QtQuickControls2 import QQuickStyle

from tasks import Platform, PortableTask
from media import AppleMedia, MacStatus, WindowsKeys

ASSETS = Path(__file__).resolve().parent / "assets"
os.environ.setdefault("SSL_CERT_FILE", str(ASSETS / "cacert.pem"))


def tray_icon(app, host, icon):
    from PySide6.QtWidgets import QMenu, QSystemTrayIcon

    if not QSystemTrayIcon.isSystemTrayAvailable():
        return None
    class Tray(QSystemTrayIcon):
        def event(self, event):
            if event.type() == QEvent.Wheel and event.angleDelta().y() < 0:
                host.trayAction.emit("next")
                return True
            return super().event(event)

    tray = Tray(icon, app)
    tray.setToolTip("Micro-Pandora")
    menu = QMenu()
    for label, action in (("Open player", "full"), ("Mini player", "mini"), ("Play / Pause", "toggle"),
                          ("Next", "next"), ("Stop", "stop"), ("Preferences", "settings")):
        menu.addAction(label, lambda checked=False, key=action: host.trayAction.emit(key))
    menu.addSeparator()
    menu.addAction("Quit Micro-Pandora", host.requestQuit)
    tray.menu = menu

    def activate(reason):
        if app.keyboardModifiers() & Qt.ShiftModifier:
            menu.popup(QCursor.pos())
        elif reason == QSystemTrayIcon.Trigger:
            host.trayAction.emit("mini")
        elif reason == QSystemTrayIcon.Context:
            host.trayAction.emit("full")
        elif reason == QSystemTrayIcon.MiddleClick:
            host.trayAction.emit("toggle")

    tray.activated.connect(activate)
    host.notifyRequested.connect(tray.showMessage)
    host.metadata.connect(lambda data: tray.setToolTip(data["title"] or "Micro-Pandora"))
    tray.show()
    return tray


def mac_windows(app, host, root):
    import ctypes

    native = ctypes.CDLL(str(ASSETS.parent / "media.dylib"))
    native.presentPlayerApp.restype = None
    full, = [win for win in app.allWindows() if win.objectName() == "fullWindow"]
    mini, = [win for win in app.allWindows() if win.objectName() == "miniWindow"]
    host.tray = MacStatus(app, host, full, native)
    from window_placement import MacDisplayFullscreen
    separate_spaces = getattr(native, "playerDisplaysHaveSeparateSpaces", None)
    if separate_spaces is not None:
        separate_spaces.argtypes = []
        separate_spaces.restype = ctypes.c_bool
    host.mac_fullscreen = MacDisplayFullscreen(
        full, separate_spaces, getattr(host, "placement", None))

    def place_mini():
        if not mini.isVisible():
            return
        host.tray.place_mini(mini)

    def present(window):
        native.presentPlayerApp()
        states = window.windowStates()
        if states & Qt.WindowMinimized:
            # macOS keeps the zoom flag while minimized. showNormal() loses it.
            window.setWindowStates(states & ~Qt.WindowMinimized)
        if not window.isVisible():
            window.show()
        window.raise_()
        window.requestActivate()

    def activated(state):
        # Qt also sends ApplicationActive for Dock reopens while already active.
        if state != Qt.ApplicationActive or host.stopping.is_set():
            return
        if mini.isVisible() or root.property("miniActive"):
            return
        if not full.isVisible() or full.windowStates() & Qt.WindowMinimized:
            host.trayAction.emit("full")

    def tray_action(action):
        if action == "reposition-mini":
            QTimer.singleShot(0, place_mini)
        if action == "mini":
            def reveal_mini():
                # Ignore stale callbacks after switching back to the full player.
                if not root.property("miniActive") or host.stopping.is_set():
                    return
                # A native macOS window can lose visibility with its owner
                # even while the QML popup's visible binding remains true.
                if not mini.isVisible():
                    mini.show()
                place_mini()
                present(mini)
                print("Menu bar opened mini", mini.isVisible(), mini.visibility(), flush=True)
            QTimer.singleShot(100, reveal_mini)

    root.presentPlayer.connect(lambda: present(full))
    mini.visibleChanged.connect(place_mini)
    mini.visibleChanged.connect(lambda visible: QTimer.singleShot(0, place_mini) if visible else None)
    mini.widthChanged.connect(place_mini)
    mini.heightChanged.connect(place_mini)
    mini.screenChanged.connect(place_mini)
    host.trayAction.connect(tray_action)
    app.applicationStateChanged.connect(activated, Qt.QueuedConnection)


def create(app, mobile, client=None):
    app.setOrganizationName("micro23")
    app.setApplicationName("Micro-Pandora")
    if sys.platform == "linux" and not (mobile or is_tv()):
        app.setDesktopFileName("io.github.micro23.MicroPandora")
    QQuickStyle.setStyle("Basic")
    for font in (ASSETS / "fonts").glob("*.ttf"):
        if QFontDatabase.addApplicationFont(str(font)) < 0:
            raise RuntimeError(f"Could not load {font.name}")
    icon = QIcon(str(ASSETS / "micro-pandora.png"))
    app.setWindowIcon(icon)
    state = Path(QStandardPaths.writableLocation(QStandardPaths.AppLocalDataLocation))
    cache = Path(QStandardPaths.writableLocation(QStandardPaths.CacheLocation))
    tv = is_tv()
    host = Platform(state, cache, mobile, client, tv=tv)
    PortableTask.platform = host
    qmlRegisterType(PortableTask, "MicroPandora.Platform", 1, 0, "PortableTask")
    engine = QQmlApplicationEngine()
    engine.addImportPath(str(ASSETS / "imports"))
    engine.rootContext().setContextProperty("AppPlatform", host)
    engine.rootContext().setContextProperty("AppManifest", json.loads((ASSETS / "manifest.json").read_text()))
    app.aboutToQuit.connect(host.shutdown)
    host.quitRequested.connect(app.quit)
    host.setParent(app)
    engine.setParent(app)
    engine.load(QUrl.fromLocalFile(str(ASSETS / ("Phone.qml" if mobile else "Desktop.qml"))))
    if not engine.rootObjects():
        raise RuntimeError("Could not load the player")
    cocoa = not mobile and sys.platform == "darwin" and app.platformName() == "cocoa"
    host.tray = None if mobile or tv or client or cocoa else tray_icon(app, host, icon)
    if client is None:
        if sys.platform == "win32":
            from windows_update import cleanup
            QTimer.singleShot(2500, cleanup)
            host.commands = WindowsKeys(app, host)
    app.setQuitOnLastWindowClosed(not (cocoa or host.tray or tv))

    def layout(maximized):
        for window in app.allWindows():
            if window.objectName() == "fullWindow":
                window.showMaximized() if maximized else window.showNormal()
    host.layoutRequested.connect(layout)

    def show_player(action):
        if action in ("full", "settings"):
            for window in app.allWindows():
                if window.objectName() == "fullWindow":
                    if window.windowStates() & Qt.WindowMinimized:
                        window.setWindowStates(window.windowStates() & ~Qt.WindowMinimized)
                    window.raise_()
                    window.requestActivate()

    if cocoa:
        mac_windows(app, host, engine.rootObjects()[0])
    else:
        host.trayAction.connect(show_player)
    # The menu bar view and system playback session are independent.
    if client is None and sys.platform in ("ios", "darwin"):
        host.commands = AppleMedia(host)
    return engine, host


def update_marker():
    """Only acknowledge a fresh staging directory belonging to this launch."""
    ready = os.environ.pop("MICRO_PANDORA_UPDATE_READY", "")
    base = Path(sys.executable).resolve().parent.parent
    prefix, name = ".micro-pandora-update-", "ready"
    if sys.platform == "darwin":
        import tempfile
        ready = next((arg.partition("=")[2] for arg in sys.argv if arg.startswith("--update-ready=")), "")
        base, prefix = Path(tempfile.gettempdir()).resolve(), "micro-pandora-update-"
    elif sys.platform == "win32":
        launcher = os.environ.get("MICRO_PANDORA_LAUNCHER")
        if launcher:
            base = Path(launcher).resolve().parent
        prefix, name = ".mp-update-", "player-ready"
    elif sys.platform != "linux":
        return None
    marker = Path(ready)
    if (marker.is_absolute() and marker.name == name and marker.parent.name.startswith(prefix)
            and not marker.parent.is_symlink() and marker.parent.resolve().parent == base
            and marker.parent.is_dir() and not marker.exists()):
        return marker
    return None


def main():
    if "--check-connection" in sys.argv:
        from native_pandora_rest import DirectPandora
        DirectPandora(session_store=None).check_connection()
        print("Pandora connection verified.")
        return 0
    if "--smoke-test" in sys.argv:
        if sys.platform == "darwin" and getattr(sys, "frozen", False):
            from vault import MacStore
            if MacStore.helper.exists() or "--require-keychain" in sys.argv:
                MacStore(None).record("check", b"")
        import ssl
        context = ssl.create_default_context()
        if not context.check_hostname or not context.get_ca_certs():
            raise RuntimeError("Missing TLS trust store")
    tv = is_tv()
    mobile = sys.platform == "ios" or "--phone" in sys.argv
    if mobile or tv:
        app = QGuiApplication(sys.argv)
    else:
        from PySide6.QtWidgets import QApplication
        app = QApplication(sys.argv)
    engine, host = create(app, mobile)
    if "--smoke-test" in sys.argv:
        def verify():
            visible = any(w.isVisible() and w.width() > 250 for w in app.allWindows())
            app.exit(0 if visible and host.worker.is_alive() else 1)
        QTimer.singleShot(1300, verify)
    if not (mobile or tv):
        marker = update_marker()
        if marker is not None:
            def acknowledge_update():
                if engine.rootObjects() and any(w.isVisible() for w in app.allWindows()) and host.worker.is_alive():
                    try:
                        marker.touch(mode=0o600, exist_ok=False)
                    except OSError:
                        pass
            QTimer.singleShot(1500, acknowledge_update)
    result = app.exec()
    engine.deleteLater()
    app.sendPostedEvents(None, QEvent.DeferredDelete)
    return result


def is_android():
    return (sys.platform == "android" or hasattr(sys, "getandroidapilevel")
            or bool(os.environ.get("ANDROID_ARGUMENT")))


def is_tv():
    return is_android() or "--firetv" in sys.argv


if __name__ == "__main__":
    sys.exit(main())
