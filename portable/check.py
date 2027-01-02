"""Offline standalone regression check, run once per layout after stage.py."""
from dataclasses import replace
import io
import json
import math
import os
from pathlib import Path
import subprocess
import struct
import sys
from tempfile import TemporaryDirectory
from threading import Event
from types import SimpleNamespace
import time
from unittest.mock import patch
import wave

from PySide6.QtCore import QCoreApplication, QEvent, QEventLoop, QPoint, QSettings, QTimer, Qt, QUrl, QObject, Slot
from PySide6.QtGui import QColor, QDesktopServices, QImage, QKeyEvent
from PySide6.QtQml import QQmlAbstractUrlInterceptor, QQmlComponent, QQmlEngine, QQmlExpression
from PySide6.QtQuick import QQuickItem, QSGRendererInterface
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

from stage import STAGE

sys.path.insert(0, str(STAGE))
from main import create
from media import AppleMedia, now_playing_fields
from native_pandora import Item, PandoraError
from native_pandora_rest import DirectPandora
from native_pandora_session import KeyringAccessDenied
from tasks import watch_player_preference
from vault import AppleStore, MacStore


class StationImages(QQmlAbstractUrlInterceptor):
    def intercept(self, url, kind):
        if url.toString() == "https://fixture.p-cdn.com/station.png":
            return QUrl.fromLocalFile(str(STAGE / "assets/micro-pandora.png"))
        return url


class BrowserProbe(QObject):
    def __init__(self):
        super().__init__()
        self.urls = []

    @Slot(QUrl)
    def open(self, url):
        self.urls.append(url.toString())


class Fixture(DirectPandora):
    def restore(self):
        if "--keychain" in sys.argv or "--retry-saved-sign-in" in sys.argv:
            return super().restore()
        if "--restore" in sys.argv:
            time.sleep(0.8)
        if {"--winamp", "--restore", "--cards", "--live-radio", "--transport-controls", "--visualizers", "--orbit-surface"}.intersection(sys.argv):
            self.session = "fixture"
            self._device = "offline-fixture"
            return True
        return False

    def login(self, email, password, keep_signed_in=False):
        assert email == "player@example.invalid" and password == "fixture"
        self.session = "fixture"
        # A real login assigns a device identity. Without it the player
        # correctly refuses to persist this listener's station order.
        self._device = "offline-fixture"

    def sign_out(self):
        self.session = None
        self._device = None

    def stations(self):
        if "--cards" in sys.argv:
            if not hasattr(self, "library"):
                self.library = {f"ST:{i}": f"Library {i} Radio" for i in range(1, 22)}
            self.station_ids = {key: key[3:] for key in self.library}
            if "--phone" in sys.argv or "--compact-mac" in sys.argv:
                self.station_images = {"ST:1": "https://fixture.p-cdn.com/station.png"}
            return list(self.library.items())
        self.station_images = {"ST:2": "fixture://art/2"}
        return [("ST:1", "Glasshouse Radio"), ("ST:2", "Blue Hour Radio")]

    def request(self, endpoint, payload):
        key = "ST:" + payload["stationId"]
        if endpoint == "/v1/station/updateStation":
            self.library[key] = payload["name"]
        elif endpoint == "/v1/station/removeStation":
            del self.library[key]
        else:
            raise AssertionError(endpoint)
        return {}

    def search_factories(self, query):
        return [("fixture", "Twilight Radio")]

    def create_station(self, factory):
        assert factory == "fixture"
        return "ST:3", "Twilight Radio"

    def select(self, station, create=False):
        duration = 120_000 if "--cards" in sys.argv and "--phone" not in sys.argv else 30_000
        return Item("ST:3" if create else station, 0, "fixture", "After the Rain", "Track",
                    "fixture", "Violet Skies", duration, True, True, "", "Nightfall",
                    "https://fixture.p-cdn.com/cover.png", 128, True)

    def remember_transport_action(self, action, value=None):
        if not hasattr(self, "transport_actions"):
            self.transport_actions = []
        self.transport_actions.append((action, value))

    def rate(self, item, rating, position):
        self.remember_transport_action("rate", rating)
        return replace(item, rating=rating)

    def snooze(self, item, position):
        self.remember_transport_action("snooze")
        return True

    def after_snooze(self, item, position, result):
        return replace(item, index=item.index + 1, name="Third song")

    def event(self, action, item, position):
        assert item.kind != "live", "Live playback must stay local"
        if action == "skip":
            self.remember_transport_action("skip")
            return replace(item, index=item.index + 1, name="Second song")


class StationFixture(DirectPandora):
    """Exercise real search, creation and playback code against a local Pandora catalog."""

    def restore(self):
        self.session = "fixture"
        self.library = {"1": "Glasshouse Radio", "2": "Blue Hour Radio"}
        self.creations = []
        return True

    def request(self, endpoint, payload):
        if endpoint == "/v1/station/getStations":
            return {"stations": [{"stationId": key, "name": name} for key, name in self.library.items()]}
        if endpoint == "/v1/search/fullSearch":
            if payload["query"] == "Offline":
                raise PandoraError("Catalog unavailable.")
            if payload["query"] == "Sunrise":
                return {"items": [{"type": "artist", "name": "Sunrise", "musicId": "R321"}]}
            if payload["query"] == "Twilight":
                return {"items": [{"type": "artist", "name": "Twilight", "musicId": "R123"},
                                  {"type": "track", "name": "Twilight", "artistName": "Nightfall", "musicId": "S456"}]}
            return {"items": []}
        if endpoint == "/v1/station/createStation":
            self.creations.append(payload["stationCode"])
            if payload["stationCode"] == "mcR321":
                assert payload["searchQuery"] == "Sunrise"
                self.library["4"] = "Sunrise Radio"
                return {"stationId": "4", "name": self.library["4"]}
            assert payload["searchQuery"] == "Twilight"
            if payload["stationCode"] == "mcR123":
                raise PandoraError("Station unavailable.")
            assert payload["stationCode"] == "mcS456"
            self.library["3"] = "Twilight Radio"
            return {"stationId": "3", "name": self.library["3"]}
        if endpoint == "/v1/playback/source":
            assert payload["sourceId"] in ("ST:0:2", "ST:0:3")
            return {"item": {"type": "Track", "songName": "After the Rain", "trackToken": "fixture",
                             "index": 0, "duration": 30, "audioUrl": "https://audio.pandora.com/fixture"}}
        if endpoint in ("/v1/event/started", "/v1/action/pause"):
            return {}
        raise AssertionError(endpoint)


def tone():
    raw = io.BytesIO()
    with wave.open(raw, "wb") as file:
        file.setparams((2, 2, 32000, 0, "NONE", ""))
        def tone_sample(i):
            t = i / 32000
            if "--visualizers" in sys.argv:
                frequency = 125 if t < 0.5 else 6100
                return int(16000 * math.sin(math.tau * frequency * t) * math.sin(math.tau * t) ** 2)
            return int(8000 * math.sin(math.tau * 440 * t))
        second = b"".join(struct.pack("<hh", v, v) for v in map(tone_sample, range(32000)))
        # Fullscreen, edits, shortcut help and Back all use the same song.
        # A slow renderer must not run out of fixture audio midway through.
        duration = (120 if "--cards" in sys.argv and "--phone" not in sys.argv else
                    240 if "--visualizers" in sys.argv else 60 if {"--rotation-test","--winamp"}.intersection(sys.argv) else 30)
        file.writeframes(second * duration)
    return raw.getvalue()


def press_hide(window):
    if QApplication.platformName() != "cocoa":
        QTest.keyClick(window, Qt.Key_H, Qt.ControlModifier if window.property("cocoa") else Qt.MetaModifier)
        return
    # QTest alone bypasses the native menu that can swallow Command-H.
    import ctypes
    source = Path(__file__).resolve().parents[1] / "tests/mac_fullscreen_key.m"
    with TemporaryDirectory() as directory:
        library = Path(directory) / "hide.dylib"
        subprocess.run(["clang", "-dynamiclib", "-fobjc-arc", "-framework", "AppKit",
                        str(source), "-o", str(library)], check=True)
        send = ctypes.CDLL(str(library)).sendFullscreenHide
        send.argtypes = [ctypes.c_void_p]
        send.restype = ctypes.c_bool
        assert send(int(window.winId())), "Expected a focused native fullscreen player"


def wait(milliseconds=240):
    loop = QEventLoop()
    timer = QTimer(loop)
    timer.setTimerType(Qt.PreciseTimer)
    timer.setSingleShot(True)
    timer.timeout.connect(loop.quit)
    timer.start(milliseconds)
    loop.exec()


def check_keychain(app, directory):
    # Exercise the real store and session code, with no access to a user's Keychain.
    calls = []
    saved = None
    locked = False

    def run(command, *, capture_output, timeout, input=None):
        nonlocal saved, locked
        if command[0] == "/usr/bin/codesign":
            assert command[-1] == MacStore.helper and "-R=" + MacStore.requirement in command
            return subprocess.CompletedProcess(command, 0)
        helper, action = command
        assert helper == MacStore.helper
        calls.append(action)
        if action == "authorize":
            assert timeout == 90
            if "--deny" not in sys.argv or calls.count("authorize") > 1:
                locked = False
        if locked:
            return subprocess.CompletedProcess(command, 2)
        if action == "store":
            saved = input
        elif action == "clear":
            saved = None
        return subprocess.CompletedProcess(command, int(action == "lookup" and not saved), saved)

    with patch("vault.subprocess", SimpleNamespace(run=run, TimeoutExpired=subprocess.TimeoutExpired)):
        client = DirectPandora(session_store=MacStore(directory))
        assert not client.restore() and calls == ["lookup"]
        with patch.object(client, "_authenticate", return_value="first"):
            client.login("player@example.invalid", "fixture", True)
        client = DirectPandora(session_store=MacStore(directory))
        assert client.restore() and client.keep_signed_in and "authorize" not in calls
        with patch.object(client, "_authenticate", return_value="renewed") as authenticate:
            assert client._renew() and client.session == "renewed"
            assert authenticate.call_args.args[0].password == "fixture"
        locked = True
        try:
            client.session_store.load()
        except KeyringAccessDenied:
            assert "authorize" not in calls
        else:
            raise AssertionError("A background lookup requested access")
        calls.clear()
        verify(app, False, MacStore(directory))
        assert calls == ["lookup", "authorize"] + (["authorize"] if "--deny" in sys.argv else [])


def check_phone_sign_in(app, directory):
    # Use the production session serialization, but never access the real Keychain.
    item = b""
    locked = False
    calls = []

    def record(self, action, data):
        nonlocal item
        calls.append(action)
        if locked:
            raise OSError("fixture: Keychain temporarily locked")
        if action == "lookup":
            return item or None
        if action == "store":
            item = data
        elif action == "clear":
            item = b""
        return b""

    def unlock():
        nonlocal locked
        locked = False

    with patch.object(AppleStore, "record", record), patch("native_pandora_rest_session.sleep"):
        before_restart = DirectPandora(session_store=AppleStore(directory))
        with patch.object(before_restart, "_authenticate", return_value="fixture-token"):
            before_restart.login("player@example.invalid", "fixture", True)
        calls.clear()
        locked = True
        verify(app, True, AppleStore(directory), unlock=unlock)
        assert calls == ["lookup"] * 4 and item

def check_view_defaults(app, directory, saved):
    """Load the staged desktop entry point against an isolated Settings file."""
    file = Path(directory) / "micro-pandora-view.ini"
    assert not file.exists()
    if saved:
        prefs = QSettings(str(file), QSettings.IniFormat)
        prefs.setValue("Player/visualizerMode", 0)  # Explicit Spectrum is a real mode.
        prefs.setValue("Player/lyricsOn", False)    # An opt-out is not a missing value.
        prefs.sync()

    engine, host = create(app, False, Fixture())
    try:
        root = engine.rootObjects()[0]
        mode = 0 if saved else 8
        lyrics = "false" if saved else "true"
        expression = QQmlExpression(
            QQmlEngine.contextForObject(root), root,
            f"service.visualizerMode === {mode} && service.lyricsOn === {lyrics} && panel.lyricsOn === {lyrics}")
        matches, _ = expression.evaluate()
        assert not expression.hasError(), expression.error().toString()
        assert matches, (mode, lyrics)
        window = next(window for window in app.allWindows() if window.objectName() == "fullWindow")
        view = window.findChild(QQuickItem, "playerVisualizer")
        assert view is not None
        assert view.property("modeName") == ("Spectrum" if saved else "Random")
        print("Passed desktop view preferences:",
              "saved Spectrum and Lyrics Off" if saved else "fresh Random and Lyrics On")
    finally:
        host.shutdown()
        engine.deleteLater()
        QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)


def verify(app, phone, store=None, unlock=None):
    fixture = StationFixture if "--add-station-help" in sys.argv else Fixture
    client = fixture(session_store=store)
    engine, host = create(app, phone, client)
    display_fullscreen = "--mac-shared-spaces" in sys.argv
    if display_fullscreen:
        assert sys.platform == "darwin" and not phone and app.platformName() == "offscreen"
        from window_placement import MacDisplayFullscreen
        full, = [win for win in app.allWindows() if win.objectName() == "fullWindow"]
        display = full.screen()
        # Supply only a second synthetic display identity to the policy. The
        # geometry and QML entry points still exercise the real Qt window.
        host.mac_fullscreen = MacDisplayFullscreen(full, lambda: False, screens=lambda: [display, object()])
    if (phone and "--cards" in sys.argv) or "--compact-mac" in sys.argv:
        images = StationImages()
        engine.addUrlInterceptor(images)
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

    def check_pending_sign_out():
        # Sign-out must hide the library and ignore already queued states
        # even while the secure store is still removing the session.
        finish_sign_out, removing = Event(), Event()
        def delayed_sign_out():
            removing.set()
            assert finish_sign_out.wait(8)
            client.session = None
        cleared = ("!service.connected && !service.stations.length && !panel.filteredStations.length "
                   "&& !service.artUrl && !service.title && !service.libraryScope "
                   "&& !service.recentPaths.length && !service.musicSearchResults.length")
        with patch.object(client, "sign_out", delayed_sign_out):
            try:
                assert js("service.nativeBackend.signOut()")
                assert js(cleared), "The previous account is visible while sign-out is blocked"
                assert removing.wait(4)
                host.backend.line.emit(json.dumps({
                    "type": "state", "connected": True, "title": "Old song", "libraryScope": "old",
                    "artwork": {"artUrl": "file:///old-account.png"},
                    "stations": [{"path": "ST:1", "name": "Old library"}],
                }))
                wait()
                assert js(cleared), "A delayed state restored the signed-out account"
                assert js("service.nativeBackend.signingOut && !service.nativeBackend.canSignIn")
            finally:
                finish_sign_out.set()
            expect("service.nativeBackend.canSignIn")
        assert js(cleared)

    def check_station_handoff(pick, target):
        # Hold the provider between the old stream going silent and the
        # replacement track arriving. Even one frame of the grid is a bug.
        resume = Event()
        select = client.select

        def delayed(station, **kwargs):
            assert resume.wait(8), "Timed out waiting to release station response"
            return select(station, **kwargs)

        player_visible = ('page === "player" && !showCards' if phone else
                          'panel.currentTab === "nowplaying" && !panel.launchStations')
        expect(player_visible + " && service.playing")
        with patch.object(client, "select", side_effect=delayed):
            try:
                pick()
                expect('service.status.switchingStation && !service.title && !service.hasMedia')
                wait(150)
                assert js(player_visible + " && service.playerAvailable")
                deck = window.findChild(QQuickItem, "launchDeck")
                assert not deck or not deck.isVisible()
            finally:
                resume.set()
            expect(f'service.stationPath === "{target}" && service.playing && !service.status.switchingStation')
        expect(player_visible)
        print("Station switch kept the player visible through the empty-title interval")

    def locate(name, item):
        if item.objectName() == name and item.isVisible():
            return item
        for child in item.childItems():
            found = locate(name, child)
            if found is not None:
                return found

    def click(name, surface=None):
        surface = surface or window
        item = locate(name, surface.contentItem())
        assert item is not None and item.isEnabled(), name
        point = item.mapToScene(QPoint(int(item.width()/2), int(item.height()/2)))
        QTest.mouseClick(surface, Qt.LeftButton, Qt.NoModifier, point.toPoint())
        wait()

    def check_desktop_transport(surface, prefix):
        # Find the actual interactive buttons, not only a logical list/array.
        row = locate(prefix + "TransportRow", surface.contentItem())
        assert row is not None and row.width() > 0, prefix
        names = ["ThumbDownButton", "SnoozeButton", "PlayButton", "NextButton", "ThumbUpButton"]
        buttons = [locate(prefix + name, row) for name in names]
        assert all(button is not None and button.width() > 0 for button in buttons), prefix
        assert not any("previous" in child.objectName().lower() or "prevbutton" in child.objectName().lower()
                       for child in row.findChildren(QQuickItem)), prefix
        bounds = [(b.mapToItem(row, QPoint(0, 0)).x(),
                   b.mapToItem(row, QPoint(round(b.width()), 0)).x()) for b in buttons]
        assert bounds[0][0] >= -1 and bounds[-1][1] <= row.width() + 1, bounds
        assert all(right <= left + 1 for (_, right), (left, _) in zip(bounds, bounds[1:])), bounds
        assert abs(sum(bounds[2]) / 2 - row.width() / 2) < 1, bounds
        assert buttons[0].property("tooltipText").lower().endswith("thumbs down")
        assert buttons[1].property("tooltipText") == "Snooze (Tired of this song)"
        assert buttons[3].property("tooltipText") == "Skip forward"
        assert buttons[4].property("tooltipText").lower().startswith("thumbs up")

    try:
        js("service.updater.automaticChecks = false")
        setup = 'page === "setup"' if phone else 'panel.currentTab === "setup"'
        window, = [w for w in app.allWindows() if w.objectName() == ("phoneWindow" if phone else "fullWindow")]
        if "--artwork-shutdown" in sys.argv:
            from concurrent.futures import ThreadPoolExecutor
            from tasks import save_image

            reading, writing, resume, written = Event(), Event(), Event(), Event()
            files = []
            def reply(url, **kwargs):
                if url.endswith("late.png"):
                    reading.set()
                    assert resume.wait(8)
                return io.BytesIO(cover_bytes)

            def write(image, target):
                writing.set()
                time.sleep(.12)
                save_image(image, target)
                files.append(target)
                written.set()

            with patch("tasks.build_opener") as loader, patch("tasks.save_image", side_effect=write):
                loader.return_value.open.side_effect = reply
                with ThreadPoolExecutor(max_workers=2) as pool:
                    try:
                        late = pool.submit(host.bridge.load_artwork, "https://fixture.p-cdn.com/late.png")
                        assert reading.wait(3)
                        active = pool.submit(host.bridge.load_artwork, "https://fixture.p-cdn.com/active.png")
                        assert writing.wait(3)
                        host.shutdown()
                        assert written.is_set() and not late.done()
                    finally:
                        resume.set()
                    active.result()
                    assert late.result() == {}
                    # Shutdown can cancel palette generation after the PNG
                    # commit. No second write may start for the late reply.
                    assert len(files) == 1 and not QImage(str(files[0])).isNull()
            print("Shutdown finished an active image write and discarded the blocked network response")
            return
        if "--live-radio" in sys.argv:
            assert not phone
            expect("service.connected && service.stations.length === 2")
            assert not js("service.playing")
            host.media("network-lost")
            wait()
            assert locate("offlineStations", window.contentItem()) and js("service.stations.length === 2")
            host.media("network-ready")
            wait()
            assert not locate("offlineStations", window.contentItem())
            js('panel.libraryFilter = "Pinned"; panel.stationFilter = "none"')
            wait()
            click("resetLibrary")
            expect("!panel.filteringLibrary")
            print("Offline browsing, reconnection and clearing search with filters passed")
            from PySide6.QtGui import QAccessible
            buttons = ("yourStationsTab", "phoneAddStationButton") if phone else ("resetLibrary", "addStationTabButton")
            for key, title in zip((*buttons, "manageStations"), ("All stations", "Add station", "Manage stations")):
                button = locate(key, window.contentItem())
                accessible = QAccessible.queryAccessibleInterface(button)
                assert accessible and accessible.text(QAccessible.Text.Name) == title, key
                assert accessible.state().checkable == (key == buttons[0]), key
                if key in buttons and button.property("iconText"):
                    glyph = locate("secondaryGlyph", button)
                    assert glyph and glyph.width() >= 14
                    for axis, extent in [("X", glyph.width()), ("Y", glyph.height())]:
                        assert abs(glyph.property("paintedCenter" + axis) - extent / 2) < .5, key
                    assert max(glyph.property("paintedWidth"), glyph.property("paintedHeight")) <= glyph.width()
            print("Station action names, selection roles and glyph alignment passed")
            streams = []
            # No audio or images leave the fixture. A saved logo exercises
            # the same image path as the bounded broadcaster cache.
            logo = host.directory / "station-art" / ("a" * 64 + ".station-image")
            logo.parent.mkdir(exist_ok=True)
            logo.write_bytes(Path(os.environ.get("MICRO_PANDORA_TEST_LOGO",
                                                 STAGE / "assets/micro-pandora.png")).read_bytes())
            logo_url = host.bridge.radio.logo("FM:wpdh")
            assert logo_url and host.bridge.radio.logo("FM:wrrv") != logo_url

            # Validate first-launch resources from the actual staged app,
            # before simulating a cache hit (WPDH) and missing art (WRRV).
            from radio_logos import RadioLogos
            bundled = RadioLogos(host.directory / "empty-radio-cache", bundled=True)
            with patch("radio_logos._download", side_effect=AssertionError("Unexpected network request")):
                for key in ("wpdh", "wrrv"):
                    row = host.bridge.radio.search_tiles(key + " radio", bundled)[0]
                    mark = STAGE / "assets/radio_marks" / (key + ".jpg")
                    assert row["cachedThumbnail"] == mark.as_uri() and QImage(str(mark)).width() == 512

            missing = host.bridge.radio.logo("FM:wrrv")

            def cached(url):
                if url == logo_url:
                    return logo
                if url == missing:
                    return None
                return bundled.local(url)

            def live_fixture(url, progress, *, control):
                streams.append(url)
                # Each live resume is confirmed by fresh decoded audio.
                elapsed = 0
                while not control.done.wait(.05):
                    if not control.paused:
                        elapsed += 50
                        progress(elapsed)

            def radio_buttons(surface, prefix):
                row = locate(prefix + "TransportRow", surface.contentItem())
                assert row and locate(prefix + "PlayButton", row)
                for name in ("ThumbDown", "Snooze", "Next", "ThumbUp"):
                    assert not locate(prefix + name + "Button", row), name

            host.bridge.logos = bundled
            host.bridge.render_live = live_fixture
            js('panel.focusSearch()')
            wait()
            click("stationFilterLocal")
            assert js("panel.radioDelayMs === 0")
            expect('!panel.waitingForRadio && panel.filteredStations.some(s => s.path === "FM:wrrv")')
            assert js('panel.filteredStations.every(s => s.live && s.scope === "local")')
            # Assert the async decoder actually painted both images. A local
            # path alone can still leave a tower on a cold launch.
            def painted(key):
                index = js('panel.filteredStations.findIndex(s => s.path === "FM:' + key + '")')
                tile = locate(f"launchArt_{int(index)}", window.contentItem())
                return tile and any(isinstance(source := child.property("source"), QUrl)
                                    and source.toLocalFile().endswith("/radio_marks/" + key + ".jpg")
                                    and child.isVisible() and child.property("paintedWidth") > 0
                                    for child in tile.childItems())

            for _ in range(160):
                if painted("wpdh") and painted("wrrv"):
                    break
                wait(100)
            else:
                raise AssertionError("Cold Local grid did not render both WPDH and WRRV logos")
            host.bridge.logos = SimpleNamespace(local=cached, fetch=cached)
            js('panel.stationFilter = "wrnq"')
            assert js("panel.radioDelayMs === 120")
            expect('!panel.waitingForRadio && panel.filteredStations[0]?.path === "FM:wrnq"')
            wait()
            mark = locate("launchArt_0", window.contentItem())
            assert mark.property("local") and not mark.property("cachedFailed")
            js('panel.stationFilter = ""')
            click("stationFilterNationwide")
            expect('!panel.waitingForRadio && panel.filteredStations.some(s => s.path === "FM:npr")')
            click("stationFilterAll")
            js('panel.stationFilter = "rock"')
            expect('!panel.waitingForRadio && panel.filteredStations.length === 30')
            deck = locate("launchDeck", window.contentItem())
            wait()
            js("panel.selectResult(20)")
            selected = js("panel.filteredChoice")
            deck.setProperty("contentY", deck.property("originY") + deck.property("contentHeight") - deck.height())
            expect('!panel.waitingForRadio && panel.filteredStations.length === 60')
            assert js("panel.filteredStations[panel.stationCursor].path") == selected
            assert deck.property("contentY") > deck.property("originY")
            js('panel.selectResult(39); panel.chooseTab("setup"); panel.leavePreferences()')
            expect('panel.filteredStations.length === 60 && panel.stationCursor === 39')
            search_started = time.monotonic()
            js('panel.stationFilter = "KEXP"; panel.stationFilter = "wPdH"')
            expect('!panel.waitingForRadio && panel.filteredStations[0]?.path === "FM:wpdh"')
            expect('panel.filteredStations[0]?.scope === "local" && panel.filteredStations[0]?.callSign === "WPDH"')
            expect('panel.filteredStations[0]?.cachedThumbnail?.endsWith(".station-image")')
            expect('panel.filteredStations[panel.stationCursor]?.path === "FM:wpdh"')
            print(f"Radio input to first keyboard-selectable result: {(time.monotonic() - search_started) * 1000:.0f} ms")
            js("panel.pinCursorStation()")
            expect('service.isPinned("FM:wpdh") && service.stations.length === 3 && !service.playing')
            expect('service.savedStationCover("FM:wpdh").endsWith(".station-image")')
            js('panel.stationFilter = ""')
            click("stationFilterPinned")
            expect('panel.filteredStations.length === 1 && panel.filteredStations[0].path === "FM:wpdh"')
            assert not deck.property("reorderable")
            click("stationFilterRecent")
            assert js("panel.filteredStations.length === 0"), "Pinning should not count as playback"
            js('service.recentPaths = ["FM:wpdh", "ST:1", "ST:missing"]')
            expect('panel.filteredStations.length === 2')
            assert js("""(() => {
                const recent = panel.recentStations
                panel.stationFilter = "WPDH"
                return panel.recentStations === recent && panel.filteredStations.length === 1
                    && panel.filteredStations[0].path === "FM:wpdh"
            })()""")
            js('service.recentPaths = []; panel.stationFilter = ""')
            expect('!panel.recentStations.length && !panel.filteredStations.length')
            QTest.keyClick(window, Qt.Key_Escape)
            expect('panel.libraryFilter === "All" && panel.currentTab === "stations"')
            js('panel.stationFilter = "nationwide"')
            expect('!panel.waitingForRadio && panel.filteredStations.some(s => s.path === "FM:npr" && s.scope === "national")')
            js('panel.stationFilter = "local"')
            expect('!panel.waitingForRadio && panel.filteredStations.some(s => s.path === "FM:wrrv" && s.scope === "local")')
            js('panel.stationFilter = "Poughkeepsie"')
            expect('panel.filteredStations.some(s => s.path === "FM:wrrv")')
            assert js('panel.filteredStations.filter(s => s.path === "FM:wpdh").length === 1')
            js('panel.stationFilter = "wrrv"; panel.acceptStationSearch()')
            expect('service.liveRadio && service.playing && service.stationPath === "FM:wrrv"')
            assert js('!service.canRate && !service.canGoNext && !service.canSnooze && !service.lyricsKey')
            expect('panel.currentTab === "nowplaying" && panel.showEffects && service.radioCaption === "LIVE"')
            expect('service.recentPaths[0] === "FM:wrrv" && !!service.libraryScope')
            js("service.visualizerMode = 0")
            wait()
            view = locate("playerVisualizer", window.contentItem())
            assert view and view.property("shouldCapture")
            radio_buttons(window, "player")
            assert locate("heroArtRadioCover", window.contentItem())
            with patch("lyrics.radio_text", return_value="\n".join(f"Fixture line {i}" for i in range(40))) as lookup:
                host.bridge.dispatch("radio-metadata", host.bridge.generation, ("Fixture Title", "Fixture Artist"))
                expect('service.radioTitle === "Fixture Title" && service.radioArtist === "Fixture Artist"')
                expect('service.lyricState === "ready" && service.lyricLines.length === 40')
                lookup.assert_called_once()
                assert lookup.call_args.args == ("Fixture Artist", "Fixture Title")
                assert callable(lookup.call_args.kwargs["request"])
                assert js('service.lyricLines.every(line => line.time === undefined)')
                assert "Fixture Title" in locate("radioNowPlaying", window.contentItem()).property("text")
                lines = locate("radioLyricLines", window.contentItem())
                wait()
                QTest.keyClick(window, Qt.Key_PageDown)
                assert lines.property("contentY") > lines.property("originY")
                js("service.lyricsOn = false")
                expect("!service.shouldFetchLyrics")
                assert not locate("radioLyricLines", window.contentItem())
            click("playerPlayButton")
            expect('service.radioCaption === "Paused" && !service.radioSong && !service.lyricsKey')
            assert not view.property("shouldCapture")
            js("service.lyricsOn = true")
            click("playerPlayButton")
            expect("service.playing")
            js('service.searchPandoraMusic("wpdh")')
            expect('service.musicSearchResults[0]?.type === "live"')
            js('service.createPandoraStation("FM:wpdh", true)')
            expect('service.stationPath === "FM:wpdh" && service.playing')
            expect('service.artUrl && service.artUrl === service.savedStationCover("FM:wpdh")')
            for width, height in ((560, 420), (910, 660), (1440, 900)):
                window.resize(width, height)
                wait()
                radio_buttons(window, "player")
            js('service.enterMini("")')
            wait()
            mini, = [w for w in app.allWindows() if w.objectName() == "miniWindow"]
            radio_buttons(mini, "mini")
            click("miniPlayButton", mini)
            expect('!service.playing && service.liveRadio')
            click("miniPlayButton", mini)
            expect('service.playing')
            QTest.keyClick(mini, Qt.Key_Escape)
            expect("!mini.opened && service.playing")
            assert len(streams) == 2 and "wrrv" in streams[0] and "wpdh" in streams[1]
            js('service.refreshLibrary(); service.activateStation("ST:1")')
            expect('!service.liveRadio && service.stations.length === 4 && service.playing && service.canRate')
            check_desktop_transport(window, "player")
            js('service.editStation(service.pinnedStations[0], "rename", "Home radio")')
            expect('service.pinnedStations[0]?.name === "Home radio"')
            js('service.editStation(service.pinnedStations[0], "remove", "")')
            expect('!service.isPinned("FM:wpdh") && service.stations.length === 3 && !service.editBusy')
            js('service.createPandoraStation("FM:wpdh", false)')
            expect('service.stations.length === 4 && !service.creatingStation')
            assert js('!service.isPinned("FM:wpdh") && service.stationPath === "ST:1"')
            check_pending_sign_out()
            print("Radio search, pins, Add, full and mini, logo, fallback, Pandora handoff, edits and sign-out passed")
            return
        if "--mac-update-channel" in sys.argv:
            assert not phone and window.property("cocoa")
            js('panel.chooseTab("setup")')
            wait()
            # Maintenance lives below the account and listening controls.
            settings = locate("playerSettings", window.contentItem())
            def show_updates():
                # An available update expands the card with install actions.
                wait()
                settings.setProperty("contentY", max(0, settings.property("contentHeight") - settings.height()))
                wait()
            show_updates()
            from release_update import MAC_ZIP, MAC_SUMS
            tag = "v9999.0.0"
            def asset(name, size):
                return {"name": name, "size": size, "state": "uploaded",
                        "digest": "sha256:" + "a" * 64,
                        "browser_download_url": f"https://github.com/micro23/Micro-Pandora/releases/download/{tag}/{name}"}
            mac = {"tag_name": tag, "draft": False, "prerelease": True, "published_at": "2026-12-22T12:00:00Z",
                   "assets": [asset(MAC_ZIP, 51_000_000), asset(MAC_SUMS, 96)]}
            unrelated = {"tag_name": "v9999.0.1", "draft": False, "prerelease": True,
                         "published_at": "2026-12-22T12:00:00Z", "assets": [{"name": "windows.exe"}]}
            with patch("release_update.mirror_release", side_effect=OSError("Offline mirror")), \
                    patch("release_update.get_metadata", return_value=[unrelated, mac]) as metadata, \
                    patch("release_update.install_macos", side_effect=ValueError("Verified fixture; no install")) as install:
                click("automaticUpdatesButton")
                wait(5800)
                expect('service.updater.latestVersion === "9999.0.0" && service.updater.updateAvailable')
                metadata.assert_called_once_with("/releases?per_page=30&page=1", max_size=768 * 1024)
                install.assert_not_called()
                click("automaticUpdatesButton")
                wait(5600)
                metadata.assert_called_once()
                click("checkUpdatesButton")
                expect("!service.updater.busy")
                assert metadata.call_count == 2 and js("!service.updater.automaticChecks")
                assert js('service.updater.releaseUrl.endsWith("/releases/tag/v9999.0.0")')
                metadata.return_value = [unrelated]
                show_updates()
                click("installUpdateButton")
                expect("service.updater.failed && !service.updater.busy")
                install.assert_called_once_with(mac)
                assert metadata.call_count == 2
            print("Mac Settings: automatic discovery, unrelated platform exclusion, disable, manual check "
                  "and click-to-install with fixed original offer passed")
            return
        if "--orbit-surface" in sys.argv:
            from PIL import Image, ImageChops
            expect("service.connected && service.stations.length > 0")
            js('service.activateStation("ST:1")')
            expect("service.playing && service.positionSeconds > 0")
            js("service.visualizerMode = 2")
            view = window.findChild(QQuickItem, "playerVisualizer")
            # Isolate the ball's own texture rotation: no spectrum, beat, or title changes.
            view.setProperty("streamName", "")
            wait(600)
            orbit = view.findChild(QQuickItem, "orbitVisualizer")
            assert orbit and orbit.property("appleSurface") and orbit.property("globePeriod") == 72
            assert orbit.property("drawable") and not orbit.property("software"), "Metal shaders must draw"
            sphere = orbit.findChild(QQuickItem, "orbitSphereMesh")
            assert sphere is not None and sphere.isVisible(), "Use the rotating 3D sphere mesh"

            def ball():
                image = window.grabWindow().convertToFormat(QImage.Format_RGBA8888)
                origin = orbit.mapToScene(QPoint(0, 0))
                sx, sy = image.width() / window.width(), image.height() / window.height()
                x, y, r = (origin.x() + orbit.property("originX"),
                           origin.y() + orbit.property("centerY"), orbit.property("planetRadius"))
                # Only the top of the sphere, above the passing rings.
                crop = (int((x-r*.47)*sx), int((y-r*.83)*sy), int((x+r*.47)*sx), int((y-r*.5)*sy))
                shot = Image.frombytes("RGBA", image.size().toTuple(), bytes(image.constBits())).convert("RGB")
                return shot.crop(crop)
            original = ball()
            phase = orbit.property("globeTurns")
            wait(1050)
            shifted = ball()
            changed = sum(ImageChops.difference(original, shifted).convert("L").histogram()[14:])
            assert orbit.property("globeTurns") - phase > .009 and changed > 50, (changed, phase)
            js("service.togglePlayback()")
            expect("!service.playing")
            wait(160)
            stopped_phase, stopped_picture = orbit.property("globeTurns"), ball()
            wait(530)
            assert orbit.property("globeTurns") == stopped_phase
            assert not ImageChops.difference(stopped_picture, ball()).getbbox(), "pausing changed the planet"
            print(f"Orbit: {changed} independently moving sphere pixels; no motion after pause")
            return
        if "--winamp" in sys.argv:
            expect("service.connected && service.stations.length > 0")
            if phone:
                long_track = replace(client.select("ST:1"), name="After the Rain (Extended Studio Version)",
                                     artist="Violet Skies featuring the Sunset Orchestra",
                                     album="Nightfall and Other Recordings")
                with patch.object(client, "select", return_value=long_track):
                    js('service.activateStation("ST:1")')
                    expect("service.playing")
            else:
                js('service.activateStation("ST:1")')
            expect("service.playing && service.positionSeconds > 0")
            before = js("JSON.stringify(mediaTheme)") if phone else None
            js('openPage("setup")' if phone else 'panel.chooseTab("setup")')
            wait(500)
            option = locate("themeOptionwinamp", window.contentItem())
            assert option is not None and option.isVisible()
            option.clicked.emit()
            expect("winamp" if phone else "panel.winamp")
            wait(300)
            picker = locate("winampSkinPicker", window.contentItem())
            assert picker is not None and picker.isVisible() and picker.property("count") == 74
            saved_skin = js("service.winampSkin")
            if not phone:
                # Read the actual Panel bindings. No playback restarts or
                # saved account settings are needed to check every palette.
                menu_data = (STAGE/"assets/player/WinampMenus.js").read_text()
                colors_json, strips_json = menu_data.split(" = ",1)[1].split("\nvar shades = ")
                palettes, strips = json.loads(colors_json), json.loads(strips_json)
                assert len(strips) == 36 and strips.keys() <= palettes.keys()
                for strip in strips.values():
                    assert not QImage(str(STAGE/"assets/player/winamp"/strip)).isNull()
                def luminance(code):
                    channels = [x/255 for x in bytes.fromhex(code[1:])]
                    return sum(w*(x/12.92 if x <= .04045 else ((x+.055)/1.055)**2.4)
                               for w,x in zip((.2126,.7152,.0722),channels))
                seen = set()
                for slot in range(74):
                    js(f"service.winampSkin={slot}")
                    name, colors = json.loads(js("JSON.stringify([panel.skin[0],panel.skin.slice(9,15)])"))
                    seen.add(name)
                    if slot >= 41:
                        # Sample the song strip on the actual Modern case, below the clock.
                        case = QImage(str(STAGE / f"assets/player/winamp/modern-{slot}-mainleft.webp"))
                        assert not case.isNull()
                        bg = case.pixelColor(100*3,107*3).name()
                        text = js('panel.skin[5].find(field => field[0] === "{song}")[5]')
                        lo,hi = sorted((luminance(bg),luminance(text)))
                        assert (hi+.05)/(lo+.05) >= 3, (name,bg,text)
                    menu = palettes[name]
                    for bg,fg in [*zip(colors[::2],colors[1::2]), *((c,menu[3]) for c in menu[:3])]:
                        lo,hi = sorted((luminance(bg),luminance(fg)))
                        assert (hi+.05)/(lo+.05) >= 3, (name,bg,fg)
                assert seen == set(palettes) and len(seen)==74
                js(f"service.winampSkin={saved_skin}")
                print("Verified desktop menu and playlist contrast for 74 looks")
            for apply in [False, True]:
                picker.clicked.emit()
                wait(320)
                query = locate("winampFilter", window.contentItem())
                assert query is not None
                query.setProperty("text", "Grapefruit")
                wait(150)
                assert picker.property("candidate") == 41
                assert locate("winampCandidate", window.contentItem()).property("skinIndex") == 41
                assert js("service.winampSkin") == saved_skin
                query.setProperty("text", "no such look")
                wait(100)
                assert not locate("winampApply",window.contentItem()).isEnabled()
                query.setProperty("text", "miXtApe")
                wait(400)
                assert picker.property("candidate") == 26
                assert js("service.winampSkin") == saved_skin
                preview = locate("winampCandidate",window.contentItem())
                assert preview is not None and preview.property("preview")
                assert preview.property("skinIndex") == 26
                assert not locate("skinAction-pause",preview).isEnabled()
                assert window.grabWindow().save(str(STAGE.parent / f"picker-{window.objectName()}.png"))
                click("winampApply" if apply else "winampCancel")
                assert not picker.property("browsing")
                assert js("service.winampSkin") == (26 if apply else saved_skin)
                expect("service.playing")
            wait(200)
            picker.clicked.emit()
            wait(450)
            assert picker.property("candidate") == 26 and picker.property("count") == 74
            assert window.grabWindow().save(str(STAGE.parent / f"browse-{window.objectName()}.png"))
            click("winampCancel")
            wait(200)
            assert window.grabWindow().save(str(STAGE.parent / f"settings-{window.objectName()}.png"))
            if phone:
                assert js("JSON.stringify(mediaTheme)") == before
            js('openPage("player")' if phone else 'panel.chooseTab("nowplaying")')
            for index in [0, 5, 26, 40, 41, 72, 73]:
                js(f"service.winampSkin = {index}")
                wait(1400 if index in (0, 26) else 600)
                assert js(("phone" if phone else "panel") + ".skin[0].length > 0")
                bar = locate("winampBar",window.contentItem())
                footer = locate("phonePlayerFooter" if phone else "playerFooter",window.contentItem())
                assert bar is not None and footer is None
                assert locate("playerVisualizer",window.contentItem()) is None
                assert locate("playerPlayButton",window.contentItem()) is None
                shot = window.grabWindow()
                assert not shot.isNull()
                assert shot.save(str(STAGE.parent / f"winamp-{window.objectName()}-{index}.png"))
                if index == 73 and not phone:
                    canvas = locate("skinCanvas",window.contentItem())
                    click("skinAction-menuOptions")
                    if bar.property("canStayAbove"):
                        flags, rect = window.flags(), window.geometry()
                        assert not flags & Qt.WindowStaysOnTopHint
                        click("optionOnTop")
                        wait(180)
                        assert window.flags() == (flags | Qt.WindowStaysOnTopHint)
                        assert window.isVisible() and window.geometry() == rect
                        click("skinAction-menuOptions")
                        assert locate("optionOnTop",window.contentItem()).property("text").startswith("✓")
                        click("optionOnTop")
                        assert window.flags() == flags
                        QTest.keyClick(window,Qt.Key_A,Qt.ControlModifier)
                        assert window.flags() == (flags | Qt.WindowStaysOnTopHint)
                        QTest.keyClick(window,Qt.Key_A,Qt.ControlModifier | Qt.AltModifier)
                        assert window.flags() == flags and window.geometry() == rect
                        click("skinAction-menuOptions")
                    click("optionSkins")
                    wait(300)
                    query = locate("winampFilter",window.contentItem())
                    assert query and query.hasActiveFocus()
                    for key in (Qt.Key_C, Qt.Key_L, Qt.Key_A, Qt.Key_S, Qt.Key_S):
                        QTest.keyClick(window,key)
                    wait(400)
                    assert query.property("text").lower() == "class"
                    QTest.keyClick(window, Qt.Key_A, Qt.ControlModifier)
                    assert query.property("selectedText").lower() == "class"
                    assert not window.flags() & Qt.WindowStaysOnTopHint
                    expect("panel.displayedSkin===0 && service.winampSkin===73 && service.playing")
                    assert locate("winampCandidate",window.contentItem()) is None
                    assert locate("modernResize",window.contentItem()) is None
                    assert window.grabWindow().save(str(STAGE.parent / "quick-classic.png"))
                    QTest.keyClick(window,Qt.Key_Escape)
                    wait(300)
                    expect("panel.displayedSkin===73 && service.winampSkin===73")
                    assert locate("winampFilter",window.contentItem()) is None
                    QTest.keyClick(window,Qt.Key_K,Qt.ControlModifier)
                    wait(300)
                    query = locate("winampFilter",window.contentItem())
                    assert query and query.hasActiveFocus()
                    query.setProperty("text","not a matching skin")
                    QTest.keyClick(window,Qt.Key_Return)
                    wait(180)
                    assert not locate("winampApply",window.contentItem()).isEnabled()
                    query.setProperty("text","Mixtape")
                    wait(350)
                    assert window.grabWindow().save(str(STAGE.parent / "quick-mixtape.png"))
                    QTest.keyClick(window,Qt.Key_Return)
                    wait(300)
                    expect("panel.displayedSkin===26 && service.winampSkin===26 && service.playing")
                    click("winampMenuButton")
                    click("playerSkins")
                    wait(250)
                    click("winampCancel")
                    wait(250)
                    expect("service.winampSkin===26 && service.playing")
                    js("service.winampSkin=73")
                    wait(400)
                    was_closed = js("panel.sidebarCollapsed")
                    if was_closed:
                        js("panel.toggleSidebar()")
                    wait(280)
                    click("playlistSettings")
                    wait(350)
                    QTest.keyClick(window,Qt.Key_Down)
                    QTest.keyClick(window,Qt.Key_Up)
                    wait(350)
                    expect("panel.displayedSkin===72 && service.winampSkin===73")
                    assert window.grabWindow().save(str(STAGE.parent / "quick-list.png"))
                    before_quick = window.size()
                    window.resize(560,400)
                    wait(350)
                    assert window.grabWindow().save(str(STAGE.parent / "quick-small.png"))
                    QTest.keyClick(window,Qt.Key_Escape)
                    wait(300)
                    expect("panel.displayedSkin===73 && service.winampSkin===73")
                    window.resize(before_quick)
                    expect("!panel.singlePaneMac")
                    if was_closed:
                        js("panel.toggleSidebar()")
                    wait(350)
                    canvas = locate("skinCanvas",window.contentItem())
                    print("Verified live skin menu, search, Cancel, Escape, shortcut and Apply")
                    fitted = canvas.width()
                    bar.setProperty("zoom",1.0)
                    wait(150)
                    assert abs(canvas.property("base")-354)<1 and canvas.width()<=fitted+1
                    assert canvas.property("extra")>0
                    assert window.grabWindow().save(str(STAGE.parent / "wide-modern.png"))
                    bar.setProperty("zoom",0.0)
                    wait(150)
                    assert abs(canvas.width()-fitted)<1
                    assert locate("winampMenuButton",window.contentItem()) is None
                    assert locate("modernResize",window.contentItem())
                    click("skinAction-playMenu")
                    click("winampPlayToggle")
                    expect("!service.playing")
                    click("skinAction-play")
                    expect("service.playing")
                    click("skinAction-info")
                    click("closeTrackInfo")
                    title = locate("modernTitle",window.contentItem())
                    center = title.mapToScene(QPoint(round(title.width()/2),round(title.height()/2)))
                    QTest.mouseDClick(window, Qt.LeftButton, Qt.NoModifier, center.toPoint())
                    wait(340)
                    assert bar.property("shaded")
                    click("skinAction-shade")
                    wait(200)
                    assert not bar.property("shaded")
                    initial_size = window.size()
                    js("service.lyricsOn=false")
                    window.resize(900,990)
                    wait(320)
                    click("skinAction-playlist")
                    wait(350)
                    expect("!panel.sidebarCollapsed")
                    for width,height,stacked in ((900,990,True),(1440,720,False)):
                        window.resize(width,height)
                        wait(300)
                        sidebar = locate("stationSidebar",window.contentItem())
                        face = locate("skinCanvas",window.contentItem())
                        left = sidebar.mapToScene(QPoint(0,0))
                        top = face.mapToScene(QPoint(0,0))
                        assert sidebar.height()>240 and face.height()>100
                        if stacked:
                            assert left.y()>=top.y()+face.height()-1 and sidebar.width()>width*.9
                        else:
                            assert left.x()+sidebar.width()<=top.x()+1
                        assert locate("playlistNumber_1",window.contentItem())
                        assert window.grabWindow().save(str(STAGE.parent / f"dock-{width}.png"))
                        playing = js("service.stationPath")
                        assert locate("editorSort",window.contentItem()).height() < 40
                        click("drawerStation_1")
                        selected = js("panel.cursorPath()")
                        assert js("service.stationPath") == playing and selected
                        expect('panel.browseTarget === "stations"')
                        click("editorSort")
                        click("orderAZ")
                        expect("panel.playlistOrder === 1 && panel.unpinnedStations[0].name === 'Blue Hour Radio'")
                        assert js("panel.cursorPath()") == selected
                        click("editorSort")
                        click("orderDefault")
                        expect("panel.playlistOrder === 0")
                        click("editorPlaylist")
                        click("editorShade")
                        wait(250)
                        strip = locate("editorStrip",window.contentItem())
                        assert strip and strip.height()<50 and sidebar.width()==0
                        assert not bar.property("shaded") and js("service.stationPath") == playing
                        assert locate("stripStation",strip).property("text").endswith(js("service.stationName"))
                        assert window.grabWindow().save(str(STAGE.parent / f"strip-{width}.png"))
                        QTest.keyClick(window,Qt.Key_W,Qt.AltModifier)
                        wait(300)
                        assert not strip.isVisible() and sidebar.width()>0
                        title = locate("editorTitle",window.contentItem())
                        pos = title.mapToScene(QPoint(round(title.width()/2),round(title.height()/2)))
                        QTest.mouseDClick(window,Qt.LeftButton,Qt.NoModifier,pos.toPoint())
                        wait(200)
                        click("restoreEditor")
                        wait(250)
                        assert not strip.isVisible() and sidebar.width()>0
                    click("drawerStation_1")
                    expect('panel.cursorPath() === "ST:2" && service.stationPath === "ST:1"')
                    QTest.keyClick(window,Qt.Key_Return)
                    expect('service.stationPath === "ST:2" && service.playing')
                    expect("panel.sidebarCollapsed && !service.pendingStationPick")
                    js("service.autoHideStations=false")
                    click("skinAction-playlist")
                    wait(320)
                    first = js('panel.stationIndex(panel.unpinnedStations,"ST:1")')
                    row = locate(f"drawerStation_{first}",window.contentItem())
                    assert row and row.property("stationKey") == "ST:1"
                    pos = row.mapToScene(QPoint(round(row.width()/2),round(row.height()/2)))
                    QTest.mouseDClick(window,Qt.LeftButton,Qt.NoModifier,pos.toPoint())
                    expect('service.stationPath === "ST:1" && service.playing')
                    expect("!panel.sidebarCollapsed && !service.pendingStationPick")
                    js("service.autoHideStations=true")
                    click("skinAction-playlist")
                    window.resize(initial_size)
                    wait(200)
                    expect("panel.sidebarCollapsed && service.playing")
                    print("Verified desktop Modern menu, title, shade and docked playlist")
                if phone and index in (0, 26, 73):
                    js("service.lyricsOn = false")
                    size = window.size()
                    for width,height in ((320,568),(393,852),(852,393),(568,320)):
                        window.resize(width,height)
                        wait(220)
                        canvas = locate("skinCanvas",window.contentItem())
                        playlist = locate("stationsDeck",window.contentItem())
                        assert canvas and playlist, (index,width,height,js("JSON.stringify([workspace.width,workspace.height,workspace.playerHeight,workspace.aspect,workspace.docked,showingPlayer,expandedVisualizer,words.visible,winamp])"))
                        def rect(view):
                            top = view.mapToScene(QPoint(0,0))
                            return top.x(),top.y(),top.x()+view.width(),top.y()+view.height()
                        x,y,right,bottom = rect(canvas)
                        u,v,end,base = rect(playlist)
                        assert canvas.height() > 60 and canvas.width() > 100 and playlist.height() >= 140, (rect(canvas),rect(playlist))
                        assert min(x,y,u,v)>=-1 and max(right,end)<=width+1 and max(base,bottom)<=height+1
                        assert (right <= u+1 if width>height else bottom <= v+1), (index, rect(canvas),rect(playlist))
                        assert locate("playlistNumber_1",window.contentItem())
                        assert window.grabWindow().save(str(STAGE.parent / f"fit-{index}-{width}.png"))
                        if index == 73 and width == 852:
                            click("skinAction-pause")
                            expect("!service.playing")
                            click("skinAction-play")
                            expect("service.playing")
                            click("skinAction-spectrum")
                            wait(150)
                            click("winampEffect-0")
                            wait(350)
                            assert locate("playerVisualizer",window.contentItem())
                            assert not locate("stationsDeck",window.contentItem())
                            click("playerVisualizer")
                            wait(200)
                    window.resize(size)
                    wait(220)
                    print("Verified portrait and landscape",index)
                if index in (0, 5, 26) and js("service.volumeSupported"):
                    js("service.setVolume(.5)")
                    expect("Math.abs(service.volume-.5)<.02")
                    control = locate("skinAction-volume",window.contentItem())
                    assert control and control.isEnabled()
                    def at(x,y):
                        return control.mapToScene(QPoint(round(x*control.width()),round(y*control.height()))).toPoint()
                    start = at(.5,.15) if index == 26 else at(.5,.5)
                    end = at(.85,.5) if index == 26 else at(.5,.29) if index == 5 else at(.7,.5)
                    QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
                    QTest.mouseMove(window, end, 45)
                    QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, end)
                    expect("Math.abs(service.volume-" + (".833" if index == 26 else ".75") + ")<.07")
                    print("Verified skin volume gesture",index)
                    js("service.setVolume(.5)")
                if index == 26:
                    click("winampMenuButton")
                    wait(180)
                    click("windowshadeAction")
                    wait(360)
                    assert bar.property("shaded")
                    compact = window.grabWindow()
                    assert compact.save(str(STAGE.parent / f"shade-{window.objectName()}.png"))
                    click("skinAction-pause")
                    expect("!service.playing")
                    click("skinAction-play")
                    expect("service.playing")
                    click("skinAction-shade")
                    wait(300)
                    assert not bar.property("shaded")
                    click("winampMenuButton")
                    wait(200)
                    click("winampEffects")
                    wait(250)
                    click("winampEffect-0")
                    wait(500)
                    effect = locate("playerVisualizer",window.contentItem())
                    assert effect is not None and effect.property("sceneLoaded")
                    assert locate("skinAction-pause",window.contentItem()) is None
                    assert window.grabWindow().save(str(STAGE.parent / f"effect-{window.objectName()}.png"))
                    click("playerVisualizer")
                    wait(450)
                    assert not effect.isVisible() and not effect.property("sceneLoaded")
                    expect("service.playing")
                    click("skinAction-pause")
                    expect("!service.playing")
                    click("skinAction-play")
                    expect("service.playing")
            js("service.winampSkin = 26")
            js('openPage("stations")' if phone else 'panel.toggleSidebar()')
            wait(550)
            for number in (1, 2):
                row = locate(f"playlistNumber_{number}", window.contentItem())
                assert row is not None and row.property("text") == f"{number}."
            assert window.grabWindow().save(str(STAGE.parent / f"stations-{window.objectName()}.png"))
            js('openPage("player")' if phone else 'panel.toggleSidebar()')
            if phone:
                js("service.winampEnabled = false")
                expect("!winamp")
            else:
                if bar.property("canStayAbove"):
                    bar.toggleOnTop.emit()
                    assert window.flags() & Qt.WindowStaysOnTopHint
                js('service.themeMode = "album"')
                expect("!panel.winamp")
                assert not window.flags() & Qt.WindowStaysOnTopHint
            expect("service.playing")
            print("Winamp View switched skins and restored normal playback")
            return
        if "--visualizers" in sys.argv:
            from PIL import Image, ImageChops

            expect("service.connected && service.stations.length > 0")
            js('service.activateStation("ST:1")')
            expect("service.playing && service.positionSeconds > 0")
            view = window.findChild(QQuickItem, "playerVisualizer")
            assert view is not None and view.isVisible(), window.objectName()
            print("Visualizer renderer and surface:", window.rendererInterface().graphicsApi(), window.objectName())

            def snapshot():
                shot = window.grabWindow()
                assert not shot.isNull(), "Could not capture the active Qt renderer"
                q = shot.convertToFormat(QImage.Format_RGBA8888)
                im = Image.frombytes("RGBA", q.size().toTuple(), bytes(q.constBits())).convert("RGB")
                origin = view.mapToScene(QPoint(0, 0))
                sx, sy = q.width() / window.width(), q.height() / window.height()
                return im.crop((max(0, int(origin.x() * sx)), max(0, int(origin.y() * sy)),
                                min(q.width(), int((origin.x() + view.width()) * sx)),
                                min(q.height(), int((origin.y() + view.height()) * sy))))

            def difference(a, b):
                return sum(ImageChops.difference(a, b).convert("L").histogram()[16:])

            js("service.visualizerMode = 3")
            wait(300)
            assert not view.property("animateLevels"), "Off must leave spectrum capture idle"
            if not phone:
                expect("panel.artworkStage")
                # Contrast cannot depend on waiting for nested palette tweens.
                for mode, ink, surface in (("dark", "#c0caf5", "#1a1b26"), ("light", "#20212a", "#f4f5f8")):
                    js(f'service.themeMode = "{mode}"')
                    backdrop = locate("windowAlbumBackdrop", window.contentItem())
                    for _ in range(3):
                        wait(60)
                        assert js("panel.foreground.toString()") == ink
                        assert backdrop.property("baseColor").name() == surface
                js('service.themeMode = "album"')
                expect("panel.artworkStage")
                wallpaper = locate("fullWindowCoverArt", window.contentItem())
                assert wallpaper
                # The softened image arrives asynchronously. Wait for it and
                # the subsequent 250 ms transition, even on busy hosts.
                for _ in range(80):
                    if abs(wallpaper.property("artworkOpacity") - .93) < .001:
                        break
                    wait(50)
                assert abs(wallpaper.property("artworkOpacity") - .93) < .001
            off = snapshot()
            modes = {0: "Spectrum", 1: "Mirror", 2: "Orbit", 4: "Starling",
                     5: "Echo", 6: "Nebula", 7: "Prism"}
            for ident, name in modes.items():
                outgoing = {5: "flockLoader", 6: "echoLoader"}.get(ident)
                loader = locate(outgoing, view) if outgoing else None
                if outgoing:
                    assert loader and loader.property("active")
                js(f"service.visualizerMode = {ident}")
                if outgoing and loader.property("fadeMs") > 0:
                    assert loader.property("active"), "Outgoing scene dropped before fade"
                    assert not loader.property("selected")
                wait(700)
                # Slow first-time shader setup can postpone the first fade frame.
                # Bound the extra wait and preserve the final state assertions.
                for _ in range(16):
                    settled = phone or abs(wallpaper.property("artworkOpacity") - (.035 if ident == 2 else .34)) < .001
                    if settled and (not outgoing or not loader.property("active")):
                        break
                    wait(50)
                if outgoing:
                    assert not loader.property("active"), "Hidden scene still loaded"
                assert view.property("animateLevels"), (name, "playing", js("service.playing"),
                                                       "capture", view.property("shouldCapture"))
                if not phone:
                    assert not js("panel.artworkStage"), name
                    assert abs(wallpaper.property("artworkOpacity") - (.035 if ident == 2 else .34)) < .001, name
                if ident == 4:
                    flock = locate("starlingVisualizer", view)
                    assert flock and 400 <= flock.property("count") <= 760
                    software = window.rendererInterface().graphicsApi() == QSGRendererInterface.GraphicsApi.Software
                    assert flock.property("fallback") == software, "Unexpected flock rendering path"
                    assert locate("starlingCanvas" if software else "starlingMesh", flock)
                    before = flock.property("elapsed")
                peak = 0
                pictures = []
                for _ in range(6):
                    peak = max(peak, max(view.property("displayLevels").toVariant()))
                    pictures.append(snapshot())
                    wait(105)
                if ident == 4:
                    assert flock.property("elapsed") > before, "Flock clock did not advance"
                ink = max(difference(off, picture) for picture in pictures)
                motion = max(difference(pictures[0], picture) for picture in pictures[1:])
                if (ident in (1, 4) and motion <= 100 and
                        window.rendererInterface().graphicsApi() == QSGRendererInterface.GraphicsApi.Software):
                    # A busy threaded Canvas can present one texture for all
                    # six grabs. Require a fresh paint and the same pixel delta.
                    from PySide6.QtTest import QSignalSpy
                    if ident == 4:
                        canvas = locate("starlingCanvas", flock)
                    else:
                        ribbon = view.findChild(QQuickItem, "mirrorShader").parentItem()
                        canvas = next(item for item in ribbon.childItems() if hasattr(item, "painted"))
                    painted = QSignalSpy(canvas.painted)
                    for _ in range(60):
                        wait(60)
                        if painted.count():
                            motion = max(motion, difference(pictures[0], snapshot()))
                            if motion > 100:
                                break
                assert peak > 0.12 and ink > 100 and motion > 100, (name, peak, ink, motion)
                print(f"{name}: audio {peak:.2f}, drawn {ink} pixels, changing {motion} pixels", flush=True)
            js("service.visualizerMode = 8")
            seen = []
            for _ in modes:
                seen.append(view.property("displayMode"))
                view.advanceRandom()
            assert set(seen) == set(modes), seen
            js('service.listening.preferences.favoriteEffects = "1,7"')
            seen = []
            for _ in range(6):
                view.advanceRandom()
                seen.append(view.property("displayMode"))
            assert set(seen) == {1, 7} and all(a != b for a, b in zip(seen, seen[1:])), seen
            js('service.listening.preferences.favoriteEffects = "4"')
            view.advanceRandom()
            assert view.property("displayMode") == 4
            js('service.listening.preferences.favoriteEffects = ""')
            js("service.visualizerMode = 2")
            wait(100)
            assert view.property("motionAllowed")
            js("service.togglePlayback()")
            expect("!service.playing")
            assert not view.property("motionAllowed") and not view.property("animateLevels")
            assert view.property("canvasScale") == 1, "Keep the renderer at full logical size"
            # Hold the chooser open through a resize. Cached scene coordinates
            # used to leave Off below the window or shift the menu off-screen.
            js("service.visualizerMode = 8")
            click("visualizerMenuTrigger")
            picker = locate("phoneVisualizerPicker" if phone else "visualizerPicker", window.contentItem())
            assert picker.property("shuffling")
            assert picker.property("effectName") == modes[view.property("displayMode")]
            for width, height in ([(320, 568), (393, 852)] if phone else [(560, 400), (1120, 800)]):
                window.resize(width, height)
                wait(400)
                for name in ["visualizerMenu", "modeOption_Spectrum", "modeOption_Off"]:
                    item = locate(name, window.contentItem())
                    assert item and item.isEnabled(), name
                    origin = item.mapToScene(QPoint(0, 0))
                    assert min(origin.x(), origin.y()) >= 0, (name, origin)
                    assert origin.x() + item.width() <= window.width() + 1, (name, origin)
                    assert origin.y() + item.height() <= window.height() + 1, (name, origin)
                    if phone and name.startswith("modeOption_"):
                        assert item.height() >= 44
            if phone:
                click("modeOption_Off")
            else:
                QTest.keyClick(window, Qt.Key_Home)
                assert picker.property("highlighted") == 0
                QTest.keyClick(window, Qt.Key_End)
                QTest.keyClick(window, Qt.Key_Return)
            expect("service.visualizerMode === 3")
            assert not picker.property("popupOpen")
            print("All seven visualizers received audio and drew changing frames; Random, Pause and Off passed")
            return
        if phone and "--cold-first-track" in sys.argv:
            # Reproduce the visualizer's start→stop before Qt.callLater has
            # started the helper, then immediately request the replacement.
            component = QQmlComponent(engine)
            component.setData(b"""
                import QtQml
                import Quickshell.Io
                QtObject {
                  property var exits: []
                  property Process monitor: Process {
                    command: ["audio-monitor", "--stream-monitor", "fixture"]
                    onExited: (code) => exits = exits.concat([code])
                  }
                  function churn() {
                    monitor.running = true
                    monitor.running = false
                    monitor.running = true
                  }
                }
            """, QUrl())
            probe = component.create()
            assert probe is not None, component.errors()
            probe.churn()
            wait(120)
            assert list(probe.property("exits").toVariant()) == [1, 0]
            probe.deleteLater()

            expect("service.connected && service.stations.length > 0")
            missing = "https://fixture.p-cdn.com/missing-cover.png"
            fallback = "https://fixture.p-cdn.com/full-cover.png"
            image = QImage(1400, 1400, QImage.Format_RGB32)
            image.fill(QColor("#3d579b"))
            source = host.directory / "cover-fixture.png"
            assert image.save(str(source))
            attempted = []

            def fetch(url, **kwargs):
                attempted.append(url)
                if url == missing:
                    raise OSError("fixture preferred artwork unavailable")
                assert url == fallback
                return io.BytesIO(source.read_bytes())

            select = client.select

            def fixture(station, create=False):
                return replace(select(station, create=create), cover_url=missing, cover_fallbacks=(fallback,))

            with patch.object(client, "select", fixture), patch("tasks.build_opener") as opener:
                opener.return_value.open.side_effect = fetch
                js("service.visualizerMode = 0")
                js('service.activateStation("ST:1")')
                expect('page === "player" && service.playing && service.positionSeconds > 0')
                expect("visualizer.shouldCapture && visualizer.levels.some(level => level > 0.01)")
                expect('cover.hasArtwork && backdrop.silhouetteReady && service.artUrl !== "" && service.backdropUrl !== ""')
                assert len(frames) >= 1 and attempted == [missing, fallback], (len(frames), attempted)
                cover_image = QImage(QUrl(js("service.artUrl")).toLocalFile())
                backdrop_image = QImage(QUrl(js("service.backdropUrl")).toLocalFile())
                assert cover_image.size().toTuple() == (960, 960), cover_image.size()
                assert backdrop_image.size().toTuple() == (640, 640), backdrop_image.size()
                assert js("service.status.trackId")
                js("service.nativeBackend.stop()")
                expect('!service.status.trackId && !cover.hasArtwork && !backdrop.silhouetteReady')
            print("Passed fresh phone first-track spectrum, high-resolution cover fallback, background and stop")
            return
        if "--compact-mac" in sys.argv:
            assert not phone and window.property("cocoa")
            expect("service.connected && service.stations.length === 21")
            window.resize(560, 400)
            expect("panel.compactMac && panel.singlePaneMac && panel.stationGridLayout && !service.playing")
            deck = locate("launchDeck", window.contentItem())

            def check_cards(compact):
                wait()
                search = locate("stationSearchField", window.contentItem())
                assert search is not None and search.isVisible()
                assert abs(search.height() - (32 if compact else 36)) <= 1, search.height()
                assert 300 <= search.width() <= 521, search.width()
                assert search.width() < deck.width(), (search.width(), deck.width())
                assert abs(search.mapToScene(QPoint(round(search.width()/2), 0)).x()
                           - deck.mapToScene(QPoint(round(deck.width()/2), 0)).x()) <= 2
                assert deck.isVisible() and deck.property("compactCards") == compact
                assert locate("stationResult_0", window.contentItem()) is None
                assert deck.property("count") == len(js("panel.filteredStations").toVariant())
                assert deck.property("columns") >= 3 and deck.property("contentHeight") > deck.height()
                deck.setProperty("contentY", deck.property("originY"))
                wait()
                card = locate("launchCard_0", window.contentItem())
                art = locate("launchArt_0", window.contentItem())
                title = locate("launchTitle_0", window.contentItem())
                assert card and art and title, "Grid must retain the real cover and title delegates"
                assert card.width() >= 95 and art.height() >= 45 and art.width() >= 70
                if deck.height() >= 110:
                    assert card.mapToItem(deck, QPoint(0, round(card.height()))).y() <= deck.height() + 1
                art_bottom = art.mapToItem(card, QPoint(0, round(art.height()))).y()
                label_top = title.mapToItem(card, QPoint(0, 0)).y()
                assert label_top >= art_bottom and title.property("text").startswith("Library ")
                return card

            check_cards(True)
            QTest.keyClick(window, Qt.Key_Right)
            expect("panel.stationCursor === 1")
            columns = deck.property("columns")
            QTest.keyClick(window, Qt.Key_Down)
            expect(f"panel.stationCursor === {1 + columns}")
            for _ in range(3):
                QTest.keyClick(window, Qt.Key_Down)
            wait()
            assert deck.property("contentY") > deck.property("originY")
            saved_cursor = js("panel.stationCursor")
            saved_offset = deck.property("contentY") - deck.property("originY")
            click("stationSearchField")
            for char in "library 21":
                QTest.keyClick(window, Qt.Key(ord(char.upper())))
            expect('panel.stationFilter === "library 21" && panel.filteredStations.length === 1')
            wait()
            assert deck.property("count") == 1 and deck.property("columns") == 1
            assert deck.property("contentY") == deck.property("originY")
            assert locate("launchTitle_0", window.contentItem()).property("text") == "Library 21 Radio"
            assert locate("launchDetail_0", window.contentItem()).property("text") == "Saved · Pandora"
            click("clearStationSearchButton")
            expect('panel.stationFilter === "" && panel.filteredStations.length === 21')
            wait()
            assert js("panel.stationCursor") == saved_cursor
            assert abs(deck.property("contentY") - deck.property("originY") - saved_offset) < 2
            for char in "library 21":
                QTest.keyClick(window, Qt.Key(ord(char.upper())))
            expect('panel.stationFilter === "library 21" && panel.filteredStations.length === 1')
            QTest.keyClick(window, Qt.Key_Return)
            expect('service.stationPath === "ST:21" && service.playing && panel.currentTab === "nowplaying"')
            js('panel.focusSearch(); panel.stationFilter = ""')
            expect('panel.currentTab === "stations" && panel.stationGridLayout && service.playing')
            for width, height, compact in ((560, 400, True), (700, 690, True), (896, 646, True),
                                           (1120, 760, False), (560, 400, True)):
                window.resize(width, height)
                check_cards(compact)
            # A mouse pin must not intercept Enter after the keyboard cursor moves.
            click("launchPin_0")
            expect('service.isPinned("ST:1")')
            QTest.keyClick(window, Qt.Key_Right)
            expect("panel.stationCursor === 1")
            QTest.keyClick(window, Qt.Key_Return)
            expect('service.stationPath === "ST:2" && service.playing && panel.currentTab === "nowplaying"')
            assert js('service.isPinned("ST:1")')
            js('service.togglePin(service.stations[0]); panel.focusSearch()')
            expect('panel.currentTab === "stations" && !service.isPinned("ST:1")')
            wait()
            click("launchCardBody_0")
            expect('service.stationPath === "ST:1" && service.playing && panel.currentTab === "nowplaying"')
            # Even at minimum size, Media Stop must leave a way to resume
            # the current station without searching for it again.
            js("service.stopPlayback()")
            expect('panel.launchStations && !service.playing && service.stationPath === "ST:1"')
            click("playerPlayButton")
            expect('service.stationPath === "ST:1" && service.playing && panel.currentTab === "nowplaying"')
            js("service.stationSidebarCollapsed = false; panel.closedAfterStationPick = false")
            js("service.togglePin(service.stations[1]); service.togglePin(service.stations[2])")
            expect("panel.pinnedStations.length === 2 && panel.unpinnedStations.length === 19")
            for width, height, compact, single in (
                (560, 400, True, True), (700, 690, True, True),
                (896, 646, True, False), (1100, 440, True, False),
                (1120, 760, False, False),
            ):
                window.resize(width, height)
                expect(f"panel.compactMac === {str(compact).lower()} && "
                       f"panel.singlePaneMac === {str(single).lower()}")
                wait()
                check_desktop_transport(window, "player")
                assert locate("headerPreferencesButton", window.contentItem()) is not None
                assert js("!service.stationSidebarCollapsed"), "Resizing overwrote the saved drawer option"
                if single:
                    click("stationSidebarToggle")
                    expect('panel.currentTab === "stations" && service.playing')
                    search = locate("stationSearchField", window.contentItem())
                    card = locate("launchCard_0", window.contentItem())
                    assert search is not None and card is not None and card.height() >= 100
                    js('panel.closeSearch()')
                    expect('panel.currentTab === "nowplaying"')
                else:
                    row = locate("drawerStation_0", window.contentItem())
                    pin = locate("drawerPin_0", window.contentItem())
                    assert pin is not None and row is not None and row.height() >= 35
                    for item in (pin, row):
                        viewport = item.parentItem().parentItem()
                        top = item.mapToItem(viewport, QPoint(0, 0)).y()
                        assert 0 <= top <= viewport.height() - item.height() + 1
            print("Mac compact layout: cold/active station cards, artwork and captions, five sizes, "
                  "keyboard navigation, scroll, filter and selection, transport and drawer passed")
            return
        if "--transport-controls" in sys.argv:
            assert not phone
            expect("service.connected && service.stations.length === 2")
            js('service.activateStation("ST:1")')
            expect('service.stationPath === "ST:1" && service.playing && service.canSnooze && service.canRate')
            for width, height in ((560, 420), (910, 660), (1440, 900)):
                window.resize(width, height)
                wait()
                check_desktop_transport(window, "player")
                footer = locate("playerFooter", window.contentItem())
                plates = [locate(name, footer) for name in
                          ("playerTrackPlate", "playerTransportPlate", "playerVolumePlate")]
                bounds = [(plate.mapToItem(footer, QPoint(0, 0)).x(),
                           plate.mapToItem(footer, QPoint(round(plate.width()), 0)).x()) for plate in plates]
                assert bounds[0][0] >= 0 and bounds[-1][1] <= footer.width()+1, bounds
                assert bounds[0][1] < bounds[1][0] and bounds[1][1] < bounds[2][0], bounds
                assert plates[1].width() <= 330, plates[1].width()

            def press_key(key, modifiers=Qt.NoModifier, *, repeat=False):
                # QTest.keyClick drops some media keys and cannot send auto-repeats.
                for kind in (QEvent.KeyPress, QEvent.KeyRelease):
                    QCoreApplication.sendEvent(window, QKeyEvent(kind, key, modifiers, "", repeat))

            js("panel.closeDrawerTemporarily()")
            expect("service.volumeSupported && service.volume > 0")
            # Inspect commands before the backend can coalesce duplicate skips or pauses.
            with patch.object(host, "enqueue") as enqueue:
                for key, modifiers in ((Qt.Key_Space, Qt.NoModifier), (Qt.Key_Return, Qt.NoModifier),
                                       (Qt.Key_Enter, Qt.KeypadModifier), (Qt.Key_Right, Qt.ControlModifier)):
                    for repeat in (False, True, True):
                        press_key(key, modifiers, repeat=repeat)
                press_key(Qt.Key_Space, Qt.ControlModifier)
                assert [call.args[1]["action"] for call in enqueue.call_args_list] == ["pause"] * 3 + ["next"]

            # M records the previous volume synchronously. Volume keys must still repeat.
            js("panel.volumeBeforeMute = 0")
            press_key(Qt.Key_M, repeat=True)
            press_key(Qt.Key_M, Qt.ControlModifier)
            assert js("panel.volumeBeforeMute === 0")
            press_key(Qt.Key_M)
            expect("service.volume === 0")
            press_key(Qt.Key_M)
            expect("service.volume === panel.volumeBeforeMute && service.volume > 0")
            press_key(Qt.Key_Down, Qt.ControlModifier, repeat=True)
            expect("service.volume < panel.volumeBeforeMute")

            for key, playing in ((Qt.Key_MediaPause, False), (Qt.Key_MediaPlay, True),
                                 (Qt.Key_MediaTogglePlayPause, False), (Qt.Key_MediaTogglePlayPause, True)):
                press_key(key)
                expect("service.playing" if playing else "!service.playing")
            press_key(Qt.Key_MediaNext)
            expect('service.title === "Second song" && service.playing')
            assert client.transport_actions == [("skip", None)]
            print("Keyboard play, pause, toggle and single skip passed")

            def check_routing(surface, prefix):
                check_desktop_transport(surface, prefix)

                def enabled_controls():
                    row = locate(prefix + "TransportRow", surface.contentItem())
                    names = ("ThumbDownButton", "SnoozeButton", "PlayButton", "NextButton", "ThumbUpButton")
                    return [locate(prefix + name, row).isEnabled() for name in names]

                saved = js("JSON.stringify(service.status)")
                try:
                    js("service.status = Object.assign(" + saved
                       + ", {canRate: false, canGoNext: false, canSnooze: true})")
                    assert enabled_controls() == [False, True, True, False, False]
                    js("service.status = Object.assign(" + saved
                       + ", {canRate: true, canGoNext: true, canSnooze: false})")
                    assert enabled_controls() == [True, False, True, True, True]
                finally:
                    js("service.status = " + saved)
                start = len(getattr(client, "transport_actions", []))
                click(prefix + "PlayButton", surface)
                expect("!service.playing")
                click(prefix + "PlayButton", surface)
                expect("service.playing")
                click(prefix + "ThumbDownButton", surface)
                expect("service.thumbedDown && !service.loved")
                click(prefix + "ThumbUpButton", surface)
                expect("service.loved && !service.thumbedDown")
                click(prefix + "NextButton", surface)
                expect('service.title === "Second song" && service.playing && service.canSnooze')
                click(prefix + "SnoozeButton", surface)
                expect('service.title === "Third song" && service.playing')
                assert client.transport_actions[start:] == [
                    ("rate", "DOWN"), ("rate", "UP"), ("skip", None), ("snooze", None)
                ], client.transport_actions[start:]

            check_routing(window, "player")
            js('service.activateStation("ST:2")')
            expect('service.stationPath === "ST:2" && service.title === "After the Rain" && service.playing')
            expect("service.volumeSupported")
            js("panel.setVolumeValue(0.12)")
            expect("Math.abs(service.volume - 0.12) < 0.001")
            js("panel.toggleMute()")
            expect("service.volume === 0")
            js('service.enterMini("")')
            wait()
            mini, = [w for w in app.allWindows() if w.objectName() == "miniWindow"]
            assert mini.isVisible()
            js("mini.toggleMute()")
            expect("Math.abs(service.volume - 0.12) < 0.001")
            check_routing(mini, "mini")
            expect("service.volumeSupported")
            js("mini.setVolumeValue(0.23)")
            expect("Math.abs(service.volume - 0.23) < 0.001")
            js("mini.toggleMute()")
            expect("service.volume === 0")
            QTest.keyClick(mini, Qt.Key_Escape)
            expect("!mini.opened && service.playing")
            assert not host.quitInProgress
            js('service.openFullPlayer("", "nowplaying")')
            expect("panel.opened && !mini.opened")
            js("panel.toggleMute()")
            expect("Math.abs(service.volume - 0.23) < 0.001")
            js('service.enterMini("")')
            expect("mini.opened")
            assert mini.isVisible()
            click("miniQuitPlayer", mini)
            expect("!mini.opened")
            assert host.quitInProgress, "The mini X must request app shutdown"
            print("Desktop and mini transport passed; Escape kept playing and the mini X requested app quit")
            return
        if unlock is not None:
            expect(setup + " && service.nativeBackend.snapshot.restoreRetryable === true")
            button = window.findChild(QQuickItem, "retrySavedSignIn")
            assert button and button.isVisible() and button.isEnabled()
            unlock()
            button.clicked.emit()
            expect("service.connected && service.stations.length === 2")
            assert js("service.nativeBackend.snapshot.keepSignedIn")
            print("Phone retries a temporarily locked saved sign-in without credentials")
            return
        if "--keychain" in sys.argv and "--deny" in sys.argv:
            expect(setup)
            wait()
            button = window.findChild(QQuickItem, "unlockSavedSignIn")
            assert button and button.isVisible() and store.needs_authorization and not store.authorize_next
            point = button.mapToScene(QPoint(int(button.width()/2), int(button.height()/2)))
            QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, point.toPoint())
        if "--keychain" in sys.argv:
            expect("service.connected && service.stations.length === 2")
            expect('panel.currentTab === "stations" && panel.launchStations')
            assert not store.authorize_next and not store.needs_authorization
            print("Keychain restore, renewal and station cards passed")
            return
        if "--restore" in sys.argv and phone:
            wait(100)
            assert js('page === "loading" && service.sessionPending')
        if "--restore" in sys.argv and not phone:
            wait(100)
            expect('panel.currentTab === "stations" && panel.loadingStations && service.sessionPending')
        if "--add-station-help" in sys.argv:
            expect("service.connected && service.stations.length === 2")
            probe = BrowserProbe()
            QDesktopServices.setUrlHandler("https", probe, "open")
            try:
                opened = "pandoraStationHelpOpen" if phone else "panel.pandoraStationHelpOpen"
                add = "phoneAddStationButton" if phone else "addStationTabButton"

                def search(term, keyboard=False):
                    field = locate("pandoraStationQuery", window.contentItem())
                    assert field and field.isEnabled()
                    field.forceActiveFocus()
                    field.setProperty("text", term)
                    if keyboard:
                        QTest.keyClick(window, Qt.Key_Return)
                    else:
                        click("pandoraStationSearch")
                    expect(f'service.musicSearchQuery === "{term}" && !service.musicSearching')
                    wait(60)

                click(add)
                expect(opened)
                search("Offline", keyboard=True)
                expect('service.musicSearchError === "Catalog unavailable."')
                assert "Catalog unavailable." in locate("pandoraStationStatus", window.contentItem()).property("text")
                assert not probe.urls and not client.creations
                click("pandoraStationFallback")
                label = locate("pandoraStationHelpMessage", window.contentItem())
                assert label and ("www.pandora.com" if phone else "using the same account") in label.property("text")
                if phone:
                    assert locate("pandoraStationOpenBrowser", window.contentItem()) is None
                    click("pandoraStationBack")
                    click("pandoraStationDismiss")
                    expect('!pandoraStationHelpOpen && page === "stations"')
                    query = window.findChild(QQuickItem, "phoneStationFilter")
                    query.forceActiveFocus()
                    QTest.keyClick(window, Qt.Key_Z)
                    QTest.keyClick(window, Qt.Key_Return)
                    expect('pandoraStationHelpOpen && query.text.toLowerCase() === "z"')
                    assert locate("pandoraStationQuery", window.contentItem()).property("text").lower() == "z"
                    QTest.keyClick(window, Qt.Key_Escape)
                    expect('!pandoraStationHelpOpen && query.activeFocus')
                    assert not probe.urls
                    query.setProperty("text", "Blue Hour")
                    QTest.keyClick(window, Qt.Key_Return)
                    expect('page === "player" && service.stationPath === "ST:2" && service.playing')
                    js('openPage("stations"); query.clear()')
                else:
                    assert not probe.urls
                    click("pandoraStationOpenBrowser")
                    expect("!panel.pandoraStationHelpOpen")
                    assert probe.urls == ["https://www.pandora.com/"]
                    js('panel.stationFilter = "Nothing matches"')
                    click("addStationEmptyButton")
                    expect('panel.pandoraStationHelpOpen && panel.stationFilter === "Nothing matches"')
                    assert locate("pandoraStationQuery", window.contentItem()).property("text") == "Nothing matches"
                    click("pandoraStationDismiss")
                    js("panel.focusSearch()")
                    wait()
                    QTest.keyClick(window, Qt.Key_Return)
                    expect("panel.pandoraStationHelpOpen")
                    QTest.keyClick(window, Qt.Key_Escape)
                    expect('!panel.pandoraStationHelpOpen && panel.stationFilter === "Nothing matches"')
                    js('panel.stationFilter = ""')

                click(add)
                expect(opened)
                search("Missing")
                assert not js("service.musicSearchResults.length || service.musicSearchError")
                assert not locate("pandoraStationCreate", window.contentItem()).isEnabled()
                search("Twilight", keyboard=True)
                expect("service.musicSearchResults.length === 2")
                QTest.keyClick(window, Qt.Key_X)
                expect("!service.musicSearchResults.length")
                assert not locate("pandoraStationCreate", window.contentItem()).isEnabled()
                assert not locate("pandoraStationSave", window.contentItem()).isEnabled()
                search("Twilight")
                assert not client.creations
                click("pandoraStationCreate")
                expect('service.createStationError === "Station unavailable."')
                assert js(opened + " && service.stations.length === 2")
                assert client.creations == ["mcR123"]
                if phone:
                    assert js('service.stationPath === "ST:2" && service.playing')
                click("pandoraStationResult1")
                assert client.creations == ["mcR123"]
                click("pandoraStationCreate")
                expect("!" + opened + ' && service.stationPath === "ST:3" && service.playing')
                expect('service.stations.some(s => s.path === "ST:3" && s.name === "Twilight Radio")')
                assert client.creations == ["mcR123", "mcS456"]
                js('openPage("stations")' if phone else 'panel.focusSearch()')
                click(add)
                expect(opened)
                search("Sunrise")
                expect("service.musicSearchResults.length === 1")
                click("pandoraStationSave")
                expect("!" + opened + ' && service.stations.some(s => s.path === "ST:4" && s.name === "Sunrise Radio")')
                assert js('service.stationPath === "ST:3" && service.playing')
                assert js('page === "stations"' if phone else 'panel.currentTab === "stations"')
                notice = locate("updateNotice", window.contentItem())
                assert notice and "Sunrise Radio" in notice.property("message")
                assert client.creations == ["mcR123", "mcS456", "mcR321"]
                assert probe.urls == ([] if phone else ["https://www.pandora.com/"])
                print("Add Station search, error recovery, website fallback, Add & play and Save passed on",
                      "phone" if phone else "desktop")
            finally:
                QDesktopServices.unsetUrlHandler("https")
            return
        if "--listening" in sys.argv:
            expect("service.connected && service.stations.length === 21")
            field, library = ("query.text", "library") if phone else ("panel.stationFilter", "panel")
            for number in (21, 19, 21):
                js(f'{field} = "{number} library"')
                expect(f'{library}.filteredStations[0]?.path === "ST:{number}"')
            js(f'{field} = ""')
            js('openPage("setup")' if phone else 'panel.chooseTab("setup")')
            wait()
            click("listeningToolsButton")
            click("sleep15")
            expect("service.status.sleepUntil > 0")
            assert "15 min" in locate("timerStatus", window.contentItem()).property("text")
            js("service.listening.sleep(0)")
            expect("!service.status.sleepUntil")
            click("openVisualizers")
            click("favoritePrism")
            expect('service.listening.preferences.favoriteEffects === "7"')
            click("toolsClose")
            js('service.listening.requested("Stations")')
            wait()
            assert js('service.listening.createCollection("Road trip")')
            assert not js('service.listening.createCollection("road trip")')
            js('service.listening.toggleMember("Road trip", "ST:3")')
            expect('service.listening.collections[0].paths[0] === "ST:3"')
            # Reorder a preview, then switch scopes with the same station IDs.
            js('service.setStationOrder(service.orderedStations.map(s => s.path).reverse())')
            original_rows = js('JSON.stringify(service.stationRows)')
            js('service.stationRows = service.stationRows.slice(0, 5)')
            js('service.listening.move(service.orderedStations[1].path, 1)')
            assert js('service.stationRanks.size') == 21
            assert js('service.stationRanks.get("ST:21")') == 0
            owner = js('service.listening.scope')
            js('service.status = Object.assign({}, service.status, {libraryScope:"other-test-user"})')
            assert js('service.stationRanks.size') == 0
            js('service.status = Object.assign({}, service.status, {libraryScope:' + json.dumps(owner) + '})')
            assert js('service.stationRanks.size') == 21
            js('service.listening.preferences.stationOrderJson = "{}"')
            js('service.stationRows = ' + original_rows)
            first = js('service.orderedStations[1].path')
            js('service.listening.move(service.orderedStations[1].path, 1)')
            assert js('service.orderedStations[2].path') == first
            js('service.listening.requested("Preferences & diagnostics")')
            wait()
            diagnostics = locate("playbackDiagnostics", window.contentItem()).property("text")
            assert "Renderer" in diagnostics and "://" not in diagnostics, "Missing or unsafe diagnostics"
            locate("radioRegion", window.contentItem()).setProperty("text", "Chicago")
            click("saveRegion")
            expect('service.listening.localQuery === "Chicago"')
            js('service.listening.schedule(true)')
            expect('["dark", "light"].includes(service.themeMode)')
            js('service.listening.schedule(false)')
            click("toolsClose")
            js('openPage("stations")' if phone else 'panel.chooseTab("stations")')
            js('service.finishStationCreation({id:"3", path:"ST:3", name:"Library 3 Radio"}, "", true, "Failed")')
            expect('service.savedPlaybackRetry === "ST:3"')
            expect('service.listening.failures[0] === "Station start failed"')
            wait()
            click("phoneRadioRetry" if phone else "retryBroadcast")
            expect('!service.savedPlaybackRetry')
            expect('service.playing && service.listening.recent.length === 1')
            js('service.listening.requested("Stations")')
            wait()
            station_list = locate("organizedStationList", window.contentItem())
            station_list.positionViewAtEnd()
            click("showCurrentStation")
            current = station_list.property("currentIndex")
            assert current >= 0 and js(f"service.orderedStations[{current}].path") == "ST:3"
            expect('service.playing && service.stationPath === "ST:3" && !service.pendingStationPick')
            click("toolsClose")
            for page in ("Recently played", "Lyrics", "Minimal player"):
                js('service.listening.requested("' + page + '")')
                wait()
                if page == "Minimal player":
                    click("toolsPlayPause")
                    expect("!service.playing")
                    click("toolsPlayPause")
                    expect("service.playing && service.listening.recent.length === 1")
                click("toolsClose")
            js('service.nativeBackend.signOut()')
            expect('!service.connected && !service.listening.recent.length && !service.listening.collections.length')
            expect('!service.listening.failures.length && !service.listening.lastFrameRate')
            print("Listening controls, collections, preferences, playback and sign-out passed")
            return
        if "--cards" in sys.argv and phone:
            expect('showCards && service.stations.length === 21')
            # Qt keeps the original source URL when the interceptor resolves it
            # to a local fixture. Check the actual visible Image in both layouts.
            ready = """(function ready(item) {
                if (item.visible && String(item.source) === "https://fixture.p-cdn.com/station.png"
                    && item.status === 1 && item.sourceSize.width === SIZE) return true
                return Array.from(item.children).some(ready)
            })(phone.contentItem)"""
            expect(ready.replace("SIZE", "500"))
            js('query.text = "Library 1 Radio"')
            expect("!showCards && " + ready.replace("SIZE", "256"))
            js('query.text = ""')
            click("phoneAddStationButton")
            expect("pandoraStationHelpOpen")
            click("pandoraStationDismiss")
            click("yourStationsTab")
            expect("!pandoraStationHelpOpen && showCards")
            click("manageStations")
            expect('page === "manage" && manageReturn === "stations"')
            click("phonePageAction")
            expect('page === "stations" && showCards')
            click("phoneRefreshStations")
            expect('service.stations.length === 21')
            click("headerPreferencesButton")
            expect('page === "setup"')
            wait()
            host.enable_widgets()
            expect('settings.carPlayStatus === "CarPlay widgets"')
            assert len(json.loads(js("widgetState"))["stations"]) == 21
            for mode in ("dark", "light", "album"):
                click("themeOption" + mode)
                expect(f'service.themeMode === "{mode}"')
            click("nowPlayingFrame")
            expect("!JSON.parse(phoneMedia).frame")
            click("nowPlayingFrame")
            expect("JSON.parse(phoneMedia).frame")
            expect("!JSON.parse(widgetState).liveStation")
            click("stationLiveActivity")
            expect("JSON.parse(widgetState).liveStation")
            click("stationLiveActivity")
            expect("!JSON.parse(widgetState).liveStation")
            host.enable_carplay()
            expect('settings.carPlayStatus === "CarPlay app"')
            button = window.findChild(QQuickItem, "settingsManageStations")
            assert button.isVisible()
            button.clicked.emit()
            expect('page === "manage"')
            wait()
            js('editor.begin(service.stations[0], false, false)')
            wait()
            window.findChild(QQuickItem, "stationNameInput").setProperty("text", "Night Drive")
            js('editor.submit()')
            expect('!editor.target && service.stations.some(s => s.name === "Night Drive")')
            js('editor.begin(service.stations[0], true, false); editor.cancel()')
            expect('!editor.target && service.stations.length === 21')
            js('editor.begin(service.stations[0], true, false); editor.submit()')
            expect('!editor.target && service.stations.length === 20')
            js('openPage("stations"); service.activateStation("ST:3")')
            expect('page === "player" && service.playing && service.stationPath === "ST:3"')
            check_station_handoff(lambda: js('service.activateStation("ST:4")'), "ST:4")
            print("Phone station cards, settings, rename, cancel and removal passed")
            return
        if "--cards" in sys.argv:
            window.resize(1440, 900)
            expect("service.connected && service.stations.length === 21 && panel.launchStations")
            wait(400)
            deck = window.findChild(QQuickItem, "launchDeck")
            assert deck.property("columns") == 8 and deck.property("pageRows") == 2
            # Initial grid: check exact destination (instead of just checking
            # which item shifted into the first slot), including scrolling and
            # the recentered five-card last row.
            def station_order():
                return json.loads(js("JSON.stringify(panel.filteredStations.map(s => s.path))"))

            def card_point(index):
                card = locate(f"launchCard_{index}", window.contentItem())
                assert card is not None, index
                center = card.mapToScene(QPoint(round(card.width() / 2), round(card.height() - 25))).toPoint()
                assert 0 < deck.mapFromScene(center).y() < deck.height(), index
                return center

            def drop_exact(source, target, hover=None, allow=True):
                before = station_order()
                start, end = card_point(source), card_point(target)
                last = end if hover is None else card_point(hover)
                y_before = deck.property("contentY") - deck.property("originY")
                QTest.mouseMove(window, start, 20)
                QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
                QTest.mouseMove(window, last, 20)
                assert deck.property("moving") == source
                assert deck.property("destination") == ((target if hover is None else hover) if allow else -1)
                QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, end)
                wait(180)
                expected = list(before)
                if allow:
                    expected.insert(target, expected.pop(source))
                assert station_order() == expected, (source, target, station_order(), expected)
                y_after = deck.property("contentY") - deck.property("originY")
                assert abs(y_after - y_before) < 2, (source, target, y_before, y_after)
                assert (card_point(target) - end).manhattanLength() < 5
                assert js("!service.playing && !service.pendingStationPick")

            assert station_order() == [f"ST:{i}" for i in range(1, 22)]
            assert locate("launchOptions_0", window.contentItem()) is None
            assert locate("hiddenStationCategoryButton", window.contentItem()) is None
            drop_exact(1, 12)
            drop_exact(12, 1)
            y_bottom = deck.property("contentHeight") - deck.height()
            deck.setProperty("contentY", deck.property("originY") + y_bottom)
            wait(200)
            drop_exact(8, 19, hover=17)
            drop_exact(19, 8)
            deck.setProperty("contentY", deck.property("originY"))
            wait()
            js("service.togglePin(service.stations[0]); service.togglePin(service.stations[1])")
            expect('service.pinnedStations.length === 2')
            drop_exact(0, 11, allow=False)
            drop_exact(11, 0, allow=False)
            drop_exact(0, 1)
            drop_exact(1, 0)
            js("service.togglePin(service.stations[0]); service.togglePin(service.stations[1])")
            expect('service.pinnedStations.length === 0')
            QTest.keyClick(window, Qt.Key_Down)
            QTest.keyClick(window, Qt.Key_Right)
            expect("panel.stationCursor === 9")
            QTest.keyClick(window, Qt.Key_Down)
            wait()
            assert deck.property("contentY") > 0
            previous_choice = station_order()[js("panel.stationCursor")]
            previous_offset = deck.property("contentY") - deck.property("originY")
            js('panel.stationFilter = "Library 21"')
            wait()
            assert deck.property("count") == 1 and deck.property("contentY") == 0
            assert not deck.property("reorderable")
            start = card_point(0)
            QTest.mouseMove(window, start)
            QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
            QTest.mouseMove(window, start + QPoint(50, 0), 20)
            assert deck.property("moving") < 0
            QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, start + QPoint(50, 0))
            assert deck.property("cardStride") > 300
            js('panel.stationFilter = ""')
            wait()
            assert station_order()[js("panel.stationCursor")] == previous_choice, "Clearing search lost the selection"
            assert abs(deck.property("contentY") - deck.property("originY") - previous_offset) < 2
            # A filter with no results should also preserve a mouse scroll,
            # even when its first visible row isn't the keyboard selection.
            js("panel.focusSearch()")
            wait()
            deck.setProperty("contentY", deck.property("originY") + previous_offset * 0.6)
            wait()
            mouse_offset = deck.property("contentY") - deck.property("originY")
            js('panel.chooseFilter("Recent")')
            expect("!panel.filteredStations.length")
            js('panel.chooseFilter("All")')
            wait()
            assert abs(deck.property("contentY") - deck.property("originY") - mouse_offset) < 2
            # A background library update can move a station while a filter
            # is open. Recover its identity, never the unrelated old slot.
            before_search = station_order()
            js('panel.selectResult(17); panel.stationFilter = "Library 21"')
            expect("panel.filteredStations.length === 1")
            js("service.setStationOrder(" + json.dumps(before_search[::-1]) + ")")
            js('panel.stationFilter = ""')
            expect('panel.filteredStations[panel.stationCursor]?.path === ' + json.dumps(before_search[17]))
            wait()
            card_point(js("panel.stationCursor"))
            js("service.setStationOrder(" + json.dumps(before_search) + ")")
            js("panel.focusSearch()")
            wait()
            first = locate("launchCard_0", window.contentItem())
            assert first is not None
            start = first.mapToScene(QPoint(int(first.width()/2), int(first.height() - 25))).toPoint()
            QTest.mouseMove(window, start, 50)
            assert js("!service.playing && !service.pendingStationPick")
            assert deck.property("moving") == -1
            QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
            QTest.mouseMove(window, start + QPoint(2, 0), 20)
            assert deck.property("moving") == -1
            stride = round(deck.property("cardStride"))
            QTest.mouseMove(window, start + QPoint(stride // 2, 0), 20)
            assert deck.property("moving") == 0
            QTest.mouseMove(window, start + QPoint(stride, 0), 20)
            QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, start + QPoint(stride, 0))
            expect('service.orderedStations[0].path === "ST:2" && !service.playing')

            first = locate("launchCard_0", window.contentItem())
            QTest.mouseMove(window, first.mapToScene(QPoint(35, 35)).toPoint(), 50)
            wait()
            click("launchPin_0")
            expect('service.isPinned("ST:2") && !service.playing')
            assert js('panel.filteredStations.length === 21 && service.isPinned("ST:2") && !service.playing')
            first = locate("launchCard_0", window.contentItem())
            QTest.mouseMove(window, first.mapToScene(QPoint(35, 35)).toPoint(), 50)
            wait()
            click("launchPin_0")
            expect('!service.isPinned("ST:2")')

            deck.setProperty("contentY", deck.property("contentHeight") - deck.height())
            wait()
            # The third of five cards on the short final row is centered.
            play = locate("launchCardBody_18", window.contentItem())
            assert play is not None
            assert abs(play.mapToScene(QPoint(round(play.width()/2), 0)).x()
                       - deck.mapToScene(QPoint(round(deck.width()/2), 0)).x()) < 4
            sidebar = window.findChild(QQuickItem, "stationSidebar")
            widths = []
            def record_width():
                widths.append(sidebar.width())
            sidebar.widthChanged.connect(record_width)
            click("launchCardBody_18")
            expect('service.stationPath === "ST:19" && service.playing && panel.sidebarCollapsed')
            wait(270)
            sidebar.widthChanged.disconnect(record_width)
            assert sidebar.width() == 0 and not any(widths), widths

            # A Mac station page keeps cards playing or not; other desktops
            # keep their existing active-playback station list and controls.
            js("panel.focusSearch()")
            wait()
            mac_cards = bool(window.property("cocoa"))
            body = "launchCardBody_" if mac_cards else "stationRowBody_"
            row = locate(body + "0", window.contentItem())
            next_row = locate(body + "1", window.contentItem())
            assert row is not None and next_row is not None
            if mac_cards:
                start, end = card_point(0), card_point(1)
            else:
                start = row.mapToScene(QPoint(int(row.width()/2), int(row.height()/2))).toPoint()
                end = next_row.mapToScene(QPoint(int(next_row.width()/2), int(next_row.height()/2))).toPoint()
            if not mac_cards:
                QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, start)
            assert js('service.stationPath === "ST:19"')
            original_order = js("JSON.stringify(service.orderedStations.map(s => s.path))")
            QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
            QTest.mouseMove(window, end, 30)
            QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, end)
            expect('service.orderedStations[0].path === "ST:1" && service.stationPath === "ST:19"')
            assert locate("stationOptions_0", window.contentItem()) is None
            js("service.setStationOrder(" + original_order + ")")
            wait()
            if mac_cards:
                QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, card_point(0))
            else:
                click("stationPlay_0")
            expect('service.stationPath === "ST:2" && service.playing')
            js('panel.playStation("ST:19")')
            expect('service.stationPath === "ST:19" && service.playing && panel.sidebarCollapsed')

            # Exercise both kinds of drawer rows after the first launch pick.
            js("service.togglePin(service.stations[0]); panel.toggleSidebar()")
            expect("service.pinnedStations.length === 1 && !panel.sidebarCollapsed")
            # A busy renderer can deliver the first animation frame after the
            # timer. Wait for the drawer and its delegates, not an arbitrary delay.
            sidebar = window.findChild(QQuickItem, "stationSidebar")
            for _ in range(40):
                pin = locate("drawerPin_0", window.contentItem())
                if sidebar.width() >= 210 and pin is not None:
                    break
                wait(60)
            assert 210 <= sidebar.width() <= 350 and pin is not None, sidebar.width()
            title = locate("centeredStationName", pin)
            assert title.property("text") == pin.property("centeredTitle")
            assert abs(title.mapToScene(QPoint(round(title.width()/2), 0)).x()
                       - pin.mapToScene(QPoint(round(pin.width()/2), 0)).x()) < 1.5
            assert not pin.property("currentStation")
            drawer_search = window.findChild(QQuickItem, "searchStationSidebarButton")
            drawer_add = window.findChild(QQuickItem, "addStationSidebarButton")
            drawer_search.forceActiveFocus()
            QTest.keyClick(window, Qt.Key_Right)
            assert drawer_add.hasActiveFocus() and not js("panel.sidebarCollapsed")
            QTest.keyClick(window, Qt.Key_Left)
            assert drawer_search.hasActiveFocus()
            QTest.keyClick(window, Qt.Key_Right)
            QTest.keyClick(window, Qt.Key_Return)
            expect('panel.pandoraStationHelpOpen && panel.currentTab === "nowplaying" && !panel.sidebarCollapsed')
            QTest.keyClick(window, Qt.Key_Escape)
            expect('!panel.pandoraStationHelpOpen && panel.currentTab === "nowplaying"')
            js('panel.closeSearch(); panel.browseTarget = "stations"; panel.stationCursor = 0')
            QTest.keyClick(window, Qt.Key_Right)
            expect("panel.sidebarCollapsed && !service.stationSidebarCollapsed && service.playing")
            js("panel.toggleSidebar()")
            wait(350)
            click("drawerPin_0")
            expect('service.stationPath === "ST:1" && service.playing && panel.sidebarCollapsed && panel.browseTarget === "player"')
            js("panel.toggleSidebar()")
            wait(350)
            check_station_handoff(lambda: click("drawerStation_0"), "ST:2")
            expect('service.stationPath === "ST:2" && service.playing && panel.sidebarCollapsed')
            js("panel.toggleSidebar()")
            wait(350)
            js('panel.browseTarget = "nowplaying"; panel.pinCursor = 0; panel.activateCursorStation()')
            expect('service.stationPath === "ST:1" && service.playing && panel.sidebarCollapsed')
            js("panel.toggleSidebar(); service.next()")
            expect('service.title === "Second song" && !panel.sidebarCollapsed')
            js('service.autoHideStations = false; panel.playStation("ST:2")')
            expect('service.stationPath === "ST:2" && service.playing && !panel.sidebarCollapsed')
            js('service.autoHideStations = true; panel.focusSearch()')
            wait(300)
            assert sidebar.width() > 0
            js('panel.playStation("ST:19")')
            assert sidebar.width() == 0, "Library pick animated the drawer over the player"
            expect('service.stationPath === "ST:19" && service.playing && panel.sidebarCollapsed && panel.currentTab === "nowplaying"')
            js("service.togglePin(service.stations[0])")
            wait(350)
            controls = ["visualizerPicker", "lyricsTogglePill", "headerActionsPill"]
            for size in ((850, 600), (1440, 900)):
                window.resize(*size)
                wait()
                items = [window.findChild(QQuickItem, name) for name in controls]
                assert all(item.isVisible() and item.height() == items[0].height() for item in items)
                toolbar = items[-1]
                buttons = [item.objectName() for item in toolbar.findChildren(QQuickItem)
                           if item.objectName().endswith("Button") and item.isVisible()]
                frame_buttons = ["minimizeWindowButton", "maximizeWindowButton"] if sys.platform == "win32" else []
                assert buttons == ["headerPreferencesButton", "showShortcutsButton", *frame_buttons,
                                   "fullscreenButton", "showMiniButton", "closePlayerButton"], buttons
            # macOS completes the transition asynchronously after windowState changes.
            js("service.visualizerMode = 0")
            wait(400)
            def tap_effect():
                pane = locate("playerVisualizer", window.contentItem())
                point = pane.mapToScene(QPoint(round(pane.width()/2), round(pane.height() - 12)))
                QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, point.toPoint())
            for toggle in (lambda: click("fullscreenButton"), tap_effect):
                toggle()
                expect("panel.fullscreen && panel.immersive && panel.sidebarCollapsed")
                if display_fullscreen:
                    assert window.property("displayFullscreen") and window.windowState() != Qt.WindowFullScreen
                    assert window.geometry() == window.screen().availableGeometry()
                wait(900 if sys.platform == "darwin" else 380)
                pane = locate("playerVisualizer", window.contentItem())
                assert pane.property("immersive") and pane.width() > window.width() * .86
                assert pane.property("centerHeight") > pane.height() * .94
                if toggle is tap_effect:
                    press_hide(window)
                    wait(900 if sys.platform == "darwin" else 300)
                    assert not window.isVisible() or window.windowStates() & Qt.WindowMinimized
                    assert js("service.playing") and not host.stopping.is_set()
                    host.trayAction.emit("full")
                    expect("panel.opened && service.playing")
                    wait(900 if sys.platform == "darwin" else 300)
                    assert window.isVisible() and not window.windowStates() & Qt.WindowMinimized
                    print("Fullscreen hide and restore kept playback active")
                if js("panel.fullscreen"):
                    toggle()
                expect("!panel.fullscreen && !panel.immersive")
                wait(900 if sys.platform == "darwin" else 380)
                assert window.windowState() != Qt.WindowFullScreen
            js("panel.focusSearch()")
            wait()
            click("manageStations")
            expect('panel.stationMode === "manage"')
            from PySide6.QtGui import QAccessible
            for action in ("rename", "remove"):
                target = locate(action + "-ST:2", window.contentItem())
                info = QAccessible.queryAccessibleInterface(target)
                label = info.text(QAccessible.Text.Name)
                assert label.startswith(action.capitalize() + " ") and label.split(maxsplit=1)[1]
            print("Rename and remove expose the station name")
            click("rename-ST:2")
            field = window.findChild(QQuickItem, "stationNameInput")
            field.setProperty("text", "Night Drive")
            click("confirmStationEdit")
            expect('!service.editBusy && service.stations.some(s => s.name === "Night Drive")')
            click("remove-ST:2")
            click("cancelStationEdit")
            expect("service.stations.length === 21")
            click("remove-ST:2")
            click("confirmStationEdit")
            expect('service.stations.length === 20 && service.playing && service.stationPath === "ST:19"')
            click("check-ST:1")
            click("check-ST:3")
            click("removeSelectedStations")
            click("confirmStationEdit")
            expect('service.stations.length === 18 && !service.editBusy && service.playing')
            js('panel.chooseTab("setup")')
            wait()
            click("settingsManageStations")
            expect('panel.currentTab === "stations" && panel.stationMode === "manage"')
            def back():
                if window.property("windowsDesktop"):
                    QTest.keyClick(window, Qt.Key_Escape)
                else:
                    js("panel.windowsBack()")
                wait(100)

            js("panel.openShortcutHelp()")
            back()
            expect('!panel.shortcutHelpOpen && panel.stationMode === "manage"')
            back()
            expect('panel.currentTab === "stations" && panel.stationMode === "library"')
            js('panel.stationFilter = "Indie"; panel.focusAddStation()')
            wait()
            back()
            expect('!panel.pandoraStationHelpOpen && panel.stationMode === "library" && panel.stationFilter === "Indie"')
            back()
            expect('!panel.stationFilter')
            js('panel.chooseTab("setup")')
            back()
            expect('panel.currentTab === "stations"')
            back()
            expect('panel.currentTab === "nowplaying"')
            js("if (panel.sidebarCollapsed) panel.toggleSidebar()")
            back()
            expect("panel.sidebarCollapsed && panel.opened")
            previous_tray = host.tray
            host.tray = object()
            back()
            expect("!panel.opened && service.playing")
            host.tray = previous_tray
            host.trayAction.emit("full")
            expect("panel.opened && service.playing")
            print("Passed toolbar, fullscreen, Escape, settings shortcut, batch removal, cards, scrolling, search, reorder, selection, rename, cancel and removal")
            return
        if "--restore" in sys.argv:
            expect("service.connected && service.stations.length === 2")
            expect('page === "stations"' if phone else 'panel.currentTab === "stations"')
            wait()
            stations = window.findChild(QQuickItem, "launchDeck")
            assert stations and stations.isVisible() and stations.property("count") == 2
            if host.tv:
                def press(*keys):
                    for key in keys:
                        QTest.keyClick(window, key)
                press(Qt.Key_Return)
                expect('panel.currentTab === "nowplaying" && service.playing && service.canRate')
                press(Qt.Key_Left)
                expect('panel.tvColumn === 1 && panel.currentTab === "nowplaying"')
                press(Qt.Key_Return)
                expect('service.title === "Third song" && service.playing')
                press(Qt.Key_Left, Qt.Key_Return)
                expect("panel.tvColumn === 0 && service.thumbedDown")
                press(*([Qt.Key_Right] * 4), Qt.Key_Return)
                expect("panel.tvColumn === 4 && service.loved")
                press(*([Qt.Key_Left] * 5))
                expect('panel.currentTab === "stations"')
                js("service.autoHideStations = false")
                press(Qt.Key_Down, Qt.Key_Return)
                expect('service.stationPath === "ST:2" && service.playing && panel.currentTab === "stations"')
                js("service.autoHideStations = true")
                press(Qt.Key_Return)
                expect('panel.currentTab === "nowplaying" && panel.tvColumn === 2')
                print("TV remote feedback, station navigation and auto-hide passed")
                return
            if not phone:
                sidebar = window.findChild(QQuickItem, "stationSidebar")
                toggle = window.findChild(QQuickItem, "stationSidebarToggle")
                assert not sidebar.isVisible() and sidebar.width() == 0 and not toggle.isVisible()
                js("panel.toggleSidebar()")
                expect("panel.sidebarCollapsed && !service.stationSidebarCollapsed")
                js('panel.playStation("ST:1")')
                expect("panel.currentTab === 'nowplaying' && panel.sidebarCollapsed && service.playing")
                wait(300)
                assert sidebar.width() == 0 and toggle.isVisible()
                assert not js("service.stationSidebarCollapsed")
                js("panel.toggleSidebar()")
                wait(300)
                assert sidebar.isVisible() and sidebar.width() > 0 and toggle.isVisible()
                js("panel.focusSearch()")
                expect("!panel.sidebarCollapsed && !panel.launchStations")
                js('panel.chooseTab("nowplaying")')
                js("service.applyStatus({connected:true, stationPath:'ST:1'}); panel.open('{}')")
                expect("panel.currentTab === 'stations' && panel.launchStations && panel.sidebarCollapsed")
                js('panel.closeSearch(); panel.toggleSidebar()')
                assert not sidebar.isVisible() and not toggle.isVisible()
                js("service.applyStatus({connected:true, stationPath:'ST:1', title:'Paused', playing:false})")
                expect("panel.currentTab === 'nowplaying' && !panel.sidebarCollapsed")
                check_pending_sign_out()
            print("Saved session opened Stations")
            return
        expect("service.nativeBackend.canSignIn && !service.sessionPending")
        expect(setup)
        wait()
        email = window.findChild(QQuickItem, "nativeEmailField")
        assert email and email.isVisible() and email.isEnabled()
        if "--first-sign-in" in sys.argv:
            password = window.findChild(QQuickItem, "nativePasswordField")
            remember = window.findChild(QQuickItem, "nativeKeepSignedIn")
            submit = window.findChild(QQuickItem, "nativeSignInButton")
            assert remember.isVisible() and remember.property("checked")
            email.setProperty("text", "  ")
            password.accepted.emit()
            assert not submit.isEnabled() and email.hasActiveFocus()
            email.setProperty("text", "  player@example.invalid  ")
            password.accepted.emit()
            assert password.hasActiveFocus() and not submit.isEnabled()
            remember.setProperty("checked", False)
            password.setProperty("text", "  fixture  ")
            assert submit.isEnabled()
            with patch.object(client, "login", side_effect=PandoraError("Fixture unavailable")) as attempt:
                submit.clicked.emit()
                assert not password.property("text")
                expect("service.nativeBackend.canSignIn && !!service.nativeBackend.error")
                attempt.assert_called_once_with("player@example.invalid", "  fixture  ", False)
            assert not remember.property("checked")
            password.setProperty("text", "fixture")
            submit.clicked.emit()
            # Desktop unloads setup as soon as the library opens.
            assert not password.property("text")
            expect("service.connected && service.stations.length === 2")
            print("First sign-in focus, whitespace, opt-out, failure, clearing and retry passed")
            return
        launcher = window.findChild(QQuickItem, "registerLauncherButton")
        assert launcher and launcher.isVisible() == (not phone and sys.platform != "darwin")
        notice = window.findChild(QQuickItem, "updateNotice")
        button = window.findChild(QQuickItem, "checkUpdatesButton")
        assert button and button.isEnabled() and notice and not notice.isVisible()
        updates = window.findChild(QQuickItem, "appUpdates")
        button = window.findChild(QQuickItem, "checkUpdatesButton")
        assert updates and updates.isVisible() and updates.height() > 0
        assert button and button.isVisible() and button.isEnabled()
        for name in ("playerAppearance", "nativePandoraAccount", "lyricsPrivacyCard"):
            card = window.findChild(QQuickItem, name)
            if card and card.isVisible():
                assert card.parentItem() == updates.parentItem() and (card.y() > updates.y() if phone else card.y() < updates.y()), name
        if not phone and sys.platform in ("darwin", "win32"):
            frame = window.geometry()
            window.resize(680, 480)
            wait(160)
            assert window.width() == 680 and window.height() == 480
            for name in ("left", "right", "top", "bottom", "topLeft", "topRight", "bottomLeft", "bottomRight"):
                edge = locate("resize-" + name, window.contentItem())
                assert edge and edge.isVisible() and edge.isEnabled(), name
            if sys.platform == "darwin":
                # The headless Qt platform reports no native system resize.
                # Exercise the real edge MouseAreas and their fallback.
                right = QPoint(window.width() - 3, window.height() // 2)
                QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, right)
                QTest.mouseMove(window, right - QPoint(40, 0), 60)
                QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, right - QPoint(40, 0))
                wait(100)
                assert (window.width(), window.height()) == (640, 480)
                bottom = QPoint(window.width() // 2, window.height() - 3)
                QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, bottom)
                QTest.mouseMove(window, bottom - QPoint(0, 35), 60)
                QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, bottom - QPoint(0, 35))
                wait(100)
                assert (window.width(), window.height()) == (640, 445)
            elif sys.platform == "win32":
                assert window.flags() & Qt.FramelessWindowHint
                for name in ("minimizeWindowButton", "maximizeWindowButton", "fullscreenButton"):
                    control = locate(name, window.contentItem())
                    assert control and control.isVisible() and control.isEnabled(), name
                js("panel.toggleWindowMaximized()")
                expect("panel.windowMaximized")
                js("panel.toggleFullscreen()")
                expect("panel.fullscreen")
                js("panel.toggleFullscreen()")
                expect("panel.windowMaximized && !panel.fullscreen")
                js("panel.toggleWindowMaximized()")
                expect("!panel.windowMaximized")
            window.setGeometry(frame)
            wait(160)
        version = js("service.updater.currentVersion")
        with patch("release_update.latest_desktop_release", return_value={"tag_name": "v" + version}), \
                patch("windows_update.prepare"):
            js("service.updater.check()")
            expect("!service.updater.busy && service.updater.latestVersion !== ''")
            assert not notice.isVisible()
            button.clicked.emit()
            expect("!service.updater.busy")
            assert notice.isVisible() and "up to date" in notice.property("message")
            assert version in notice.property("message")
        if not phone and sys.platform in ("darwin", "win32"):
            offer = {"tag_name": "v9999.0.0", "assets": [{"digest": "checked"}]}
            with patch("release_update.latest_desktop_release", return_value=offer) as latest, \
                    patch("release_update.install_macos", side_effect=ValueError("Test stopped install")) as mac, \
                    patch("windows_update.prepare") as windows:
                js("service.updater.check()")
                expect("!service.updater.busy && service.updater.updateAvailable")
                latest.return_value = {"tag_name": "v9999.0.1"}
                windows.side_effect = ValueError("Test stopped install")
                js("service.updater.install()")
                expect("!service.updater.busy && service.updater.failed")
                latest.assert_called_once()
                if sys.platform == "darwin":
                    mac.assert_called_once_with(offer)
                else:
                    windows.assert_called_with(host.update_cache, offer, install=True)
                assert js("service.updater.message") == "Test stopped install"
        js('query.text = "old search"' if phone else 'panel.stationFilter = "old search"')
        email.setProperty("text", "player@example.invalid")
        password = window.findChild(QQuickItem, "nativePasswordField")
        password.setProperty("text", "fixture")
        assert window.findChild(QQuickItem, "nativeKeepSignedIn").property("checked")
        window.findChild(QQuickItem, "nativeSignInButton").clicked.emit()
        assert not password.property("text")
        expect("service.connected && service.stations.length === 2")
        expect('showCards' if phone else 'panel.currentTab === "stations" && panel.launchStations')
        if not phone and not host.tv:
            assert js("!!service.libraryScope"), "Fixture login did not establish a listener scope"
        wait()
        deck = window.findChild(QQuickItem, "launchDeck")
        assert deck.isVisible() and deck.property("count") == 2
        if phone:
            stacked = deck.property("columns") == 1
            start = deck.mapToScene(QPoint(int(deck.width()/(2 if stacked else 4)),
                                           int(deck.height()/(4 if stacked else 2)))).toPoint()
            QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
            wait(430)
            end = start + (QPoint(0, int(deck.height()/2)) if stacked else QPoint(int(deck.width()/2), 0))
            QTest.mouseMove(window, end, 50)
            QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, end)
        else:
            js("panel.closeSearch(); panel.focusSearch()")
            wait()
            assert deck.isVisible() and deck.property("count") == 2
            stride = int(deck.property("cardStride"))
            first = locate("launchCard_0", window.contentItem())
            assert first is not None
            start = first.mapToScene(QPoint(int(first.width()/2), int(first.height() - 25))).toPoint()
            end = start + QPoint(stride, 0)
            QTest.mousePress(window, Qt.LeftButton, Qt.NoModifier, start)
            QTest.mouseMove(window, start + QPoint(stride // 2, 0), 20)
            assert deck.property("moving") == 0
            QTest.mouseMove(window, end, 50)
            QTest.mouseRelease(window, Qt.LeftButton, Qt.NoModifier, end)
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
        if phone and "--widget-first-track" in sys.argv:
            # Drive the same worker entry point as a real widget play intent.
            # Hold both cover downloads deterministically, not with a timer.
            gates, snapshots = [Event(), Event()], []
            load_artwork = host.bridge.load_artwork
            request = 0

            def hold_artwork(url):
                nonlocal request
                index = request
                request += 1
                if index < len(gates) and not gates[index].wait(15):
                    return {}
                return load_artwork(url)

            def snapshot(title, with_cover):
                for _ in range(60):
                    for data, cover in snapshots:
                        if data["title"] == title and bool(cover) == with_cover:
                            return data, cover
                    wait(50)
                raise AssertionError((title, with_cover, snapshots))

            host.bridge.load_artwork = hold_artwork
            host.widgetStateChanged.connect(lambda data, cover: snapshots.append((json.loads(data), cover)))
            host.enable_widgets()
            expect("!!widgetState")
            try:
                assert host.widget_action("play", "ST:1")
                first, _ = snapshot("After the Rain", False)
                expect("service.playing")
                gates[0].set()
                with_cover, path = snapshot("After the Rain", True)
                assert with_cover["track"] == first["track"] and path.startswith("file:")
                assert host.widget_action("next", first["track"])
                second, _ = snapshot("Second song", False)
                assert second["track"] != first["track"]
                gates[1].set()
                second_with_cover, _ = snapshot("Second song", True)
                assert second_with_cover["track"] == second["track"]
                assert host.widget_action("stop", second["track"])
                expect("!service.status.trackId && !service.playing")
                paused, cover = snapshots[-1]
                assert paused["connected"] and not paused["track"] and not paused["playing"]
                snapshots.clear()
                assert host.widget_action("play", "ST:1")
                resumed, path = snapshot("After the Rain", True)
                assert resumed["track"] != second["track"] and path.startswith("file:")
                print("Passed widget first track, delayed cover, next track, stop, and fresh playback")
            finally:
                for gate in gates:
                    gate.set()
            return
        js('service.activateStation("ST:1")')
        expect("service.playing && service.positionSeconds > 0 && service.volumeSupported")
        expect('page === "player"' if phone else 'panel.currentTab === "nowplaying" && panel.sidebarCollapsed')
        expect("service.artUrl && service.backdropUrl && service.artPalette.swatches.length > 0")
        expect("service.lyricsPanelVisible")
        expect('service.lyricState === "ready"')
        if phone:
            expect('stationBadge.visible && stationBadge.enabled && !stationBadge.active && art.width > 90')
            click("phoneStationBadge")
            expect('stationBadge.active && service.isPinned("ST:1")')
            click("phoneStationBadge")
            expect('!stationBadge.active && !service.isPinned("ST:1")')
            click("phonePageAction")
            expect('page === "stations"')
            click("phoneMiniPlayerAction")
            expect('page === "player"')
            widget_events = []
            host.widgetStateChanged.connect(lambda data, cover: widget_events.append((json.loads(data), cover)))
            assert not js("widgetState")
            host.enable_widgets()
            wait()
            widget, cover = widget_events[-1]
            assert widget["track"] and widget["title"] == "After the Rain" and widget["playing"]
            assert widget["lastStation"]["path"] == "ST:1" and widget["duration"] == 30
            assert widget["recentStations"] == [widget["lastStation"]]
            assert widget["elapsed"] > 0 and widget["canPin"] and widget["canSnooze"]
            assert cover.startswith("file:") and not host.carPlayConnected
            swatches = js("service.artPalette.swatches").toVariant()[:5]
            total_weight = sum(s["weight"] for s in swatches)
            assert swatches and widget["albumColors"] == [
                {"rgb": int(s["color"][1:], 16), "weight": max(1, round(100 * s["weight"] / total_weight))}
                for s in swatches
            ]
            assert widget["stations"][0] == {"name": "Blue Hour Radio", "path": "ST:2", "pinned": True}
            assert not {"artUrl", "lines", "session", "stream", "password", "email"} & widget.keys()
            assert len(widget_events) == 1  # Audio ticks must not trigger widget reloads.
            for mode, colors in [("light", (0xf4f5f8, 0x20212a, 0x365fba)), ("dark", (0x1a1b26, 0xc0caf5, 0x7aa2f7))]:
                js(f'service.themeMode = "{mode}"')
                wait()
                assert widget_events[-1][0]["theme"] == dict(zip(("background", "foreground", "accent"), colors))
            js('service.themeMode = "album"')
            wait()
            assert widget_events[-1][0]["theme"] == widget["theme"]
            with TemporaryDirectory() as preferences:
                settings = QSettings(str(Path(preferences) / "fixture.ini"), QSettings.IniFormat)
                assert watch_player_preference(settings, "ios")
                assert not watch_player_preference(settings, "darwin")
                settings.setValue("watchPlayer", False)
                settings.sync()
                saved = QSettings(settings.fileName(), QSettings.IniFormat)
                assert not watch_player_preference(saved, "ios")
            # The offscreen host is not iOS. Its own setting still starts off.
            assert not widget_events[-1][0]["watchPlayer"]
            host.watchPlayer = True
            assert widget_events[-1][0]["watchPlayer"]
            host.watchPlayer = False
            assert not widget_events[-1][0]["watchPlayer"]
            assert now_playing_fields({"title": "Rêve sans fin", "artist": "PLÜM",
                                       "album": " RE\u0302VE  SANS FIN "}) == ["Rêve sans fin", "PLÜM", ""]
            assert now_playing_fields({"title": "Song", "artist": "song",
                                       "album": "Record"}) == ["Song", "", "Record"]
            assert now_playing_fields({"title": "Flight", "artist": "", "album": "",
                                       "stationName": "Night Radio"}) == ["Flight", "Night Radio", ""]
            assert now_playing_fields({"title": "Flight", "artist": "", "album": "",
                                       "stationName": " flight "}) == ["Flight", "", ""]
            states, collections = [], []
            host.carPlayStateChanged.connect(lambda data: states.append(json.loads(data)))
            host.carPlayStationsChanged.connect(lambda data: collections.append(json.loads(data)))
            host.carplay_action("connected")
            js('openPage("stations")')
            expect('!showingPlayer && !service.lyricsPanelVisible')
            wait()
            state = states[-1]
            assert not {"mode", "modes", "effect", "lyricsEnabled", "lyricState", "lines"}.intersection(state)
            assert collections[-1][0]["path"] == "ST:2"
            assert collections[-1][1]["recent"] == 0 and state["theme"] == widget["theme"]
            assert collections[-1][0]["thumbnail"] == "fixture://art/2"
            assert collections[-1][0]["pinned"] and not state["pinned"] and state["canPin"]
            assert collections[-1][0]["radio"] and state["canEditPins"]
            assert state["stationPalette"]["pin"] == js("widgetRGB(selectionAccent)")
            assert state["stationPalette"]["card"] == js("widgetRGB(Qt.tint(surface, Commons.Util.alpha(selectionAccent, 0.055)))")
            assert state["cardSize"] == "Wide" and not state["keepCards"]
            host.carplay_action("cardSize", "Square")
            host.carplay_action("cardSize", "bad")
            host.carplay_action("keepCards", "yes")
            wait()
            assert states[-1]["cardSize"] == "Square" and states[-1]["keepCards"]
            host.carplay_action("cardSize", "Wide")
            host.carplay_action("keepCards", "no")
            assert state["stationName"] == "Glasshouse Radio" and state["album"] == "Nightfall"
            assert state["artUrl"].startswith("file:") and state["duration"] == 30 and state["elapsed"] > 0
            assert state["canSkip"] and state["canToggle"]
            track = state["track"]
            decoder = host.audio.player
            host.carplay_action("pause", track)
            expect("!service.playing")
            host.carplay_action("unpinStation", "ST:2")
            expect('!service.isPinned("ST:2")')
            host.carplay_action("unpinStation", "ST:2")
            host.carplay_action("pinStation", "missing")
            host.carplay_action("pinStation", "ST:2")
            expect('service.isPinned("ST:2")')
            host.carplay_action("pinStation", "ST:2")
            wait()
            assert js('service.isPinned("ST:2") && !service.playing && service.stationPath === "ST:1"')
            host.carplay_action("play", "ST:1")
            expect("service.playing")
            expect('page === "player"')
            assert host.audio.player is decoder and js("carPlayTrack") == track
            expect("completedStationPicks === 1")
            js('service.autoHideStations = false; openPage("stations")')
            host.carplay_action("play", "ST:1")
            wait()
            assert js('page === "stations" && completedStationPicks === 1')
            js("service.autoHideStations = true")
            host.carplay_action("play", "ST:1")
            expect('page === "player" && completedStationPicks === 2')
            wait()
            assert states[-1]["completedStationPicks"] == 2
            host.carplay_action("pin", "ST:1")
            expect('service.isPinned("ST:1")')
            wait()
            assert states[-1]["pinned"] and all(row["pinned"] for row in collections[-1])
            host.carplay_action("pin", "ST:1")
            expect('!service.isPinned("ST:1")')
            host.carplay_action("love", track)
            expect("service.loved")
            host.carplay_action("love", track)  # delayed duplicate must not undo a rating
            wait()
            assert js("service.loved")
            host.carplay_action("unlove", track)
            expect("!service.loved")
            host.carplay_action("ban", track)
            expect("service.thumbedDown")
            host.carplay_action("unban", track)
            expect("!service.thumbedDown")
            host.carplay_action("play", "ST:2")
            expect('service.stationPath === "ST:2" && service.playing && service.canRate')
            host.carplay_action("next", track)
            host.carplay_action("pause", track)
            host.carplay_action("love", track)
            host.carplay_action("pin", "ST:1")
            wait()
            assert js('service.title === "After the Rain" && service.playing && !service.loved && !service.isPinned("ST:1")')
            host.carplay_action("next", js("carPlayTrack"))
            expect('service.title === "Second song" && service.playing && service.canSnooze')
            host.carplay_action("snooze", js("carPlayTrack"))
            expect('service.title === "Third song" && service.playing')
            host.carplay_action("play", "ST:1")
            expect('service.stationPath === "ST:1" && service.playing && service.canRate && service.positionSeconds > 0')
            with patch("media.ct.CDLL"), patch("media.sys") as system:
                system.platform = "ios"
                apple = AppleMedia(host)
                js("publishPhoneMedia()")
                media_state = json.loads(apple.api.updatePhoneNowPlaying.call_args.args[0])
                assert media_state["track"] == js("carPlayTrack") and media_state["frame"]
                assert media_state["canRate"] and media_state["canPin"]
                assert "previousStation" not in media_state
                stream = host.audio.track.stream_name.encode()
                assert media_state["stream"].encode() == stream
                apple.update_spectrum("stale", bytes(7000), 3)
                apple.api.updatePhoneSpectrum.assert_not_called()
                for _ in range(60):
                    if apple.api.updatePhoneSpectrum.called:
                        break
                    wait(100)
                apple.api.updatePhoneSpectrum.assert_called_once()
                name, levels, count, elapsed = apple.api.updatePhoneSpectrum.call_args.args
                assert name == stream and count == len(levels) == 125 * 56 and elapsed > 0
                assert 0 < max(levels) <= 100 and max(levels) > min(levels)
                apple.carplay_handler(b"render", b"stale")
                apple.api.prepareCarVideo.assert_not_called()
                apple.carplay_handler(b"render", stream)
                assert apple.api.prepareCarVideo.call_args.args[1] > 0
                decoder = host.audio.player
                apple.api.carVideoClock.return_value = 1.5
                apple.carplay_handler(b"watch", stream)
                assert host.audio.video_timer.isActive() and not decoder.isPlaying()
                apple.api.stopCarVideo.return_value = 1.75
                apple.carplay_handler(b"audioOnly", stream)
                assert decoder is host.audio.player and decoder.isPlaying()
                assert decoder.position() >= 1700
                apple.api.carVideoClock.return_value = -1
                apple.carplay_handler(b"watch", stream)
                assert not host.audio.video_timer.isActive() and decoder.isPlaying()
                apple.handler(b"addPin")
                expect('service.isPinned("ST:1")')
                apple.handler(b"addPin")
                wait()
                assert js('service.isPinned("ST:1")')
                apple.handler(b"removePin")
                expect('!service.isPinned("ST:1")')
                apple.handler(b"interrupt")
                expect("!service.playing")
                apple.handler(b"interrupt-resume")
                expect("service.playing")
                apple.handler(b"interrupt")
                expect("!service.playing")
                apple.handler(b"pause")
                apple.handler(b"interrupt-resume")
                wait()
                assert not js("service.playing")
                apple.handler(b"resume")
                expect("service.playing")
                apple.handler(b"like")
                expect("service.loved")
                apple.handler(b"unrate")
                expect("!service.loved")
                # The CarPlay grid presents toggles, unlike the explicit
                # actions used by interactive widgets.
                target = js("carPlayTrack").encode()
                for button, flag in ((b"toggle", "!service.playing"), (b"love", "service.loved"),
                                     (b"ban", "service.thumbedDown")):
                    apple.carplay_handler(button, target)
                    expect(flag)
                    apple.carplay_handler(button, target)
                    expect(f"!({flag})")
                apple.deleteLater()
                QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)
            phone_mode = js("service.visualizerMode")
            assert {item["id"] for item in states[-1]["styles"]} == set(range(9))
            assert states[-1]["art"] == js("JSON.parse(phoneMedia).art").toVariant()
            assert states[-1]["stream"] == host.audio.track.stream_name
            host.carplay_action("style", "7")
            expect("service.visualizerMode === 7")
            host.carplay_action("style", "99")
            wait()
            assert js("service.visualizerMode === 7") and states[-1]["art"]["display"] == 7
            js('openPage("player"); expandedVisualizer = true')
            expect('expandedVisualizer')
            host.carplay_action("style", "3")
            expect('!expandedVisualizer')
            host.carplay_action("style", "8")
            wait()
            prior = states[-1]["art"]["display"]
            assert prior not in (3, 8)
            host.carplay_action("visualizer", "Random")
            wait()
            assert states[-1]["art"]["display"] not in (3, 8, prior)
            host.carplay_action("style", str(phone_mode))
            wait()
            assert js("service.visualizerMode") == phone_mode
            track = states[-1]["track"]
            decoder = host.audio.player
            # A transient path change (for example, at screen lock) must
            # leave buffered playback and its decoder untouched.
            before = decoder.position()
            host.media("network-lost")
            wait(350)
            assert decoder.position() > before and js("service.playing && !service.reconnecting")
            host.media("network-ready")
            wait()
            assert host.audio.player is decoder and states[-1]["track"] == track
            # An explicit offline hold still honors manual pause.
            host.network_online = False
            host.bridge.inbox.put(("network", 0, False))
            expect("service.reconnecting && !service.playing && !service.canGoNext")
            wait()
            assert states[-1]["reconnecting"] and not states[-1]["playing"] and not states[-1]["canSkip"]
            held = decoder.position()
            wait(350)
            assert decoder.position() == held and held > 0
            host.media("network-ready")
            expect("service.playing && !service.reconnecting")
            wait()
            assert host.audio.player is decoder and decoder.position() > held
            assert states[-1]["track"] == track
            host.network_online = False
            host.bridge.inbox.put(("network", 0, False))
            expect("service.reconnecting")
            host.carplay_action("pause", track)
            expect("!service.reconnecting && !service.playing")
            host.media("network-ready")
            wait()
            assert js("!service.playing")
            host.media("resume")
            expect("service.playing")
            host.carplay_action("disconnected")
            host.carplay_action("pause", track)
            wait()
            assert js("service.playing && !carPlayState && !carPlayStations")
            with patch("media.ct.CDLL"), patch("media.sys") as system:
                system.platform = "ios"
                apple = AppleMedia(host)
                assert apple.widget_handler(b"pause", track.encode())
                expect("!service.playing")
                wait()
                outgoing = apple.api.updateWidgetState.call_args.args
                assert not json.loads(outgoing[0])["playing"] and outgoing[1].startswith(b"file:")
                assert apple.widget_handler(b"pause", track.encode())
                wait()
                assert js("!service.playing")
                assert apple.widget_handler(b"resume", track.encode())
                expect("service.playing")
                assert apple.widget_handler(b"addPin", b"ST:1")
                expect('service.isPinned("ST:1")')
                assert apple.widget_handler(b"removePin", b"ST:1")
                expect('!service.isPinned("ST:1")')
                assert apple.widget_handler(b"love", track.encode())
                expect("service.loved")
                assert apple.widget_handler(b"unlove", track.encode())
                expect("!service.loved")
                js('openPage("stations")')
                apple.widget_handler(b"play", b"ST:2")
                expect('page === "player"')
                expect('service.stationPath === "ST:2" && service.playing')
                apple.widget_handler(b"next", track.encode())
                wait()
                assert js('service.title === "After the Rain"')
                assert apple.widget_handler(b"stop", js("carPlayTrack").encode())
                expect('!service.playing && !carPlayTrack && page === "stations"')
                apple.widget_handler(b"play", b"ST:1")
                expect('service.stationPath === "ST:1" && service.playing')
                expect('JSON.parse(widgetState).recentStations.map(s => s.path).join(",") === "ST:1,ST:2"')
                apple.deleteLater()
                QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)
            js('openPage("player")')
            # Exercise the actual touch handlers in the embedded and expanded pane.
            pane = window.findChild(QQuickItem, "playerVisualizer")
            touch = QTest.createTouchDevice()

            def swipe_visualizer(dx, dy, origin=None):
                start = origin or pane.mapToScene(QPoint(int(pane.width()/2), int(pane.height()/2))).toPoint()
                end = start + QPoint(dx, dy)
                QTest.touchEvent(window, touch).press(0, start, window).commit()
                for i in range(1, 5):
                    point = start + QPoint(round(dx*i/4), round(dy*i/4))
                    QTest.touchEvent(window, touch).move(0, point, window).commit()
                QTest.touchEvent(window, touch).release(0, end, window).commit()
                wait()

            old_mode = js("service.visualizerMode")
            js("service.visualizerMode = 0")
            expect("visualizer.visible && !expandedVisualizer")
            swipe_visualizer(-65, 1)
            expect("service.visualizerMode === 1 && !expandedVisualizer")
            swipe_visualizer(65, 1)
            expect("service.visualizerMode === 0 && !expandedVisualizer")
            swipe_visualizer(65, 1)
            expect("service.visualizerMode === 8 && !expandedVisualizer")
            swipe_visualizer(-65, 1)
            expect("service.visualizerMode === 0 && !expandedVisualizer")
            click("playerVisualizer")
            expect("expandedVisualizer")
            swipe_visualizer(65, 1)
            expect("service.visualizerMode === 8 && expandedVisualizer")
            swipe_visualizer(-65, 1)
            expect("service.visualizerMode === 0 && expandedVisualizer")
            swipe_visualizer(2, -65)
            assert js("service.visualizerMode === 0 && expandedVisualizer")
            click("playerVisualizer")
            expect("!expandedVisualizer")
            origin = pane.mapToScene(QPoint(int(pane.width()/2), int(pane.height()/2))).toPoint()
            js("service.visualizerMode = 3")
            expect("!visualizer.visible")
            swipe_visualizer(-65, 1, origin=origin)
            assert js("service.visualizerMode === 3 && !expandedVisualizer")
            js(f"service.visualizerMode = {old_mode}")
            print("Phone visualizer touch swipes passed (embedded, expanded, wrap, vertical, Off, and tap)")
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
        def transport(action):
            if phone:
                js("service.togglePlayback()" if action == "toggle" else "service.next()")
            else:
                host.trayAction.emit(action)
                assert not js("mini.opened")

        if phone:
            names = ["playerThumbDownButton", "playerSnoozeButton", "playerPlayButton",
                     "phoneSkip", "playerThumbUpButton"]
            row = locate("phoneRadioTransport", window.contentItem())
            controls = [locate(name, row) for name in names]
            assert all(controls)
            positions = [control.mapToScene(QPoint(0, 0)).x() for control in controls]
            assert all(left < right for left, right in zip(positions, positions[1:]))
            assert all(control.isEnabled() for control in controls)
            assert "previousStation" not in js("JSON.parse(phoneMedia)").toVariant()
        transport("toggle")
        expect("!service.playing")
        transport("toggle")
        expect("service.playing")
        click("playerThumbDownButton", window)
        expect("service.thumbedDown && !service.loved")
        click("playerThumbUpButton", window)
        expect("service.loved")
        transport("next")
        expect('service.title === "Second song" && service.playing && service.canSnooze')
        click("playerSnoozeButton", window)
        expect('service.title === "Third song" && service.playing')
        host.media("pause")
        expect("!service.playing")
        host.media("resume")
        expect("service.playing")
        js('service.searchPandoraMusic("Twilight")')
        # The live radio directory also matches Twilight. A partial result
        # must not be mistaken for the requested Pandora catalog station.
        expect('!service.nativeSearchInFlight && service.musicSearchResults.filter('
               's => s.musicId === "fixture" && s.title === "Twilight Radio").length === 1')
        js('openPage("stations")' if phone else 'panel.focusSearch()')
        js('service.createPandoraStation("fixture", true)')
        expect('service.stationPath === "ST:3" && service.playing')
        expect('page === "player"' if phone else 'panel.sidebarCollapsed && panel.currentTab === "nowplaying"')
        if not phone:
            js('service.enterMini("")')
            wait()
            mini, = [w for w in app.allWindows() if w.objectName() == "miniWindow"]
            assert mini.isVisible() and mini.height() > 250 and not window.isVisible()
            click("miniThumbDownButton", mini)
            expect("service.thumbedDown && !service.loved")
            click("miniThumbUpButton", mini)
            expect("service.loved && !service.thumbedDown")
            click("miniSnoozeButton", mini)
            expect('service.title === "Third song" && service.playing')
            host.trayAction.emit("full")
            expect("panel.opened && !mini.opened")
            host.trayAction.emit("mini")
            expect("mini.opened && !panel.opened")
            assert mini.isVisible() and not window.isVisible()
            host.trayAction.emit("full")
            wait(180)
            assert window.isVisible() and not mini.isVisible()
            js('service.openFullPlayer("", "setup")')
            expect('panel.opened && !mini.opened')
            full, = [w for w in app.allWindows() if w.objectName() == "fullWindow"]
            if full.property("windowsDesktop"):
                flags = full.flags()
                assert not flags & (Qt.FramelessWindowHint | Qt.MSWindowsFixedSizeDialogHint)
                for flag in (Qt.WindowTitleHint, Qt.WindowSystemMenuHint, Qt.WindowMinimizeButtonHint,
                             Qt.WindowMaximizeButtonHint, Qt.WindowCloseButtonHint):
                    assert flags & flag
                full.showNormal()
                wait()
                full.resize(full.minimumWidth() + 10, full.minimumHeight() + 10)
                wait()
                assert full.width() == full.minimumWidth() + 10
            full.close()
            if full.property("cocoa") or host.trayAvailable:
                expect("!panel.opened")
            else:
                assert full.windowState() == Qt.WindowMinimized
            assert js("service.playing")
            host.trayAction.emit("full")
            expect("panel.opened")
            assert full.isVisible()
            js('panel.chooseTab("nowplaying"); service.visualizerMode = 0')
            view = full.findChild(QQuickItem, "playerVisualizer")
            expect("panel.playerPresented && service.lyricsPanelVisible")
            assert view.property("shouldCapture")
            full.showMinimized()
            expect("!panel.presented && !service.lyricsPanelVisible && service.playing")
            assert not view.property("shouldCapture") and not view.property("motionAllowed")
            host.trayAction.emit("full")
            expect("panel.playerPresented && service.lyricsPanelVisible && service.playing")
            assert view.property("shouldCapture") and full.windowState() != Qt.WindowMinimized
            if "--desktop-quit" in sys.argv:
                full.requestActivate()
                wait(100)
                QTest.keyClick(full, Qt.Key_W, Qt.ControlModifier if full.property("cocoa") else Qt.MetaModifier)
                wait(120)
                assert not host.stopping.is_set() and host.worker.is_alive()
                assert js("service.playing") and (not js("panel.opened") or full.windowState() == Qt.WindowMinimized)
                host.trayAction.emit("full")
                expect("panel.opened && service.playing")
                assert full.isVisible() and full.windowState() != Qt.WindowMinimized
                timed_out = []
                def quit_key():
                    mod = Qt.ControlModifier if full.property("cocoa") else Qt.ControlModifier | Qt.ShiftModifier
                    QTest.keyClick(full, Qt.Key_Q, mod)
                watchdog = QTimer()
                watchdog.setSingleShot(True)
                watchdog.timeout.connect(lambda: (timed_out.append(True), app.exit(1)))
                watchdog.start(3000)
                QTimer.singleShot(0, quit_key)
                assert app.exec() == 0
                watchdog.stop()
                assert not timed_out and host.stopping.is_set() and not host.worker.is_alive()
                print("Passed desktop close, reopen, and bounded application quit with keyboard")
                return
        js("service.nativeBackend.signOut()")
        expect("!service.connected && !service.stations.length")
        expect(setup)
        if phone:
            wait()
            state, cover = widget_events[-1]
            assert not state["connected"] and not state["stations"] and not state["track"] and not cover
            assert not state["recentStations"] and not state.get("lastStation")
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
        # Opt in to a local album cover for visual review without committing artwork.
        cover = Path(os.environ.get("MICRO_PANDORA_TEST_COVER", STAGE / "assets" / "micro-pandora.png"))
        cover_bytes = cover.read_bytes()
        opener.return_value.open.side_effect = lambda *args, **kwargs: io.BytesIO(cover_bytes)
        if "--cards" in sys.argv and "--phone" not in sys.argv:
            # A v1.4.30 view preference can still exist on disk after update.
            # It must not keep a station out of the library in the new UI.
            prefs = QSettings(str(Path(directory) / "micro-pandora-view.ini"), QSettings.IniFormat)
            prefs.setValue("Player/hiddenStationCategoryJson", '["ST:1", "ST:21"]')
            prefs.sync()
        if "--view-defaults" in sys.argv or "--view-defaults-saved" in sys.argv:
            check_view_defaults(app, directory, "--view-defaults-saved" in sys.argv)
        elif "--keychain" in sys.argv:
            check_keychain(app, Path(directory))
        elif "--retry-saved-sign-in" in sys.argv:
            check_phone_sign_in(app, Path(directory))
        else:
            verify(app, "--phone" in sys.argv)
