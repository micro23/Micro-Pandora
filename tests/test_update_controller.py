"""Exercise the QML poller with local settings and an inert task backend."""
import importlib.util
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires portable Qt runtime")
class UpdateControllerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def setUp(self):
        from PySide6.QtCore import QUrl, QObject, Property, Slot
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtQuick import QQuickItem

        temp = Path(self.enterContext(TemporaryDirectory()))
        module = temp / "MicroPandora/Platform"
        module.mkdir(parents=True)
        (module / "qmldir").write_text("module MicroPandora.Platform\nPortableTask 1.0 PortableTask.qml\n")
        (module / "PortableTask.qml").write_text("""
            import QtQml
            QtObject {
                objectName: "testTask"
                property bool active: false
                property int requests: 0
                signal started()
                signal line(string line)
                signal finished(int code, string out, string err)
                function start(command, input) { ++requests; started() }
                function cancel() {}
            }
        """)

        class Platform(QObject):
            stateDirectory = Property(str, lambda self: temp.as_posix(), constant=True)
            nativeLinuxUpdateAvailable = Property(bool, lambda self: True, constant=True)

            @Slot(str, str)
            def notify(self, title, message):
                pass

        self.platform = Platform()
        self.engine = QQmlEngine()
        self.engine.rootContext().setContextProperty("AppPlatform", self.platform)
        self.engine.addImportPath(str(ROOT / "portable/imports"))
        self.engine.addImportPath(str(temp))
        self.component = QQmlComponent(self.engine, QUrl.fromLocalFile(str(ROOT / "qml-1.1.1/UpdateController.qml")))
        self.controller = self.component.createWithInitialProperties({"currentVersion": "1.4.61"})
        self.assertIsInstance(self.controller, QQuickItem, self.component.errorString())
        self.task = self.controller.findChild(QObject, "testTask")

    def tearDown(self):
        from PySide6.QtCore import QEvent
        self.controller.deleteLater()
        self.engine.deleteLater()
        self.app.sendPostedEvents(None, QEvent.DeferredDelete)

    def test_failure_retry_wake_and_manual_join(self):
        from PySide6.QtTest import QSignalSpy, QTest
        ui = self.controller
        result = QSignalSpy(ui.manualResult)
        self.assertGreater(ui.property("nextCheckAt"), time.time() * 1000)
        ui.schedule(1)
        QTest.qWait(80)
        self.assertTrue(ui.property("busy"))
        ui.check(True)
        self.assertEqual(self.task.property("requests"), 1)
        self.task.finished.emit(0, "1.4.62", "")
        self.assertTrue(ui.property("updateAvailable"))
        self.assertEqual(result.count(), 1)
        for i, minutes in enumerate((5, 15, 45, 120, 120)):
            ui.setProperty("nextCheckAt", 1)
            ui.checkIfDue()
            ui.checkIfDue()
            self.app.processEvents()
            self.assertEqual(self.task.property("requests"), i + 2)
            self.task.finished.emit(1, "", "Offline")
            self.assertFalse(ui.property("updateAvailable"))
            self.assertEqual(ui.property("retryMinutes"), minutes)
            self.assertAlmostEqual(ui.property("nextCheckAt"), time.time() * 1000 + minutes * 60000, delta=1000)
        ui.check(False)
        self.app.processEvents()
        self.task.finished.emit(0, "1.4.62", "")
        self.assertEqual(ui.property("retryMinutes"), 0)
        self.assertAlmostEqual(ui.property("nextCheckAt"), time.time() * 1000 + 43200000, delta=1000)
        self.assertEqual(result.count(), 1)

    def test_disabled_checks_and_malformed_output(self):
        ui = self.controller
        ui.setProperty("automaticChecks", False)
        self.assertEqual(ui.property("nextCheckAt"), 0)
        ui.checkIfDue()
        ui.check(True)
        self.app.processEvents()
        self.task.finished.emit(0, "not a release", "")
        self.assertTrue(ui.property("failed"))
        self.assertFalse(ui.property("updateAvailable"))
        self.assertEqual(ui.property("nextCheckAt"), 0)
        self.assertEqual(self.task.property("requests"), 1)

    def test_failed_install_is_never_retried(self):
        ui = self.controller
        ui.check(True)
        self.app.processEvents()
        self.task.finished.emit(0, "1.4.62", "")
        ui.install()
        self.app.processEvents()
        self.assertTrue(ui.property("installing"))
        self.task.finished.emit(1, "", "Install declined")
        self.assertTrue(ui.property("failed"))
        self.assertEqual(ui.property("retryMinutes"), 0)
        self.assertAlmostEqual(ui.property("nextCheckAt"), time.time() * 1000 + 43200000, delta=1000)
