"""Exercise the QML library exactly as the station browsers import it."""
import importlib.util
import os
from pathlib import Path
import unittest


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "needs the portable Qt runtime")
class FilterTests(unittest.TestCase):
    def test_search_rechecks_changes_and_returns_only_current_rows(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtCore import QUrl
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QQmlComponent, QQmlEngine

        self.app = QGuiApplication.instance() or QGuiApplication([])
        engine = QQmlEngine()
        component = QQmlComponent(engine)
        source = Path(__file__).resolve().parents[1] / "qml-1.1.1" / "SearchTest.qml"
        component.setData(b"""
            import QtQuick
            import "Api.js" as Api
            QtObject {
                function check() {
                    const keys = []
                    const rows = [{name: "Indie Caf\\u00e9"}, {name: "Night Jazz"}]
                    if (Api.filterStations(rows, "cafe indie", keys)[0] !== rows[0]) return "accent"
                    if (Api.filterStations(rows, "  ", keys) !== rows) return "empty"
                    rows[0].name = "Sunrise"
                    if (Api.filterStations(rows, "cafe", keys).length) return "rename"
                    rows.reverse()
                    if (Api.filterStations(rows, "jazz", keys)[0] !== rows[0]) return "reorder"
                    rows.splice(0, 1)
                    if (Api.filterStations(rows, "night", keys).length) return "delete"
                    const other = [{name: "Sunrise"}]
                    if (Api.filterStations(other, "sun", keys)[0] !== other[0]) return "listener"
                    other[0] = {name: "Sunrise"}
                    if (Api.filterStations(other, "sun", keys)[0] !== other[0]) return "replacement"
                    const live = [{name: "News", live: true, callSign: "ABCD",
                                  frequency: "96.1", location: "Chicago"}]
                    if (!Api.filterStations(live, "chicago 96.1 abcd", keys).length) return "live"
                    live[0].location = "Denver"
                    if (Api.filterStations(live, "chicago", keys).length) return "location"
                    Api.filterStations([], "clear", keys)
                    if (keys.length) return "retained rows"
                    const local = {path:"FM:news", name:"Alias", cachedThumbnail:"cached"}
                    const hit = {path:"FM:news", name:"Original", scope:"local", cachedThumbnail:"other"}
                    const all = [other[0], local]
                    if (Api.mergeStationResults(all, all, "", []) !== all) return "idle"
                    const merged = Api.mergeStationResults(all, all, "NEWS", [hit])
                    if (merged.length !== 2 || merged[0].name !== "Alias" || !merged[0].saved
                        || merged[0].cachedThumbnail !== "cached" || merged[0].scope !== "local"
                        || local.saved || hit.saved) return "merge"
                    const fresh = Api.mergeStationResults([], [], "news", [hit])
                    if (fresh[0].saved || fresh[0].name !== "Original") return "alias leak"
                    const saved = Api.stationDetail({path:"ST:1"}, true)
                    const radio = Api.stationDetail({live:true, location:"Chicago"}, true)
                    const found = Api.stationDetail({live:true, unsaved:true, saved:false, scope:"local"}, true)
                    if (!saved.includes("Pandora") || !radio.includes("Live radio")
                        || !radio.includes("Chicago") || !found.includes("Play or pin")) return "station kind"
                    return "ok"
                }
            }
        """, QUrl.fromLocalFile(str(source)))
        instance = component.create()
        self.assertIsNotNone(instance, component.errorString())
        self.assertEqual(instance.check(), "ok")
        del instance, component, engine

    def test_status_reports_only_categories_and_resets_per_listener(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtCore import QUrl
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QQmlComponent, QQmlEngine

        app = QGuiApplication.instance() or QGuiApplication([])
        engine = QQmlEngine()
        source = Path(__file__).resolve().parents[1] / "qml-1.1.1" / "ListeningState.qml"
        c = QQmlComponent(engine, QUrl.fromLocalFile(str(source)))
        self.assertTrue(c.isReady(), c.errorString())
        service={'connected':True,'personalActive':False,'status':{'libraryScope':'first'},'playing':False}
        settings={'localRegion':'','stationCollections':'{}','scheduledTheme':False}
        view=c.createWithInitialProperties({'service':service,'preferences':settings})
        def update(**state):
            view.setProperty('service',dict(service,**state))
            app.processEvents()
            return view.property('failures').toVariant()
        assert update(savedPlaybackRetry='PRIVATE')==['Station start failed']
        assert update(lastError='PRIVATE')==['Player action failed','Station start failed']
        assert update(radioError='PRIVATE')[0]=='Radio unavailable'
        for _ in range(6):
            update(savedPlaybackRetry='PRIVATE')
            history=update(lastError='PRIVATE')
        assert len(history)==4 and 'PRIVATE' not in str(history)
        for i in range(64):
            view.frame(1/64)
        assert '64 fps' in view.property('lastFrameRate')
        assert "0 over 34 ms" in view.property("lastFrameRate")
        for i in range(5):
            view.frame(0.25)
        assert "4 over 34 ms" in view.property("lastFrameRate")
        for flags, text in [({"busy": True}, "checking"), ({"installing": True}, "installing"),
                            ({"latestVersion": "1"}, "up to date"), ({"failed": True}, "failed"),
                            ({"iosManualUpdates": True}, "manual"), ({"updateAvailable": True}, "available")]:
            update(updater=dict(flags, message="PRIVATE"))
            label = view.property("updateStatus")
            self.assertIn(text, label)
            self.assertNotIn("PRIVATE", label)
        update(status={"status": "Playing", "liveRejoining": True})
        self.assertEqual(view.property("playbackState"), "Reconnecting")
        assert update(connected=False)==[] and view.property('lastFrameRate')==''
        del view, c, engine

    def test_pending_batch_belongs_to_one_listener(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtCore import QUrl
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QQmlComponent, QQmlEngine

        app = QGuiApplication.instance() or QGuiApplication([])
        engine = QQmlEngine()
        component = QQmlComponent(engine)
        source = Path(__file__).resolve().parents[1] / "qml-1.1.1" / "EditTest.qml"
        component.setData(b"""
            import QtQuick
            StationEditState {
                owner: "a"
                function exercise() {
                    const one = {path: "1"}, two = {path: "2"}, three = {path: "3"}
                    toggle(one)
                    toggle(two)
                    toggle(three)
                    begin(two, true, true)
                    if (acknowledge()?.path !== "1" || checkedRows.length !== 2) return "wrong station"
                    owner = "b"
                    if (acknowledge() || target || pending.length || checkedRows.length) return "old owner"
                    toggle(one)
                    begin(one, false, false)
                    cancel()
                    if (acknowledge() || target || pending.length || checkedRows.length !== 1) return "cancel"
                    return "ok"
                }
            }
        """, QUrl.fromLocalFile(str(source)))
        instance = component.create()
        self.assertIsNotNone(instance, component.errorString())
        self.assertEqual(instance.exercise(), "ok")
        del instance, component, engine
