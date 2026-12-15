"""Offline standalone regression check, run once per layout after stage.py."""
from dataclasses import replace
import io
import math
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
import wave

from PySide6.QtCore import QCoreApplication, QEvent, QEventLoop, QTimer, Qt
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtWidgets import QApplication

from stage import STAGE

sys.path.insert(0, str(STAGE))
from main import create
from native_pandora import Item
from native_pandora_rest import DirectPandora


class Fixture(DirectPandora):
    def restore(self):
        return False

    def login(self, email, password, keep_signed_in=False):
        assert email == "player@example.invalid" and password == "fixture"
        self.session = "fixture"

    def sign_out(self):
        self.session = None

    def stations(self):
        return [("ST:1", "Glasshouse Radio"), ("ST:2", "Blue Hour Radio")]

    def search_factories(self, query):
        return [("fixture", "Twilight Radio")]

    def select(self, station, create=False):
        return Item("ST:3" if create else station, 0, "fixture", "After the Rain", "Track",
                    "fixture", "Violet Skies", 30000, True, True, "", "Nightfall",
                    "https://fixture.p-cdn.com/cover.png", 128, True)

    def rate(self, item, rating, position):
        return replace(item, rating=rating)

    def snooze(self, item, position):
        return True

    def after_snooze(self, item, position, result):
        return replace(item, index=item.index + 1, name="Third song")

    def event(self, action, item, position):
        if action == "skip":
            return replace(item, index=item.index + 1, name="Second song")


def tone():
    raw = io.BytesIO()
    with wave.open(raw, "wb") as file:
        file.setparams((2, 2, 32000, 0, "NONE", ""))
        second = b"".join(struct.pack("<hh", *([int(8000 * math.sin(math.tau * 440 * i / 32000))] * 2))
                          for i in range(32000))
        file.writeframes(second * 30)
    return raw.getvalue()


def wait(milliseconds=240):
    loop = QEventLoop()
    QTimer.singleShot(milliseconds, loop.quit)
    loop.exec()


def verify(app, phone):
    engine, host = create(app, phone, Fixture(session_store=None))
    host.audio.output.setMuted(True)
    frames = []
    host.audio.spectrum.connect(frames.append)
    root = engine.rootObjects()[0]
    context = QQmlEngine.contextForObject(root)

    def js(code):
        expr = QQmlExpression(context, root, code)
        result = expr.evaluate()[0]
        if expr.hasError():
            raise AssertionError(expr.error().toString())
        return result

    def expect(code):
        for _ in range(40):
            if js(code):
                return
            wait(60)
        raise AssertionError(code)

    try:
        expect("service.nativeBackend.canSignIn")
        js("service.updater.automaticChecks = false")
        js('service.nativeBackend.login("player@example.invalid", "fixture", false)')
        expect("service.connected && service.stations.length === 2")
        js("service.togglePin(service.stations[1])")
        expect("service.pinnedStations.length === 1")
        wait()
        assert host.pins.exists()
        js('service.activateStation("ST:1")')
        js('page = "player"' if phone else 'panel.chooseTab("nowplaying")')
        expect("service.playing && service.positionSeconds > 0 && service.volumeSupported")
        expect("service.artUrl && service.backdropUrl && service.artPalette.swatches.length > 0")
        expect("service.lyricsPanelVisible")
        expect('service.lyricState === "ready"')
        for index in [0, 1, 2, 4, 5, 6, 7, 3]:
            js(f"service.visualizerMode = {index}")
            wait(120)
        assert frames and max(map(int, frames[0].split(";"))) > 0
        assert not host.audio.capture
        js("service.setVolume(0.4)")
        expect("Math.abs(service.volume - 0.4) < 0.01")
        js("service.togglePlayback()")
        expect("!service.playing")
        js("service.togglePlayback()")
        expect("service.playing")
        js("service.toggleLove()")
        expect("service.loved")
        js("service.next()")
        expect('service.title === "Second song" && service.playing && service.canSnooze')
        js("service.snooze()")
        expect('service.title === "Third song" && service.playing')
        host.media("pause")
        expect("!service.playing")
        host.media("resume")
        expect("service.playing")
        js('service.searchPandoraMusic("Twilight")')
        expect("service.musicSearchResults.length === 1")
        js('service.createPandoraStation("fixture", true)')
        expect('service.stationPath === "ST:3"')
        if not phone:
            js('service.enterMini("")')
            wait()
            mini, = [w for w in app.allWindows() if w.objectName() == "miniWindow"]
            assert mini.isVisible() and mini.height() > 250
            js('service.openFullPlayer("", "setup")')
            expect('panel.opened && !mini.opened')
            full, = [w for w in app.allWindows() if w.objectName() == "fullWindow"]
            full.close()
            expect("!panel.opened")
            host.trayAction.emit("full")
            expect("panel.opened")
            assert full.isVisible()
            full.showMinimized()
            wait()
            host.trayAction.emit("full")
            wait()
            assert full.windowState() != Qt.WindowMinimized
        js("service.nativeBackend.signOut()")
        expect("!service.connected && !service.stations.length")
        print("Passed", "phone" if phone else "desktop", "with", len(frames), "spectrum frames")
    finally:
        host.shutdown()
        engine.deleteLater()
        QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)


if __name__ == "__main__":
    app = QApplication(sys.argv)
    with TemporaryDirectory() as directory, patch("main.QStandardPaths.writableLocation", return_value=directory), \
            patch("tasks.build_opener") as opener, \
            patch("audio.download", return_value=tone()), \
            patch("lyrics.lookup", return_value={"syncedLyrics": "[00:00.01]A test line\n[00:02.00]Next line"}):
        opener.return_value.open.side_effect = lambda *args, **kwargs: io.BytesIO(
            (STAGE / "assets" / "micro-pandora.png").read_bytes())
        verify(app, "--phone" in sys.argv)
