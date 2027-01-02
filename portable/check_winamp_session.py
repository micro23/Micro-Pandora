"""Offline smoke and station lifecycle checks for the optional desktop session."""
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import sys
import wave

from PySide6.QtCore import QEvent, QPointF, Qt
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtQuick import QQuickItem
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

BUILD = Path(__file__).resolve().parent.parent / "build"
sys.path.insert(0, str(BUILD / "winamp-session"))
from session_player import open_session
from native_pandora import Item
from native_pandora_rest import DirectPandora


def silence():
    buffer = BytesIO()
    with wave.open(buffer, "wb") as audio:
        audio.setparams((2, 2, 32000, 0, "NONE", ""))
        audio.writeframes(bytes(32000 * 4 * 30))
    return buffer.getvalue()


def verify():
    app = QApplication([sys.argv[0]])
    with TemporaryDirectory(prefix="winamp-check-") as folder, \
            patch("socket.socket.connect", side_effect=OSError("Offline")) as network, \
            patch("audio.download", return_value=silence()), patch("lyrics.lookup", return_value=None), \
            patch.object(DirectPandora, "_authenticate", return_value="test-session") as login, \
            patch.object(DirectPandora, "_post", return_value={}), \
            patch.object(DirectPandora, "stations", return_value=[
                ("ST:1", "Glasshouse Radio"), ("ST:2", "Blue Hour Radio")]), \
            patch.object(DirectPandora, "select", return_value=Item(
                "ST:1", 0, "fixture", "After the Rain", "Track", "fixture",
                "Violet Skies", 30000, True, album="Nightfall")) as select:
        profile = Path(folder).resolve()
        engine, host, window = open_session(app, profile)
        host.audio.output.setMuted(True)
        root = engine.rootObjects()[0]
        context = QQmlEngine.contextForObject(root)

        def js(code):
            expr = QQmlExpression(context, root, code)
            result = expr.evaluate()[0]
            assert not expr.hasError(), expr.error().toString()
            return result

        def wait(code):
            for _ in range(120):
                if js(code):
                    return
                QTest.qWait(80)
            raise AssertionError(code)

        def control(name):
            item = window.findChild(QQuickItem, name)
            assert item is not None, name
            return item

        try:
            wait('panel.winamp && panel.currentTab==="setup" && service.nativeBackend.canSignIn')
            assert js('!panel.updater && !service.updater.automaticEnabled')
            assert host.directory == profile / 'state' and host.client.session_store is None
            assert not control("nativeKeepSignedIn").isVisible()
            assert not control("nativeKeepSignedIn").property("checked")
            assert not host.client.session and not host.client.saved_session
            QTest.qWait(400)
            assert window.grabWindow().save(str(BUILD / "session-account.png"))
            control("nativeEmailField").setProperty("text", "player@example.invalid")
            password = control("nativePasswordField")
            password.setProperty("text", "fixture")
            control("nativeSignInButton").clicked.emit()
            assert not password.property("text")
            wait("service.connected && service.stations.length === 2")
            assert login.call_count == 1 and select.call_count == 0
            assert not host.client.saved_session and not host.client.keep_signed_in
            assert "Winamp Session" in host.client.session_notice
            QTest.qWait(500)
            assert window.grabWindow().save(str(BUILD / "session-library.png"))
            def visible(item, name):
                if item.isVisible() and item.objectName() == name:
                    return item
                for child in item.childItems():
                    match = visible(child, name)
                    if match is not None:
                        return match
            play = visible(window.contentItem(), "stationPlay_0")
            assert play is not None
            point = play.mapToScene(QPointF(play.width()/2, play.height()/2))
            QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, point.toPoint())
            wait('service.playing && service.positionSeconds>0 && panel.winamp && panel.currentTab==="nowplaying"')
            assert select.call_count == 1
            assert js("!panel.sidebarCollapsed")
            QTest.qWait(400)
            assert window.grabWindow().save(str(BUILD / "session-player.png"))
            js('panel.chooseTab("setup")')
            QTest.qWait(450)
            control("nativeSignOutButton").clicked.emit()
            wait("!service.connected && service.stations.length === 0 && !service.title")
            assert host.client.session is None
            assert network.call_count == 0
            assert all(b"player@example.invalid" not in f.read_bytes() and b"test-session" not in f.read_bytes()
                       for f in profile.rglob("*") if f.is_file())
            print("Passed temporary profile, offline sign-in, library, station, playback and sign-out")
        finally:
            host.shutdown()
            engine.deleteLater()
            app.sendPostedEvents(None, QEvent.DeferredDelete)
    assert not profile.exists()


if __name__ == "__main__":
    verify()
