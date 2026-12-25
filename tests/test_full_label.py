"""Full credits in bounded player surfaces, including a reduced-motion fallback."""
import importlib.util
import os
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "needs the portable Qt runtime")
class FullLabelTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def setUp(self):
        from PySide6.QtCore import QUrl
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtQuick import QQuickItem

        self.engine = QQmlEngine()
        self.addCleanup(self.engine.deleteLater)
        self.engine.addImportPath(str(ROOT / "portable/imports"))
        self.component = QQmlComponent(self.engine)
        self.component.setData(b"""
            import QtQuick
            FullLabel { width: 400; staticLines: 3; font.pixelSize: 14 }
        """, QUrl.fromLocalFile(str(ROOT / "qml-1.1.1/CreditFixture.qml")))
        self.label = self.component.create()
        self.assertIsInstance(self.label, QQuickItem, self.component.errorString())
        self.addCleanup(self.label.deleteLater)

    def test_wrap_before_scrolling(self):
        credit = "Noah Rinker\nBurning Daylight - EP"
        self.label.setProperty("text", credit)
        self.label.setWidth(122)
        self.assertFalse(self.label.property("overflow"))
        self.assertGreater(self.label.height(), 28)
        self.assertEqual(self.label.property("text"), credit)

    def test_long_unbroken_name_and_new_track(self):
        label = self.label
        label.setProperty("autoScroll", False)
        label.setWidth(90)
        name = "A" * 120
        label.setProperty("text", name)
        self.assertTrue(label.property("overflow"))
        self.assertTrue(label.property("interactive"))
        self.assertGreater(label.property("distance"), 300)
        self.assertEqual(label.property("text"), name)
        label.setProperty("contentX", label.property("distance"))
        label.setProperty("text", "New song")
        self.assertFalse(label.property("overflow"))
        self.assertEqual(label.property("contentX"), 0)

    def test_auto_scroll_stops_when_credit_fits(self):
        label = self.label
        label.setProperty("text", "Full artist credit and album subtitle " * 5)
        label.setWidth(120)
        self.assertTrue(label.property("overflow"))
        label.setWidth(label.implicitWidth() + 1)
        self.assertFalse(label.property("overflow"))
        self.assertEqual(label.property("contentX"), 0)
