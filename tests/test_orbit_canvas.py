"""Exercise the Qt software fallback used when GPU rendering is unavailable."""
import importlib.util
import os
from pathlib import Path
import unittest


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires the portable Qt runtime")
class OrbitCanvasTest(unittest.TestCase):
    def test_paused_scene_redraws_when_fullscreen_or_palette_changes(self):
        from PySide6.QtCore import QUrl
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtQuick import QQuickItem, QQuickWindow, QSGRendererInterface
        from PySide6.QtTest import QTest

        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        app = QGuiApplication.instance() or QGuiApplication([])
        QQuickWindow.setGraphicsApi(QSGRendererInterface.GraphicsApi.Software)
        engine = QQmlEngine()
        component = QQmlComponent(engine)
        location = Path(__file__).resolve().parents[1] / "qml-1.1.1" / "OrbitCanvasFixture.qml"
        component.setData(b"""
            import QtQuick
            Window {
                id: window
                width: 640; height: 360; visible: true
                color: "black"
                property bool usePalette: false
                property bool large: false
                property real orbitSeconds: 0
                OrbitBands {
                    objectName: "fixtureOrbit"
                    anchors.fill: parent
                    elapsedOrbitSeconds: window.orbitSeconds
                    paletteTexture: null
                    envelope: AudioEnvelope {}
                    levels: []
                    tones: window.usePalette ? [Qt.rgba(0.44, 0.61, 0.91, 1)] : []
                    litTones: tones
                    fullscreen: window.large
                    moving: false
                }
            }
        """, QUrl.fromLocalFile(str(location)))
        window = component.create()
        self.assertIsNotNone(window, component.errorString())

        def capture_image():
            QTest.qWait(150)
            image = window.grabWindow()
            self.assertFalse(image.isNull())
            return image

        def capture():
            image = capture_image()
            return (image.width(), image.height(), bytes(image.constBits()))

        def planet_landmarks():
            image = capture_image()
            planet = window.findChild(QQuickItem, "fixtureOrbit")
            x, y = planet.property("originX"), planet.property("centerY")
            r = planet.property("planetRadius")
            # Top interior of the opaque globe; exclude the rim and the
            # spinning rings. Those would falsely prove the globe rolls.
            return image.copy(int(x-.22*r), int(y-.70*r), int(.44*r), int(.31*r))

        try:
            blank = capture()
            window.setProperty("usePalette", True)
            normal = capture()
            self.assertNotEqual(normal[2], blank[2], "paint Orbit with its palette")
            window.setProperty("large", True)
            full = capture()
            self.assertEqual(normal[:2], full[:2], "no Canvas resize to hide a missing repaint")
            self.assertNotEqual(normal[2], full[2], "repaint the paused scene at its fullscreen center")
            before = planet_landmarks()
            window.setProperty("orbitSeconds", 4.0)
            after = planet_landmarks()
            planet = window.findChild(QQuickItem, "fixtureOrbit")
            period = 72 if planet.property("appleSurface") else 48
            self.assertEqual(planet.property("globePeriod"), period)
            self.assertAlmostEqual(planet.property("globeTurns"), 4 / period)
            changes = sum(abs(before.pixelColor(x, y).lightness() - after.pixelColor(x, y).lightness()) >= 4
                          for y in range(before.height()) for x in range(before.width()))
            self.assertGreater(changes, 0.15 * before.width() * before.height(),
                               "actual textured landmarks must move inside the globe")
            window.setProperty("orbitSeconds", 0.0)
            returned = planet_landmarks()
            self.assertEqual(bytes(returned.constBits()), bytes(before.constBits()),
                             "resetting the simulated clock restores the same landmarks")
            window.setProperty("usePalette", False)
            self.assertEqual(capture(), blank, "clear the stale Orbit drawing when its palette is empty")
        finally:
            window.close()


if __name__ == "__main__":
    unittest.main()
