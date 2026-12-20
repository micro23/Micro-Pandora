"""Verify the independently packaged Android TV app follows the shared version."""
import json
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET


class PlatformVersionTest(unittest.TestCase):
    def test_tv_follows_manifest(self):
        root = Path(__file__).resolve().parents[1]
        version = json.loads((root / "manifest.json").read_text())["version"]
        major, minor, patch = map(int, version.split("."))
        tv = ET.parse(root / "portable/tv/AndroidManifest.xml").getroot()
        android = "{http://schemas.android.com/apk/res/android}"
        self.assertEqual(tv.get(android + "versionName"), version + "-tv")
        self.assertEqual(int(tv.get(android + "versionCode")),
                         major * 1000000 + minor * 10000 + patch * 100)
