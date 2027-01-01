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

    def test_effect_releases_on_hide_or_interrupted_fade(self):
        from PySide6.QtQuick import QQuickWindow
        from PySide6.QtTest import QTest

        window = QQuickWindow()
        self.addCleanup(window.close)
        window.resize(100, 100)
        window.show()
        loader = self.fixture(b"""EffectLoader {
            selected: true
            fadeMs: 0
            sourceComponent: Item {}
        }""")
        loader.setParentItem(window.contentItem())
        self.assertTrue(loader.property("active"))
        loader.setProperty("visible", False)
        self.assertFalse(loader.property("active"))
        loader.setProperty("visible", True)
        loader.setProperty("fadeMs", 300)
        QTest.qWait(25)  # Complete deferred Behavior initialization.
        self.assertTrue(loader.property("active"))
        self.assertEqual(loader.property("opacity"), 1)
        loader.setProperty("selected", False)
        self.assertTrue(loader.property("active"))
        loader.setProperty("fadeMs", 0)
        self.assertFalse(loader.property("active"))
        loader.setProperty("selected", True)
        loader.setProperty("selected", False)
        QTest.qWait(20)
        self.assertFalse(loader.property("active"))

    def test_software_render_budget(self):
        probe = self.fixture(b"""QtObject {
            function scale(software: bool, w: int, h: int): real {
                return Api.visualizerCanvasScale(software, w, h)
            }
        }""")
        for width, height in [(0, 0), (320, 568), (1920, 1080), (2160, 3840), (7680, 4320)]:
            self.assertEqual(probe.scale(False, width, height), 1)
            scale = probe.scale(True, width, height)
            self.assertGreaterEqual(scale, 1)
            area = width * height
            self.assertAlmostEqual(area / scale ** 2, min(area, 1920 * 1080))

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

    def test_stage_ink_keeps_navy_and_neutrals_visible(self):
        fixture = self.fixture(b"""
            QtObject {
                function edge(value, background) {
                    return Api.stageInk(Qt.color(value), Api.luma(Qt.color(background)))
                }
                function contrast(value, background) {
                    const l = Api.luma(edge(value, background))
                    const b = Api.luma(Qt.color(background))
                    return (Math.max(l, b) + .05) / (Math.min(l, b) + .05)
                }
            }
        """)
        for foreground, background in [("#071733", "#09121e"), ("#000000", "#111111"),
                                       ("#0000ff", "#010101"), ("#fffffb", "#fafafa")]:
            with self.subTest(foreground=foreground):
                self.assertGreaterEqual(fixture.contrast(foreground, background), 4.48)
        navy = fixture.edge("#071733", "#09121e")
        self.assertGreater(navy.blue() - navy.red(), 130)
        gray = fixture.edge("#151515", "#000000")
        self.assertEqual(gray.red(), gray.green())
        self.assertEqual(gray.blue(), gray.green())

    def test_album_lighting_follows_cover_changes(self):
        sky = self.fixture(b"""
            StageAtmosphere {
                baseColor: "black"
                primary: "white"
                secondary: "blue"
                immersive: true
                mode: 4
                readonly property color keyLight: Api.albumLight(lamps.key, .52)
                readonly property color fillLight: Api.albumLight(lamps.fill, .75)
            }
        """)
        neutral = sky.property("keyLight")
        self.assertEqual(neutral.red(), neutral.blue())
        sky.setProperty("swatches", [{"color": "#070707", "weight": .96},
                                     {"color": "#10bf44", "weight": .04}])
        key = sky.property("keyLight")
        self.assertGreater(key.green() - key.red(), 120)
        self.assertAlmostEqual(key.hslHue(), sky.property("fillLight").hslHue(), places=3)
        sky.setProperty("mode", 6)
        sky.setProperty("swatches", [{"color": "#bc1911", "weight": .60},
                                     {"color": "#d99511", "weight": .40}])
        key, fill = sky.property("keyLight"), sky.property("fillLight")
        self.assertGreater(key.red() - key.blue(), 120)
        self.assertGreater(fill.green() - fill.blue(), 70)
        sky.setProperty("swatches", [{"color": "#353535", "weight": 1},
                                     {"color": "#0099ff", "weight": 0}])
        for name in ["keyLight", "fillLight"]:
            light = sky.property(name)
            self.assertEqual(light.red(), light.blue())
            self.assertEqual(light.green(), light.blue())

    def test_only_mirror_needs_fine_bands(self):
        envelope = self.fixture(b"""
            AudioEnvelope {
                active: true
                fineEnabled: false
                function hit() {
                    const levels = Array(56).fill(0)
                    levels[55] = 1
                    updateBands(levels)
                    return upperBands.w > 0 && bands3.w === 0
                }
                function switchToMirror() {
                    const levels = Array(56).fill(0)
                    levels[55] = 1
                    fineEnabled = true
                    updateFine(levels)
                    return bands3.w > 0 && bands0.x === 0
                }
                function clearBands() {
                    fineEnabled = false
                    reset()
                    return upperBands.w === 0 && bands3.w === 0
                }
            }
        """)
        self.assertTrue(envelope.hit())
        self.assertTrue(envelope.switchToMirror())
        self.assertTrue(envelope.clearBands())

    def test_hidden_stage_defers_cover_paint_until_shown(self):
        from PySide6.QtTest import QSignalSpy, QTest

        window = self.fixture(b"""
            Window {
                width: 910; height: 660; visible: true
                property alias showing: page.visible
                Item {
                    id: page
                    anchors.fill: parent
                    StageAtmosphere {
                        anchors.fill: parent
                        baseColor: "#101217"
                        primary: "#ff3399"
                        secondary: "#3355ee"
                    }
                }
            }
        """)
        self.addCleanup(window.close)
        page, = window.contentItem().childItems()
        stage, = page.childItems()
        painted = QSignalSpy(stage.painted)
        self.assertTrue(painted.wait(5000))
        window.setProperty("showing", False)
        QTest.qWait(80)  # Drain any previously queued visible frame.
        hidden = painted.count()
        stage.setProperty("baseColor", "#e1d4cd")
        stage.setProperty("artworkVisible", True)
        QTest.qWait(350)
        self.assertEqual(painted.count(), hidden)
        window.setProperty("showing", True)
        self.assertTrue(painted.wait(5000))
        self.assertEqual(stage.property("lighting"), 0)

    def test_mirror_paints_after_band_or_geometry_change(self):
        from PySide6.QtGui import QVector4D
        from PySide6.QtTest import QSignalSpy, QTest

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
        # The offscreen buffer can still contain the previous window's pixels.
        # A nonuniform image alone cannot establish the initial quiet frame.
        ribbon, = window.contentItem().childItems()
        canvas = next(item for item in ribbon.childItems() if hasattr(item, "painted"))
        painted = QSignalSpy(canvas.painted)

        def capture():
            image = window.grabWindow()
            self.assertFalse(image.isNull())
            return bytes(image.constBits())

        def await_frame(previous=None):
            for _ in range(160):
                QTest.qWait(25)
                if not painted.count():
                    continue
                current = capture()
                if current != previous and current != current[:4] * (len(current) // 4):
                    return current
            self.fail("The Mirror canvas did not present its changed geometry")

        quiet = await_frame()
        window.setProperty("treble", QVector4D(.25, .9, .5, .75))
        hit = await_frame(quiet)
        window.setProperty("center", 620)
        moved = await_frame(hit)
        window.setProperty("center", 320)
        self.assertTrue(await_frame(moved) == hit, "Restoring the center changed the rendered ribbon")

    def test_prism_attacks_have_headroom_over_a_sustained_chord(self):
        prism = self.fixture(b"""
            PrismVisualizer {
                width: 800; height: 400; motionEnabled: true
                envelope: AudioEnvelope {
                    bass: 1; mid: 1; high: 1
                    lowerBands: Qt.vector4d(1,1,1,1)
                    upperBands: Qt.vector4d(1,1,1,1)
                }
            }
        """)
        rays = {ray.objectName(): ray for ray in prism.childItems() if ray.objectName().startswith("prismRay")}
        low, middle, high = (rays["prismRay" + str(i)] for i in (0, 4, 7))
        resting = low.property("fanRadius")
        mouth = middle.property("mouth")
        for ray, other in ((low, high), (high, low)):
            ray.setProperty("impulse", 1.)
            ray.setProperty("travel", .085)
            self.assertGreater(ray.property("fanRadius"), resting * 1.25)
            self.assertLessEqual(ray.property("fanRadius"), 400 * .355)
            self.assertEqual(other.property("fanRadius"), resting)
            ray.setProperty("travel", 1.)
            self.assertEqual(ray.property("fanRadius"), resting)
        middle.setProperty("impulse", 1.)
        middle.setProperty("travel", .085)
        self.assertGreater(middle.property("mouth"), mouth)
        prism.setProperty("motionEnabled", False)
        self.assertEqual(prism.property("impact"), 0.)
        self.assertEqual(middle.property("mouth"), mouth)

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
