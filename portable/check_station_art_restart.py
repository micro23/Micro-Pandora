"""Exercise the released phone QML and TV bridge across separate processes.

Run with the portable build dependencies installed: python portable/check_station_art_restart.py
No Pandora account, HTTP service, or real device is used.
"""
import base64
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
URLS = [f"https://fixture.p-cdn.com/station-{n}.png" for n in range(1, 4)]
SEARCH = "https://fixture.p-cdn.com/search.png"
PHOTO = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")


def eventually(assertion, wait):
    for _ in range(40):
        if assertion():
            return
        wait(60)
    assert assertion()


def phone(mode, home):
    from PySide6.QtCore import QCoreApplication, QEvent, QEventLoop, QStandardPaths, QTimer
    from PySide6.QtQml import QQmlEngine, QQmlExpression
    from PySide6.QtGui import QGuiApplication

    sys.path.insert(0, str(home / "staged"))
    from main import create
    from native_pandora_rest import DirectPandora

    def wait(milliseconds):
        loop = QEventLoop()
        QTimer.singleShot(milliseconds, loop.quit)
        loop.exec()

    class PandoraFixture(DirectPandora):
        def restore(self):
            self.session = "fixture"
            return True

        def stations(self):
            self.station_images = {f"ST:{i}": url for i, url in enumerate(URLS, 1)}
            return [(key, f"Station {i}") for i, key in enumerate(self.station_images, 1)]

    def location(kind):
        return str(home / ("os-cache" if kind == QStandardPaths.CacheLocation else "data"))

    app = QGuiApplication([])
    with patch("main.QStandardPaths.writableLocation", side_effect=location), \
            patch("tasks.DirectPandora", PandoraFixture), patch("tasks.vault", return_value=None), \
            patch("main.AppleMedia"), patch("station_art_cache.build_opener") as opener:
        opener.return_value.open.side_effect = (
            (lambda *args, **kwargs: io.BytesIO(PHOTO)) if mode == "seed"
            else AssertionError("No HTTP fetch is necessary on warm startup")
        )
        engine, host = create(app, mobile=True)
        root, = engine.rootObjects()
        context = QQmlEngine.contextForObject(root)

        def js(code):
            expr = QQmlExpression(context, root, code)
            value = expr.evaluate()[0]
            if expr.hasError():
                raise AssertionError(expr.error().toString())
            return value

        # Decoding alone can pass even when a GPU layer hides the cover.
        def all_local_covers(size):
            return js("""(function() {
              const ready = new Set()
              function walk(item) {
                const source = String(item.source)
                if (item.visible && source.startsWith("file:") && source.endsWith(".station-image")
                    && item.status === 1 && item.sourceSize.width === SIZE
                    && (SIZE !== 500 || item.parent.directPhoto)) ready.add(source)
                for (const child of Array.from(item.children)) walk(child)
              }
              walk(phone.contentItem)
              return ready.size === 3
            })()""".replace("SIZE", str(size)))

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
            return all(grid.pixelColor(round(x * scale), round(y * scale)).name() == "#ff00ff"
                       for x, y in points)

        try:
            js("service.updater.automaticChecks = false")
            eventually(lambda: js('showCards && page === "stations"') and all_local_covers(500), wait)
            eventually(all_cards_painted, wait)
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
                opener.assert_not_called()
        finally:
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
        {"phone": phone, "tv": tv}[platform](mode, Path(directory))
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
        run("tv", "seed")
        run("tv", "warm")


if __name__ == "__main__":
    main()
