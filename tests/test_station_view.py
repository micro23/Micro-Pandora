"""A live library update must not throw away scrolled or cached stations."""
import importlib.util
import os
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires portable Qt runtime")
class StationViewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def setUp(self):
        from PySide6.QtCore import QUrl
        from PySide6.QtQml import QQmlComponent, QQmlEngine, QQmlAbstractUrlInterceptor
        from PySide6.QtQuick import QQuickWindow

        class Offline(QQmlAbstractUrlInterceptor):
            def intercept(self, url, kind):
                if url.scheme() == "https":
                    self.requests.append(url)
                    return QUrl()
                return url

        self.net = Offline()
        self.net.requests = []
        self.engine = QQmlEngine()
        self.engine.addImportPath(str(ROOT / "portable/imports"))
        self.component = QQmlComponent(self.engine)
        self.component.setData(b"""
            import QtQuick
            Window {
                id: window
                width: 700; height: 500; visible: true
                property var rows: []
                property string cacheFile: ""
                property string suffix: ""
                property string picked: ""
                QtObject {
                    id: library
                    property bool tv: false
                    property int stationCursor: 0
                    property string stationFilter: ""
                    property var filteredStations: window.rows
                    property color surface: "#222"
                    property color selectionAccent: "#afc"
                    property color foreground: "white"
                    property color muted: "#aaa"
                    property string displayFamily: "Helvetica"
                    function playStation(path) { window.picked = path }
                    property QtObject service: QtObject {
                        property var pinnedStations: []
                        property bool creatingStation: false
                        property bool hasMedia: false
                        property string pendingStationPick: ""
                        function isPinned(path) { return false }
                        function setStationOrder(paths) {}
                        function savedStationCover(url, tile) {
                            return url && url.endsWith(window.suffix) ? window.cacheFile : ""
                        }
                    }
                }
                StationDeck { id: deck; panel: library; anchors.fill: parent }
                StationList {
                    id: list
                    width: 200; height: 120
                    service: library.service
                    rows: window.rows
                    reuseItems: true
                    delegate: StationTile {
                        required property var station
                        height: 32; width: 200
                        stationRow: true
                        rowTitle: station.name
                        thumbnail: station.thumbnail
                        stationKey: station.path
                        cachedThumbnail: library.service.savedStationCover(thumbnail, true)
                    }
                }
                function publish(n, suffix, rename) {
                    window.suffix = suffix
                    rows = Array.from({length: n}, (_, i) => ({
                        path: "ST:" + i,
                        name: (rename ? "New " : "Station ") + i,
                        thumbnail: !window.cacheFile || (rename && i === 1) ? "" :
                            "https://fixture.p-cdn.com/cover.png?Expires=" + suffix
                    }))
                    deck.forceLayout()
                }
            }
        """, QUrl.fromLocalFile(str(ROOT / "qml-1.1.1/StationViewFixture.qml")))
        self.window = self.component.create()
        self.engine.addUrlInterceptor(self.net)
        self.assertIsInstance(self.window, QQuickWindow, self.component.errorString())

    def tearDown(self):
        from PySide6.QtCore import QEvent
        self.window.close()
        self.window.deleteLater()
        self.engine.removeUrlInterceptor(self.net)
        self.engine.deleteLater()
        self.app.sendPostedEvents(None, QEvent.DeferredDelete)

    @staticmethod
    def wait(ms):
        from PySide6.QtCore import QEventLoop, QTimer
        loop = QEventLoop()
        QTimer.singleShot(ms, loop.quit)
        loop.exec()

    def js(self, expression):
        from PySide6.QtQml import QQmlExpression
        expr = QQmlExpression(self.engine.contextForObject(self.window), self.window, expression)
        result = expr.evaluate()[0]
        self.assertFalse(expr.hasError(), expr.error().toString())
        return result

    def test_desktop_card_clicks(self):
        from PySide6.QtCore import QPointF, Qt
        from PySide6.QtTest import QTest

        self.js("list.visible = false")
        self.window.publish(8, "first", False)
        self.wait(60)
        card = self.js("deck.itemAtIndex(0).cardItem")
        for x, y in ((0.5, 0.4), (0.5, 0.9), (0.04, 0.5)):
            self.window.setProperty("picked", "")
            point = card.mapToScene(QPointF(card.width() * x, card.height() * y)).toPoint()
            QTest.mouseClick(self.window, Qt.LeftButton, Qt.NoModifier, point)
            self.assertEqual(self.window.property("picked"), "ST:0")

    def test_thousand_row_recycling_and_immediate_selection(self):
        from PySide6.QtCore import QPointF, Qt
        from PySide6.QtTest import QTest

        self.js("deck.touchLayout = true; list.visible = false")
        self.window.publish(1000, "first", False)
        self.wait(50)
        for index in (999, 503, 9, 872):
            self.js(f"deck.positionViewAtIndex({index}, GridView.Center); deck.forceLayout()")
            self.wait(60)
            card = self.js(f"deck.itemAtIndex({index}).cardItem")
            self.assertIsNotNone(card)
            self.assertEqual(self.js(f"deck.itemAtIndex({index}).station.path"), f"ST:{index}")
            point = card.mapToScene(QPointF(card.width() / 2, card.height() / 2)).toPoint()
            self.assertTrue(self.window.contentItem().contains(point))
            QTest.mouseClick(self.window, Qt.LeftButton, Qt.NoModifier, point)
            self.wait(30)
            self.assertEqual(self.window.property("picked"), f"ST:{index}")
        self.window.publish(1000, "refresh", True)
        self.wait(50)
        self.assertEqual(self.js("deck.itemAtIndex(872).name"), "New 872")
        self.window.publish(0, "", False)
        self.wait(30)
        self.assertEqual(self.js("deck.count + list.count"), 0)
        self.assertFalse(self.net.requests)

    def test_rename_next_page_and_clear(self):
        self.window.publish(50, "first", False)
        self.wait(50)
        self.js("deck.contentY = deck.originY + deck.cellHeight * 3")
        self.wait(50)
        pos = self.js("deck.contentY - deck.originY")
        self.assertGreater(pos, 0)
        card = self.js("deck.itemAtIndex(12)")
        self.assertIsNotNone(card)
        self.window.publish(90, "live", True)
        self.wait(50)
        self.assertEqual(self.js("deck.count"), 90)
        self.assertEqual(self.js("list.count"), 90)
        self.assertEqual(self.js("deck.contentY - deck.originY"), pos)
        self.assertIs(self.js("deck.itemAtIndex(12)"), card)
        self.assertEqual(self.js("deck.itemAtIndex(12).name"), "New 12")
        self.assertEqual(self.js("list.model.get(12).station.name"), "New 12")
        self.window.publish(0, "", False)
        self.wait(20)
        self.assertEqual(self.js("deck.count + list.count"), 0)

    @unittest.skipUnless(os.environ.get("MICRO_PANDORA_TEST_COVER"), "provide real square album art")
    def test_rotating_source_keeps_local_texture(self):
        from PySide6.QtTest import QSignalSpy
        with TemporaryDirectory() as directory:
            path = Path(directory) / ("a" * 64 + ".station-image")
            shutil.copyfile(os.environ["MICRO_PANDORA_TEST_COVER"], path)
            self.window.setProperty("cacheFile", path.as_uri())
            self.window.publish(50, "first", False)
            self.wait(100)
            self.js("deck.contentY = deck.originY + deck.cellHeight * 3;"
                    "list.contentY = list.originY + 768")
            self.wait(100)
            photo = self.js('deck.itemAtIndex(12).cardItem.children.find('
                            'x => x.decodeSize !== undefined).children.find(x => x.sourceSize !== undefined)')
            self.assertIsNotNone(photo)
            self.assertEqual(photo.property("source").toLocalFile(), str(path))
            list_photo = self.js("list.itemAtIndex(24).children.find(x => x.decodeSize !== undefined)"
                                 ".children.find(x => x.sourceSize !== undefined)")
            self.assertEqual(list_photo.property("source").toLocalFile(), str(path))
            changes = QSignalSpy(photo.sourceChanged)
            list_changes = QSignalSpy(list_photo.sourceChanged)
            self.window.publish(50, "renewed", True)
            self.wait(50)
            self.assertEqual(changes.count(), 0)
            self.assertEqual(photo.property("source").toLocalFile(), str(path))
            self.assertEqual(self.js("list.model.get(1).station.thumbnail"), "")
            self.assertTrue(self.js("deck.itemAtIndex(12).station.thumbnail.endsWith('renewed')"))
            self.assertEqual(self.net.requests, [])
            self.assertEqual(list_changes.count(), 0)
