"""Offline visualizer checks on the shared Qt components."""
import importlib.util
import os
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires the portable Qt runtime")
class VisualizerQualityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQuick import QQuickWindow, QSGRendererInterface

        cls.app = QGuiApplication.instance() or QGuiApplication([])
        if QQuickWindow.sceneGraphBackend() != "software":
            QQuickWindow.setGraphicsApi(QSGRendererInterface.GraphicsApi.Software)

    def fixture(self, qml):
        from PySide6.QtCore import QUrl
        from PySide6.QtQml import QQmlComponent, QQmlEngine

        self.engine = QQmlEngine()
        self.addCleanup(self.engine.deleteLater)
        self.engine.addImportPath(str(ROOT / "portable/imports"))
        self.component = QQmlComponent(self.engine)
        url = QUrl.fromLocalFile(str(ROOT / "qml-1.1.1/QualityFixture.qml"))
        self.component.setData(b'import QtQuick\nimport "Api.js" as Api\n' + qml, url)
        item = self.component.create()
        self.assertIsNotNone(item, self.component.errorString())
        self.addCleanup(item.deleteLater)
        return item

    def test_blur_matches_edge_clamped_triangle(self):
        fixture = self.fixture(b"""
            QtObject {
                function error(n, radius) {
                    const samples = Array.from({length:n}, (_, i) =>
                        Qt.rgba(i % 3 / 2, i / n, i === 0 || i === n-1 ? 1 : 0, 1))
                    const result = Api.diffuseSamples(samples, radius)
                    const reach = Math.max(1, Math.round(n * radius))
                    let error = 0
                    for (let i = 0; i < n; ++i) {
                        for (const key of ["r", "g", "b"]) {
                            let sum = 0
                            for (let j = -reach; j <= reach; ++j) {
                                const c = samples[Math.max(0, Math.min(i + j, n - 1))]
                                sum += c[key] * (reach + 1 - Math.abs(j))
                            }
                            const expected = sum / Math.pow(reach + 1, 2)
                            error = Math.max(error, Math.abs(expected - result[i][key]))
                        }
                    }
                    return error
                }
            }
        """)
        for n, radius in [(1, .16), (2, .28), (129, .16), (512, .28)]:
            with self.subTest(samples=n):
                self.assertLess(fixture.error(n, radius), 1 / 65535)

    def test_mirror_paints_after_band_or_geometry_change(self):
        from PySide6.QtGui import QVector4D
        from PySide6.QtTest import QTest

        window = self.fixture(b"""
            Window {
                width: 640; height: 320; visible: true
                color: "#111111"
                property alias center: ribbon.protectedCenterX
                property alias treble: ribbon.bands3
                MirrorRibbon {
                    id: ribbon
                    anchors.fill: parent
                    playing: true
                    tones: [Qt.color("#4eb7ff"), Qt.color("#f19236")]
                    centerHeight: 145
                    heightLimit: x => x > protectedCenterX ? 210 : 85
                    paletteTexture: null
                }
            }
        """)
        self.addCleanup(window.close)

        def capture():
            QTest.qWait(120)
            image = window.grabWindow()
            self.assertFalse(image.isNull())
            return bytes(image.constBits())

        quiet = capture()
        window.setProperty("treble", QVector4D(.25, .9, .5, .75))
        hit = capture()
        self.assertNotEqual(hit, quiet)
        window.setProperty("center", 620)
        self.assertNotEqual(capture(), hit)
        window.setProperty("center", 320)
        self.assertEqual(capture(), hit)

    def test_monochrome_cover_keeps_distinct_prism_rays(self):
        prism = self.fixture(b"""
            PrismVisualizer {
                width: 640; height: 200
                envelope: AudioEnvelope {}
                coverTones: Array(8).fill(Qt.color("#888888"))
            }
        """)
        colors = [ray.property("tint").name() for ray in prism.childItems()
                  if ray.objectName().startswith("prismRay")]
        self.assertEqual(len(set(colors)), 8)


if __name__ == "__main__":
    unittest.main()
