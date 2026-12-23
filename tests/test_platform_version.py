"""Verify independent desktop and Android TV version metadata."""
import json
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


class PlatformVersionTest(unittest.TestCase):
    def test_desktop_and_tv_versions_are_valid_independently(self):
        root = Path(__file__).resolve().parents[1]
        desktop_version = json.loads((root / "manifest.json").read_text())["version"]
        self.assertRegex(desktop_version, r"^(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})$")
        tv = ET.parse(root / "portable/tv/AndroidManifest.xml").getroot()
        android = "{http://schemas.android.com/apk/res/android}"
        name = tv.get(android + "versionName")
        # The TV feed uses its own monotonic versionCode, not the desktop tag.
        match = re.fullmatch(r"([1-9][0-9]{0,2})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)-tv", name or "")
        self.assertIsNotNone(match, "TV versionName is unsupported by the TV update feed")
        major, minor, patch = map(int, match.groups())
        self.assertEqual(int(tv.get(android + "versionCode")),
                         major * 1000000 + minor * 10000 + patch * 100)
