"""Offline standalone regression check, run once per layout after stage.py."""
from dataclasses import replace
import io
import json
import math
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
import wave

from PySide6.QtCore import QCoreApplication, QEvent, QEventLoop, QPoint, QTimer, Qt
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtQuick import QQuickItem
from PySide6.QtTest import QTest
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
        self.station_images = {"ST:2": "fixture://art/2"}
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
        file.writeframes(second * (60 if "--rotation-test" in sys.argv else 30))
    return raw.getvalue()


def wait(milliseconds=240):
    loop = QEventLoop()
    timer = QTimer(loop)
    timer.setTimerType(Qt.PreciseTimer)
    timer.setSingleShot(True)
    timer.timeout.connect(loop.quit)
    timer.start(milliseconds)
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
        js('openPage("stations")' if phone else 'panel.chooseTab("stations")')
        wait()
        window, = [w for w in app.allWindows() if w.objectName() == ("phoneWindow" if phone else "fullWindow")]
        stations = window.findChild(QQuickItem, "stationList")
        assert stations and stations.property("count") == 2 and stations.isVisible()
        start = stations.mapToScene(QPoint(16, 23)).toPoint()
        QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
        for y in (9, 20, 33, 43, 52):
            QTest.mouseMove(window, start + QPoint(0, y), 30)
        QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, start + QPoint(0, 52))
        expect('service.orderedStations[0].path === "ST:2"')
        if phone:
            js('query.text = "gláss radio"')
            expect('stationList.count === 1 && stationList.rows[0].path === "ST:1" && !stationList.reorderable')
            js('query.text = ""')
        else:
            js('panel.stationFilter = "gláss radio"')
            expect('panel.filteredStations.length === 1 && panel.filteredStations[0].path === "ST:1"')
            js('panel.stationFilter = ""')
        js("service.togglePin(service.stations[1])")
        expect("service.pinnedStations.length === 1")
        expect('service.pinnedStations[0].thumbnail === "fixture://art/2"')
        wait()
        assert host.pins.exists()
        js('service.activateStation("ST:1")')
        js('page = "player"' if phone else 'panel.chooseTab("nowplaying")')
        expect("service.playing && service.positionSeconds > 0 && service.volumeSupported")
        expect("service.artUrl && service.backdropUrl && service.artPalette.swatches.length > 0")
        expect("service.lyricsPanelVisible")
        expect('service.lyricState === "ready"')
        if phone:
            states, collections = [], []
            host.carPlayStateChanged.connect(lambda data: states.append(json.loads(data)))
            host.carPlayStationsChanged.connect(lambda data: collections.append(json.loads(data)))
            host.carplay_action("connected")
            js('openPage("stations")')
            expect('!showingPlayer && service.lyricsPanelVisible && carPlayLyrics.length > 0')
            wait()
            assert states[-1]["lines"] and collections[-1][0]["path"] == "ST:2"
            assert collections[-1][0]["thumbnail"] == "fixture://art/2"
            host.carplay_action("visualizer", "Random")
            expect('service.visualizerMode === 8 && mode.currentLabel === "Random"')
            wait()
            assert states[-1]["mode"] == "Random" and states[-1]["effect"] not in ("Random", "Off")
            track = states[-1]["track"]
            decoder = host.audio.player
            host.media("network-lost")
            expect("service.reconnecting && !service.playing && !service.canGoNext")
            wait()
            assert states[-1]["reconnecting"] and not states[-1]["playing"]
            held = decoder.position()
            wait(350)
            assert decoder.position() == held and held > 0
            host.media("network-ready")
            expect("service.playing && !service.reconnecting")
            wait()
            assert host.audio.player is decoder and decoder.position() > held
            assert states[-1]["track"] == track
            host.media("network-lost")
            expect("service.reconnecting")
            js("service.togglePlayback()")
            expect("!service.reconnecting && !service.playing")
            host.media("network-ready")
            wait()
            assert js("!service.playing")
            host.media("resume")
            expect("service.playing")
            host.carplay_action("disconnected")
            js('openPage("player")')
        view = window.findChild(QQuickItem, "playerVisualizer")
        js("service.visualizerMode = 3")
        js("service.visualizerMode = 8")
        assert view.property("modeName") == "Random"
        previous = None
        for _ in range(3):
            cycle = set()
            for _ in range(7):
                if previous is not None:
                    view.advanceRandom()
                current = view.property("displayMode")
                assert current != previous and js("service.visualizerMode === 8")
                cycle.add(current)
                previous = current
            assert cycle == {0, 1, 2, 4, 5, 6, 7}
        if "--rotation-test" in sys.argv:
            wait(26000)
            js("service.togglePlayback()")
            expect("!service.playing")
            wait(5000)
            assert view.property("displayMode") == previous
            js("service.togglePlayback()")
            expect("service.playing")
            wait(5500)
            assert view.property("displayMode") != previous and js("service.visualizerMode === 8")
            print("Random preserved the remaining interval through pause and switched after 30 seconds of playback")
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
