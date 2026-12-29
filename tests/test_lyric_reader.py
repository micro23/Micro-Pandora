"""Exercise the standalone lyric reader with synthetic times and long wrapped text."""
import importlib.util
import os
from pathlib import Path
import unittest


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires the portable Qt runtime")
class LyricReaderTests(unittest.TestCase):
    def test_follow_freeze_reset_and_live_mode(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtCore import QUrl, QMetaObject
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtTest import QTest
        from PySide6.QtQuick import QQuickWindow
        app = QGuiApplication.instance() or QGuiApplication([])
        window = QQuickWindow()
        engine = QQmlEngine()
        component = QQmlComponent(engine, QUrl.fromLocalFile(str(
            Path(__file__).resolve().parents[1] / "qml-1.1.1/LyricReader.qml")))
        self.assertFalse(component.isError(), component.errorString())
        rows = [{"time": i / 10, "text": ("Verse " * 24 if i == 3 else "Line ") + str(i)} for i in range(60)]
        view = component.createWithInitialProperties(dict(width=214, height=230,
            position=0.0, live=False, playing=False, model=rows, ink="white", accent="cyan"))
        self.assertIsNotNone(view, component.errorString())
        view.setParentItem(window.contentItem())
        window.show()
        QTest.qWait(40)
        for position, phrase in [(0.29, 2), (0.3, 3), (0.405, 4), (2.95, 29), (0.1, 1)]:
            view.setProperty("position", position)
            self.assertEqual(view.property("phrase"), phrase)
        view.setProperty("following", False)
        view.setProperty("position", 4.6)
        QTest.qWait(40)
        self.assertFalse(view.property("following"))
        self.assertTrue(QMetaObject.invokeMethod(view, "resume"))
        QTest.qWait(30)
        self.assertGreater(view.property("contentY"), 0)
        view.setProperty("playing", True)
        QTest.qWait(380)
        self.assertLessEqual(view.property("elapsed"), .25)
        view.setProperty("playing", False)
        self.assertEqual(view.property("elapsed"), 0)
        view.setProperty("live", True)
        self.assertEqual(view.property("phrase"), -1)
        view.setProperty("model", [])
        self.assertEqual(view.property("count"), 0)
        window.close()
        view.setParentItem(None)
        view.deleteLater()
