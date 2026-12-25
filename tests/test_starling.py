"""Check what the Starling painter actually submits to the shared canvas."""
import importlib.util
import os
from pathlib import Path
import unittest


@unittest.skipUnless(importlib.util.find_spec("PySide6"), "requires the portable Qt runtime")
class StarlingTest(unittest.TestCase):
    def test_small_uniform_birds_stay_in_bounds_during_kicks(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtGui import QGuiApplication
        from PySide6.QtQml import QJSEngine

        self.app = QGuiApplication.instance() or QGuiApplication([])
        engine = QJSEngine()
        source = Path(__file__).resolve().parents[1] / "qml-1.1.1/Starling.js"
        result = engine.evaluate(source.read_text().removeprefix(".pragma library") + """
            const flock = {
                birds: makeFlock(760), width: 1440, wingspan: 18, turn: 1,
                bass: 1, air: 1, waveStrength: 1, oldWaveStrength: 1
            }
            let calls = 0
            const canvas = {
                setTransform(a, b, c, d, x, y) {
                    if (!(x >= 9 && x <= 1431 && y >= 9 && y <= 611))
                        throw Error("bird escaped the stage")
                    if (!(Math.abs(a*a + b*b - 1) < 1e-6 && Math.abs(c*c + d*d - 1) < 1e-6))
                        throw Error("bird transformed to another size")
                },
                drawImage(atlas, x, y, w, h, left, top, width, height) {
                    if (width !== 18 || height !== 18)
                        throw Error("bird changed size")
                    ++calls
                },
                resetTransform() {}
            }
            for (let i = 0; i < 60; ++i) {
                flock.elapsed = i * 0.23
                flock.travel = flock.elapsed * 0.73
                flock.wingPhase = flock.elapsed * 32
                flock.waveAge = (i % 10) / 20
                flock.oldWaveAge = flock.waveAge + 0.5
                paint(canvas, 1440, 620, flock)
            }
            const paused = JSON.stringify(flock.birds)
            paint(canvas, 1440, 620, flock)
            if (paused !== JSON.stringify(flock.birds))
                throw Error("paused redraw changed the flock")
            calls
        """, str(source))
        self.assertFalse(result.isError(), result.toString())
        self.assertEqual(result.toInt(), 61 * 760)
