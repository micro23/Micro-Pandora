"""Exercise the desktop and phone QML and TV bridge across separate processes.

Run with the portable build dependencies installed: python portable/check_station_art_restart.py
No Pandora account, HTTP service, or real device is used. Set MICRO_PANDORA_TEST_COVER
to test a real square album cover under the station size limit.
"""
import base64
from contextlib import nullcontext
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Event
from unittest.mock import Mock, patch

HERE = Path(__file__).resolve().parent
URLS = [f"https://fixture.p-cdn.com/station-{n}.png" for n in range(1, 4)]
SEARCH = "https://fixture.p-cdn.com/search.png"
PHOTO = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")


COVER = os.environ.get("MICRO_PANDORA_TEST_COVER")
if COVER:
    PHOTO = Path(COVER).read_bytes()


def eventually(assertion, wait):
    for _ in range(40):
        if assertion():
            return
        wait(60)
    assert assertion()


def player(mode, home, mobile):
    from PySide6.QtCore import QCoreApplication, QEvent, QEventLoop, QStandardPaths, QTimer, QUrl
    from PySide6.QtQml import QQmlAbstractUrlInterceptor, QQmlEngine, QQmlExpression
    from PySide6.QtGui import QImage
    from PySide6.QtWidgets import QApplication

    sys.path.insert(0, str(home / "staged"))
    from main import create
    from native_pandora_rest import DirectPandora

    def wait(milliseconds):
        loop = QEventLoop()
        QTimer.singleShot(milliseconds, loop.quit)
        loop.exec()

    from native_pandora import PandoraError
    from native_pandora_session import SavedSession
    store = Mock()
    store.transaction.side_effect = nullcontext
    store.load.return_value = SavedSession("fixture-device", "fixture-token")
    held, release = Event(), Event()
    if not mobile:
        prefs = home / "data/micro-pandora-native-session.ini"
        prefs.parent.mkdir(parents=True, exist_ok=True)
        origins = '["pandora-direct"]' if mode == "signed-out" else "[]"
        prefs.write_text("[Session]\nsignedOutOrigins=" + json.dumps(origins) + "\n")

    def stations(endpoint, payload):
        assert endpoint == "/v1/station/getStations" and payload["startIndex"] == 0
        if not mobile and mode == "warm":
            held.set()
            assert release.wait(12), "Desktop held the library behind the live request"
        return {"stations": [{"stationId": str(i), "name": f"Station {i}", "artUrl": url}
                             for i, url in enumerate(URLS, 1)]}

    def location(kind):
        return str(home / ("os-cache" if kind == QStandardPaths.CacheLocation else "data"))

    class RemoteGuard(QQmlAbstractUrlInterceptor):
        def __init__(self):
            super().__init__()
            self.requests = []

        def intercept(self, url, kind):
            if url.toString() in URLS:
                self.requests.append(url.toString())
                return QUrl()
            return url

    app = QApplication([])
    reference = QImage.fromData(PHOTO)
    assert not reference.isNull() and len(PHOTO) <= 1024 * 1024
    reference = reference.scaled(500, 500)
    # Allow for subpixel placement and the filtering of a real album image.
    tolerance = 12 if COVER else 0
    center = [reference.pixelColor(x, y).getRgb()[:3]
              for y in range(246, 255) for x in range(246, 255)]
    with patch("main.QStandardPaths.writableLocation", side_effect=location), \
            patch.object(DirectPandora, "request", side_effect=stations), patch("tasks.vault", return_value=store), \
            patch("main.AppleMedia"), patch("main.WindowsKeys"), patch("main.tray_icon", return_value=None), \
            patch("station_art_cache.build_opener") as opener:
        opener.return_value.open.side_effect = (
            (lambda *args, **kwargs: io.BytesIO(PHOTO)) if mode == "seed"
            else AssertionError("No HTTP fetch is necessary on warm startup")
        )
        engine, host = create(app, mobile=mobile)
        guard = RemoteGuard()
        engine.addUrlInterceptor(guard)
        root, = engine.rootObjects()
        context = QQmlEngine.contextForObject(root)

        def js(code):
            expr = QQmlExpression(context, root, code)
            value = expr.evaluate()[0]
            if expr.hasError():
                raise AssertionError(expr.error().toString())
            return value

        def local_covers(size):
            # Inspect the requested viewport only. A desktop playback drawer
            # alongside the list can show a second copy of the same station.
            return js("""(function(surface, viewport, size, mobile) {
              const images = []
              const files = new Set()
              function walk(item, inside) {
                if (!item.visible) return
                inside = inside || item.objectName === viewport
                const source = String(item.source)
                if (inside && source.startsWith("file:") && source.endsWith(".station-image")
                    && item.status === 1 && item.sourceSize.width === size
                    && (size !== 500 || !mobile || item.parent.directPhoto) && !files.has(source)) {
                  images.push(item)
                  files.add(source)
                }
                for (const child of Array.from(item.children)) walk(child, inside)
              }
              walk(surface, false)
              return images
            })(""" + ("phone.contentItem" if mobile else "panel.playerWindow.contentItem") +
               f', "{("launchDeck" if size == 500 else "stationList")}", {size}, {str(mobile).lower()})')

        def all_local_covers(size):
            return local_covers(size).property("length").toInt() == len(URLS)

        # Decoding alone can pass even when a GPU layer hides the cover.
        def all_cards_painted():
            points = json.loads(js("""(function() {
              const points = []
              function walk(item) {
                if (item.visible && item.directPhoto && item.cachedThumbnail) {
                  const point = item.mapToItem(phone.contentItem, item.width / 2, item.height / 2)
                  points.push([point.x, point.y])
                }
                for (const child of Array.from(item.children)) walk(child)
              }
              walk(phone.contentItem)
              return JSON.stringify(points)
            })()"""))
            if len(points) != len(URLS):
                return False
            grid = root.grabWindow()
            scale = grid.devicePixelRatio()
            for x, y in points:
                actual = grid.pixelColor(round(x * scale), round(y * scale)).getRgb()[:3]
                if not any(max(abs(a - b) for a, b in zip(actual, sample)) <= tolerance for sample in center):
                    return False
            return True

        def reopen(size):
            # The same delegates must remain decoded during a trip to another
            # page. A second cache hit after creating new Images would flash.
            images = local_covers(size)
            assert images.property("length").toInt() == len(URLS)
            js('openPage("setup")' if mobile else 'panel.chooseTab("setup")')
            wait(100)
            for index in range(len(URLS)):
                photo = images.property(index)
                assert photo.isQObject() and not photo.property("visible").toBool()
                assert photo.property("status").toInt() == 1
            js('openPage("stations")' if mobile else 'panel.chooseTab("stations")')
            assert all_local_covers(size)

        try:
            js("service.updater.automaticChecks = false")
            if not mobile:
                if mode == "signed-out":
                    eventually(lambda: js('panel.currentTab === "setup" && !service.sessionPending'), wait)
                    assert not js("service.connected || service.stations.length")
                    store.load.assert_not_called()
                    opener.assert_not_called()
                    return
                js("panel.playerWindow.width = 980; panel.playerWindow.height = 720")
                eventually(lambda: js('panel.stationGridLayout && panel.currentTab === "stations"')
                           and all_local_covers(500), wait)
                store.load.assert_called_once_with()
                assert host.audio._output is None, "Browsing initialized the playback device"
                if mode == "warm":
                    eventually(held.is_set, wait)
                    assert js("service.status.stationPreview && service.status.stationsPending")
                    with patch.object(host.client, "select", side_effect=PandoraError("Test stop")) as select:
                        js('panel.playStation("ST:1")')
                        eventually(lambda: select.called, wait)
                        select.assert_called_once_with("ST:1")
                    release.set()
                    eventually(lambda: js("!service.status.stationPreview && !service.status.stationsPending"), wait)
                reopen(500)
                # macOS also uses cards during windowed playback. Use its
                # fullscreen mode to exercise the same list as Linux/Windows.
                js('service.status = Object.assign({}, service.status, '
                   '{stationPath:"ST:1", trackId:"native-1", title:"Fixture"}); '
                   'panel.playerWindow.showFullScreen(); panel.focusSearch()')
                eventually(lambda: js('!panel.stationGridLayout && panel.currentTab === "stations"')
                           and all_local_covers(256), wait)
                reopen(256)
                assert len(list((home / "os-cache/station-art").glob("*.station-image"))) == len(URLS)
                assert opener.return_value.open.call_count == (len(URLS) if mode == "seed" else 0)
                assert not guard.requests, "Desktop tiles duplicated the worker download"
                return
            eventually(lambda: js('showCards && page === "stations"') and all_local_covers(500), wait)
            eventually(all_cards_painted, wait)
            reopen(500)
            assert len(list((home / "data/station-art").glob("*.station-image"))) == 3
            # Inspect what the audio worker sends to WidgetKit. The local
            # cover path is a separate input to the artwork encoder.
            snapshots = []
            host.widgetStateChanged.connect(lambda state, cover: snapshots.append((state, cover)))
            host.enable_widgets()
            eventually(lambda: snapshots and snapshots[-1][1].startswith("file:")
                       and snapshots[-1][1].endswith(".station-image")
                       and snapshots[-1][1] == js("service.savedStationCover(library.resumeStation.thumbnail)"), wait)
            assert ".station-image" not in snapshots[-1][0]
            if mode == "seed":
                assert opener.return_value.open.call_count == 3
                eventually(lambda: js('service.currentPins.state === "ok"'), wait)
                js('service.togglePin(service.stations[0])')
                eventually(lambda: host.pins.is_file(), wait)
                eventually(lambda: js('service.isPinned("ST:1")'), wait)
            else:
                eventually(lambda: js('service.isPinned("ST:1")'), wait)
                js('openPage("player")')
                wait(100)
                # Supply only a synthetic playback context: reopening Stations now
                # uses the list/drawer rather than the idle startup grid.
                # A stopped player retains its station path. Only a loaded
                # track switches the phone from launch cards to the list.
                js('service.status = Object.assign({}, service.status, '
                   '{stationPath:"ST:1", trackId:"native-1", title:"Fixture"}); openPage("stations")')
                eventually(lambda: js('!showCards && page === "stations"') and all_local_covers(256), wait)
                reopen(256)
                opener.assert_not_called()
            assert not guard.requests, "Station tiles duplicated the worker download"
        finally:
            release.set()
            host.shutdown()
            engine.deleteLater()
            QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)


def tv(mode, home):
    sys.path[:0] = [str(HERE / "tv"), str(home / "staged")]
    import engine

    class TVFixture(engine.TVPandora):
        def restore(self):
            self.session = "fixture"
            return True

        def request(self, endpoint, payload):
            assert endpoint == "/v1/station/getStations"
            return {"stations": [{"stationId": str(n), "name": f"Station {n}", "artUrl": url}
                                 for n, url in enumerate(URLS, 1)]}

    with patch.object(engine, "TVPandora", TVFixture), patch.object(engine, "_station_image") as fetch:
        fetch.side_effect = (lambda url: PHOTO) if mode == "seed" else AssertionError("Unexpected HTTP fetch")
        launch = json.loads(engine.dispatch("boot", object(), str(home / "files")))
        assert launch.get("signed") and [row[2] for row in launch["rows"]] == URLS, launch
        for row in launch["rows"]:
            # Deck.stationCards and Deck.stationList pass the same saved flag.
            assert engine.station_art(row[2], True) == PHOTO
        reopened = json.loads(engine.dispatch("stations"))
        assert reopened["rows"] == launch["rows"]
        for row in reopened["rows"]:
            assert engine.station_art(row[2], True) == PHOTO
        if mode == "seed":
            assert engine.station_art(SEARCH, False) == PHOTO
            assert fetch.call_count == len(URLS) + 1
        else:
            fetch.assert_not_called()
        assert len(list((home / "files/saved-station-art").glob("*.station-image"))) == len(URLS)


def main():
    if len(sys.argv) == 4:
        platform, mode, directory = sys.argv[1:]
        if platform == "tv":
            tv(mode, Path(directory))
        else:
            player(mode, Path(directory), platform == "phone")
        print(f"{platform}: {mode} passed")
        return

    from stage import assemble
    with TemporaryDirectory(prefix="station-art-restart-") as directory:
        home = Path(directory)
        assemble(build_mac_media=False, destination=home / "staged")
        env = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software"}
        def run(platform, mode):
            subprocess.run([sys.executable, __file__, platform, mode, directory], env=env, check=True)

        run("phone", "seed")
        # Put existing art where previous releases kept it. The next launch
        # should migrate it without making a second network request.
        (home / "os-cache").mkdir(exist_ok=True)
        (home / "data/station-art").rename(home / "os-cache/station-art")
        run("phone", "warm")
        # A later purge of throwaway cache must not erase the saved art.
        shutil.rmtree(home / "os-cache")
        run("phone", "warm")
        run("desktop", "seed")
        run("desktop", "warm")
        run("desktop", "signed-out")
        run("tv", "seed")
        run("tv", "warm")


if __name__ == "__main__":
    main()
