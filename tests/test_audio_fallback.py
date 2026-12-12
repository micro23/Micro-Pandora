"""Run visualizer helpers with only Python and a synthetic audio source on PATH."""

import math
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest


RUNNER = Path(__file__).resolve().parents[1] / "helpers" / "cava-run"


class PortableAudioTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.bin = Path(folder.name)
        (self.bin / "python3").symlink_to(sys.executable)
        self.env = dict(os.environ, PATH=folder.name)

    def command(self, *args, check=True):
        return subprocess.run([RUNNER, *args], env=self.env, capture_output=True,
                              text=True, timeout=10, check=check)

    def test_no_pactl_keeps_native_capture_isolated(self):
        self.assertEqual(self.command("--playback-route").stdout.strip(), "auto")
        native = self.command("--stream-monitor", "Micro-Pandora " + "a" * 32, check=False)
        self.assertNotEqual(native.returncode, 0)
        self.assertEqual(native.stdout, "")

    def test_route_without_jq(self):
        pactl = self.bin / "pactl"
        pactl.write_text("""#!/usr/bin/env python3
import sys
if sys.argv[-1] == "sink-inputs":
    print('[{"sink":3,"index":0,"properties":{"application.name":"Pithos"}}]')
else:
    print('[{"index":3,"name":"headphones"}]')
""")
        pactl.chmod(0o755)
        self.assertEqual(self.command("--playback-route").stdout.strip(), "headphones.monitor")
        (self.bin / "parec").symlink_to(sys.executable)
        self.assertEqual(self.command("--playback-route").stdout.strip(), "headphones.monitor 0")

    def test_pcm_without_ffmpeg(self):
        # Stereo channels are opposite in phase. A mono downmix loses both tones.
        pcm = bytearray(2048 * 4)
        for frequency in (125, 6000):
            for i in range(2048):
                sample = round(8192 * math.sin(math.tau * frequency * i / 32000))
                pcm.extend(struct.pack("<hh", sample, -sample))
        pcm.extend(b"partial")
        (self.bin / "audio").write_bytes(pcm)
        parec = self.bin / "parec"
        parec.write_text("""#!/usr/bin/env python3
from pathlib import Path
import sys
assert "--device=headphones.monitor" in sys.argv and "--monitor-stream=42" in sys.argv
sys.stdout.buffer.write(Path(__file__).with_name("audio").read_bytes())
""")
        parec.chmod(0o755)
        frames = self.command("--stream-source", "headphones.monitor", "42").stdout.splitlines()
        bands = [list(map(int, frame.split(";"))) for frame in frames]
        self.assertEqual(len(bands), 6)
        self.assertTrue(all(len(frame) == 56 and 0 <= min(frame) <= max(frame) <= 100 for frame in bands))
        self.assertEqual(bands[1], [0] * 56)
        self.assertGreater(max(bands[3][:20]), 30)
        self.assertLess(max(bands[3][40:]), 5)
        self.assertGreater(max(bands[5][40:]), 30)
        self.assertLess(max(bands[5][:20]), 5)

    def test_missing_recorder_reports_error_without_traceback(self):
        result = self.command("--source", "auto", check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("parec is missing", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
