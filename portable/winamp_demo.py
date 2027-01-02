"""Interactive Winamp preview. Run after portable/stage.py, outside release packaging."""
import argparse
import io
import math
import struct
import sys
import wave
from dataclasses import replace
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from PySide6.QtCore import QEvent, QSettings, Qt, QPoint, QTimer
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

from stage import STAGE

if not (STAGE / "assets/player/WinampFace.qml").is_file():
    raise SystemExit("Run python portable/stage.py before starting this preview.")

from check import Fixture, create, wait


NAMES = ("Glasshouse Radio", "Blue Hour Radio", "Night Drive", "Acoustic Sessions",
         "Studio Jazz", "Morning Coffee", "Instrumental Soul", "Synthwave",
         "Deep House", "Electric Piano", "Ambient Radio", "Indie Essentials",
         "The Vinyl Room", "Road Trip", "Chamber Music", "Live Sessions")
TITLES = ("After the Rain", "Above the City", "The Long Way Home", "Sea Glass")


class Samples(Fixture):
    def restore(self):
        self.session = "fixture"
        self._device = "offline-fixture"
        self.library = {f"ST:{i}": name for i, name in enumerate(NAMES, 1)}
        return True

    def stations(self):
        self.station_images = {}
        self.station_ids = {key: key[3:] for key in self.library}
        return list(self.library.items())

    def select(self, station, create=False):
        base = super().select(station)
        return replace(base, name=TITLES[(int(station[3:])-1) % len(TITLES)],
                       cover_url="", length_ms=60_000, can_snooze=True)

    def event(self, action, item, position):
        if action in ("skip", "ended"):
            n = item.index + 1
            return replace(item, index=n, name=TITLES[(int(item.source[3:])-1+n) % len(TITLES)],
                           rating="", track_token=f"sample-{n}")
        return super().event(action, item, position)


def meter_input():
    """Muted calibration sweep for the real player spectrum analyzer."""
    raw = io.BytesIO()
    with wave.open(raw, "wb") as output:
        output.setparams((2, 2, 32000, 0, "NONE", ""))
        sweep = bytearray()
        for i in range(64000):
            t = i / 32000
            v = int(11000 * math.sin(math.pi*t/2)**2 * math.sin(math.tau*(45*t + 1450*t*t)))
            sweep.extend(struct.pack("<hh", v, v))
        output.writeframes(sweep*30)
    return raw.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phone", action="store_true")
    parser.add_argument("--wide", action="store_true", help="Start in landscape")
    parser.add_argument("--skin", type=int, choices=range(74), metavar="0..73")
    parser.add_argument("--verify", action="store_true", help="Exercise the actual windows then exit")
    args = parser.parse_args()
    skin = args.skin if args.skin is not None else (26 if args.phone else 73)
    app = QApplication([sys.argv[0]])
    app.setApplicationDisplayName("Winamp Preview · Sample stations")
    offline = OSError("Only sample stations are available in this preview.")
    with TemporaryDirectory(prefix="winamp-demo-") as temp, \
            patch("main.QStandardPaths.writableLocation", return_value=temp), \
            patch("audio.download", return_value=meter_input()), \
            patch("lyrics.lookup", return_value=None), \
            patch("tasks.PortableTask.update", side_effect=offline), \
            patch("socket.socket.connect", side_effect=offline):
        prefs = QSettings(str(Path(temp)/"micro-pandora-view.ini"), QSettings.IniFormat)
        for key, value in {"winampSkin":skin, "themeMode":"winamp", "winampEnabled":True,
                           "lyricsOn":False, "autoHideStations":False, "sidebarCollapsed":False}.items():
            prefs.setValue("Player/"+key, value)
        prefs.sync()
        engine, host = create(app, args.phone, Samples(session_store=None))
        host.audio.output.setMuted(True)
        root = engine.rootObjects()[0]
        context = QQmlEngine.contextForObject(root)

        def js(code):
            expression = QQmlExpression(context, root, code)
            result = expression.evaluate()[0]
            if expression.hasError():
                raise RuntimeError(expression.error().toString())
            return result

        def ready(condition):
            for _ in range(150):
                if js(condition):
                    return
                wait(100)
            raise RuntimeError(condition)

        def locate(name, item):
            if item.objectName() == name and item.isVisible():
                return item
            for child in item.childItems():
                result = locate(name, child)
                if result is not None:
                    return result

        def click(name, button=Qt.LeftButton):
            control = locate(name, window.contentItem())
            assert control and control.isEnabled(), name
            point = control.mapToScene(QPoint(round(control.width()/2),round(control.height()/2)))
            QTest.mouseClick(window, button, Qt.NoModifier, point.toPoint())
            wait(260)

        try:
            name = "phoneWindow" if args.phone else "fullWindow"
            window = next(w for w in app.allWindows() if w.objectName() == name)
            if args.phone:
                window.resize(*((852,393) if args.wide else (393,852)))
            else:
                screen = window.screen().availableGeometry()
                h = min(920,screen.height()-70)
                window.resize(1360 if args.wide else max(820,round(h*1.05)),h)
                window.setPosition(screen.center()-QPoint(window.width()//2,window.height()//2))
            window.setTitle("Winamp Preview · Sample stations")
            ready("service.connected && service.stations.length > 0")
            js('service.activateStation("ST:1")')
            ready("service.playing && service.positionSeconds > 0")
            if args.phone:
                js('openPage("player")')
                ready("winamp")
            else:
                js('panel.chooseTab("nowplaying"); if (panel.sidebarCollapsed) panel.toggleSidebar()')
                ready("panel.winamp && !panel.sidebarCollapsed")
            wait(600)
            assert host.audio.output.isMuted()
            if args.verify:
                assert js("service.winampSkin") == skin
                assert locate("skinCanvas", window.contentItem())
                tag = ("phone" if args.phone else "desktop") + ("-wide" if args.wide else "")
                assert window.grabWindow().save(str(STAGE.parent/f"demo-{tag}.png"))
                if not args.phone:
                    bar = locate("winampBar", window.contentItem())
                    for previous in (1.25, 0):
                        bar.setProperty("zoom", previous)
                        for expected in (2, previous):
                            QTest.keyClick(window, Qt.Key_D, Qt.ControlModifier)
                            assert bar.property("zoom") == expected
                    for expected in (True, False):
                        QTest.keyClick(window, Qt.Key_T, Qt.ControlModifier)
                        assert bar.property("remaining") == expected
                    for key, entry in ((Qt.Key_F, "playerSkins"), (Qt.Key_O, "optionTime"),
                                       (Qt.Key_3, "winampTrackInfo")):
                        QTest.keyClick(window, key, Qt.AltModifier)
                        wait(250)
                        assert bar.property("menuActive"), entry
                        if key != Qt.Key_3:
                            assert locate(entry, window.contentItem()), entry
                        QTest.keyClick(window, Qt.Key_D, Qt.ControlModifier)
                        assert bar.property("zoom") == 0
                        QTest.keyClick(window, Qt.Key_Escape)
                        wait(250)
                        assert not bar.property("menuActive"), entry
                    print("Verified player sizing, time, main menu, options and track information keys")
                if not args.phone and skin == 73:
                    bar = locate("winampBar", window.contentItem())
                    # Modern has two targets, one display and a separate VIS button.
                    def meters(item):
                        return int(item.objectName()=="liveSkinMeter" and item.isVisible()) + sum(
                            meters(child) for child in item.childItems())
                    assert meters(window.contentItem()) == 1
                    click("skinMeterControl")
                    assert bar.property("meterMode") == 1 and not js("panel.winampEffect")
                    display = locate("liveSkinMeter",window.contentItem())
                    # The calibration sweep fades to zero at each two-second seam.
                    # Require a real, non-flat frame within one complete sweep.
                    for _ in range(21):
                        heights = [child.property("levelY") for child in display.childItems()
                                   if child.property("levelY") is not None]
                        if heights and max(heights)-min(heights) > 1:
                            break
                        wait(100)
                    assert heights and max(heights)-min(heights) > 1, heights
                    assert window.grabWindow().save(str(STAGE.parent/"demo-trace.png"))
                    click("skinMeterControl")
                    for option, prop, expected in [(4,"meterColor",1),(6,"thinBands",True),(7,"showPeaks",True)]:
                        click("skinMeterControl",Qt.RightButton)
                        click(f"meterChoice-{option}")
                        assert bar.property(prop) == expected
                    assert window.grabWindow().save(str(STAGE.parent/"demo-fire.png"))
                    click("skinMeterControl",Qt.RightButton)
                    click("meterChoice-2")
                    assert meters(window.contentItem()) == 0
                    click("skinAction-spectrum")
                    click("winampEffect-0")
                    ready("panel.winampEffect")
                    click("playerVisualizer")
                    ready("!panel.winampEffect")
                    assert meters(window.contentItem()) == 0
                    click("skinMeterControl")
                    assert meters(window.contentItem()) == 1
                    print("Verified single meter, trace, fire, thin bands, peaks, off and independent VIS")
                    click("playlistPin")
                    ready("service.isPinned(service.stationPath)")
                    click("playlistPin")
                    ready("!service.isPinned(service.stationPath)")
                    for entry, child in [("menuFile","fileFind"), ("menuView","viewPlaylist"),
                                         ("menuOptions","optionTime"), ("playMenu","winampPlayToggle")]:
                        click("skinAction-"+entry)
                        assert locate(child,window.contentItem()), child
                        assert window.grabWindow().save(str(STAGE.parent/f"demo-{entry}.png"))
                        if entry == "menuOptions":
                            click(child)
                            assert bar.property("remaining")
                            assert locate("skinField-{elapsed}",window.contentItem()).property("text").startswith("−")
                            click("skinAction-menuOptions")
                            click(child)
                            assert not bar.property("remaining")
                        elif entry == "menuView":
                            click(child)
                            ready("panel.sidebarCollapsed")
                            click("skinAction-playlist")
                            ready("!panel.sidebarCollapsed")
                        elif entry == "menuFile":
                            click(child)
                            ready('panel.currentTab === "stations"')
                            QTest.keyClick(window, Qt.Key_D, Qt.ControlModifier)
                            assert bar.property("zoom") == 0
                            QTest.keyClick(window,Qt.Key_C)
                            ready('panel.stationFilter.toLowerCase() === "c" && service.playing')
                            js('panel.stationFilter=""; panel.closeSearch()')
                            wait(450)
                        else:
                            QTest.keyClick(window,Qt.Key_Escape)
                            wait(250)
                    QTest.keyClick(window,Qt.Key_C)
                    ready("!service.playing")
                    QTest.keyClick(window,Qt.Key_X)
                    ready("service.playing")
                    print("Verified File, Play, Options, View, remaining time and scoped transport keys")
                    eq = host.audio.equalizer
                    original = host.audio.player
                    click("skinAction-eq")
                    click("eqPower")
                    wait(550)
                    assert eq.engaged and eq.frames > 0, (eq.message,eq.frames)
                    assert eq.sink.volume() == 0 and original.audioOutput() is None
                    click("eqPresets")
                    click("eqPreset1")
                    assert eq.levels == [-3,5,3,-3,-5,-2,3,6,7,7,7], eq.levels
                    assert window.grabWindow().save(str(STAGE.parent/"demo-eq.png"))
                    click("eqFader10")
                    assert eq.levels[10] == 0, eq.levels
                    before = window.size()
                    window.resize(560,400)
                    wait(450)
                    assert window.grabWindow().save(str(STAGE.parent/"demo-eq-small.png"))
                    window.resize(before)
                    wait(450)
                click("skinAction-pause")
                ready("!service.playing")
                click("skinAction-play")
                ready("service.playing")
                previous = locate("skinAction-previous", window.contentItem())
                # MouseArea.enabled controls input separately from QQuickItem.isEnabled().
                assert previous and not previous.property("enabled")
                click("playlistNumber_2")
                if not args.phone:
                    ready('service.stationPath === "ST:1" && panel.cursorPath() === "ST:2"')
                    QTest.keyClick(window, Qt.Key_Return)
                ready('service.stationPath === "ST:2" && service.playing')
                history = "recentPaths" if args.phone else "service.recentPaths"
                ready(f'!service.pendingStationPick && {history}[0] === "ST:2" && {history}[1] === "ST:1"')
                if not args.phone:
                    js('service.recentPaths = ["ST:2","ST:missing","ST:1"]')
                assert previous.property("enabled")
                click("skinAction-previous")
                ready('service.stationPath === "ST:1" && service.playing && !service.pendingStationPick')
                if args.phone:
                    click("skinAction-previous")
                else:
                    QTest.keyClick(window, Qt.Key_Z)
                ready('service.stationPath === "ST:2" && service.playing && !service.pendingStationPick')
                if not args.phone and skin == 73:
                    click("skinAction-playMenu")
                    click("winampPreviousStation")
                    ready('service.stationPath === "ST:1" && service.playing && !service.pendingStationPick')
                    click("playlistNumber_2")
                    QTest.keyClick(window, Qt.Key_Return)
                    ready('service.stationPath === "ST:2" && service.playing && !service.pendingStationPick')
                print("Verified Previous station and stale station filtering")
                if not args.phone and skin == 73:
                    wait(500)
                    assert eq.engaged and eq.frames > 0 and not eq.paused, (eq.message,eq.frames)
                    active = host.audio.player
                    click("eqPower")
                    assert not eq.engaged and active == host.audio.player
                    assert active.audioOutput() == host.audio.output and eq.sink is None
                    click("eqPower")
                    wait(350)
                    assert eq.engaged and eq.frames > 0
                    eq.device_changed()
                    wait(200)
                    assert eq.message and not eq.engaged and active.audioOutput() == host.audio.output
                    click("eqPower")
                    assert eq.engaged and not eq.message
                    click("eqClose")
                    assert eq.engaged
                    host.setThemeMode("album")
                    assert not eq.engaged and active.audioOutput() == host.audio.output
                    host.setThemeMode("winamp")
                click("skinAction-next")
                ready('service.title === "The Long Way Home"')
                assert host.audio.output.isMuted()
                if not args.phone and skin > 40:
                    playlist_open = not js("panel.sidebarCollapsed")
                    cocoa = app.platformName() == "cocoa"
                    if cocoa:
                        normal = window.geometry()
                        QTest.keyClick(window, Qt.Key_A, Qt.ControlModifier)
                        assert window.flags() & Qt.WindowStaysOnTopHint
                        js("panel.toggleFullscreen()")
                        wait(200)
                        js("panel.toggleFullscreen()")
                        wait(1650)
                        assert window.geometry() == normal and not js("panel.fullscreen")
                    click("skinAction-menu")
                    click("winampFullscreen")
                    ready("panel.fullscreen")
                    assert playlist_open == (not js("panel.sidebarCollapsed"))
                    if playlist_open:
                        assert locate("playlistNumber_2",window.contentItem())
                    wait(650)
                    if cocoa:
                        wait(1250)
                        screen = window.screen()
                        target = screen.availableGeometry() if window.property("displayFullscreen") else screen.geometry()
                        # On a MacBook the native fullscreen Space can exclude
                        # the camera strip, while still covering the Dock.
                        if window.geometry() != target and not window.property("displayFullscreen"):
                            target.setTop(screen.availableGeometry().top())
                        assert window.geometry() == target
                        assert window.grabWindow().size()/window.devicePixelRatio() == target.size()
                    assert window.grabWindow().save(str(STAGE.parent/"demo-fullscreen.png"))
                    click("skinAction-menu")
                    click("winampFullscreen")
                    ready("!panel.fullscreen && service.playing")
                    wait(500)
                    if cocoa:
                        wait(900)
                        assert window.geometry() == normal and window.flags() & Qt.WindowStaysOnTopHint
                        QTest.keyClick(window, Qt.Key_A, Qt.ControlModifier)
                        assert not window.flags() & Qt.WindowStaysOnTopHint
                        print("Verified Cocoa fullscreen dimensions, quick exit and pinned window restoration")
                    QTest.keyClick(window,Qt.Key_V)
                    ready("!service.playing && !panel.winampEffect")
                print("Verified silent demo", tag)
                # Closing a Linux window without a tray deliberately minimizes it.
                QTimer.singleShot(300, host.requestQuit)
                QTimer.singleShot(3000, lambda: app.exit(1))
            app.setQuitOnLastWindowClosed(True)
            window.visibleChanged.connect(lambda visible: None if visible else app.quit())
            return app.exec()
        finally:
            host.shutdown()
            engine.deleteLater()
            app.sendPostedEvents(None, QEvent.DeferredDelete)


if __name__ == "__main__":
    sys.exit(main())
