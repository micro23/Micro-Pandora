"""Session-only desktop entry point. Ship only inside the isolated preview stage."""
from pathlib import Path
from tempfile import TemporaryDirectory
import ssl
import sys

from PySide6.QtCore import QEvent, QSettings, QTimer
from PySide6.QtQuick import QQuickItem
from PySide6.QtWidgets import QApplication

from main import create


def open_session(app, profile):
    state = profile / "state"
    state.mkdir(mode=0o700)
    prefs = QSettings(str(state / "micro-pandora-view.ini"), QSettings.IniFormat)
    for name, value in {"themeMode":"winamp", "winampEnabled":True, "winampSkin":73,
                        "lyricsOn":False, "autoHideStations":False}.items():
        prefs.setValue("Player/" + name, value)
    prefs.sync()
    if prefs.status() != QSettings.NoError:
        raise RuntimeError("Cannot initialize the temporary Winamp profile.")
    engine, host = create(app, False, profile)
    window, = [w for w in app.allWindows() if w.objectName() == "fullWindow"]
    return engine, host, window


def main():
    app = QApplication([sys.argv[0]])
    app.setApplicationDisplayName("Winamp Session")
    with TemporaryDirectory(prefix="winamp-session-") as folder:
        profile = Path(folder).resolve()
        engine, host, window = open_session(app, profile)
        if "--smoke-test" in sys.argv:
            context = ssl.create_default_context()
            if not context.check_hostname or not context.get_ca_certs():
                raise RuntimeError("Missing TLS trust store")
            def verify():
                email = window.findChild(QQuickItem, "nativeEmailField")
                save = window.findChild(QQuickItem, "nativeKeepSignedIn")
                ok = (window.isVisible() and host.worker.is_alive() and host.client.session_store is None
                      and host.client.session is None and host.directory == profile / "state"
                      and email is not None and email.isVisible() and email.isEnabled()
                      and save is not None and not save.isVisible() and not save.property("checked"))
                print("Isolated Winamp sign-in", "ready" if ok else "unavailable", flush=True)
                app.exit(0 if ok else 1)
            QTimer.singleShot(2400, verify)
        result = app.exec()
        engine.deleteLater()
        app.sendPostedEvents(None, QEvent.DeferredDelete)
    return result


if __name__ == "__main__":
    sys.exit(main())
