import importlib.machinery
import importlib.util
import json
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("release_update", str(ROOT / "helpers/release-update"))
spec = importlib.util.spec_from_loader(loader.name, loader)
updater = importlib.util.module_from_spec(spec)
loader.exec_module(updater)


class ReleaseUpdateTests(unittest.TestCase):
    def test_latest_requires_a_stable_version(self):
        with patch.object(updater, "get_metadata", return_value={
            "tag_name": "v0.10.3", "draft": False, "prerelease": False,
        }):
            self.assertEqual(updater.latest_version(), "0.10.3")
            self.assertGreater(updater.version_key("0.10.3"), updater.version_key("0.9.12"))
        with patch.object(updater, "get_metadata", return_value={
            "tag_name": "v0.10.3-rc.1", "draft": False, "prerelease": True,
        }):
            with self.assertRaises(ValueError):
                updater.latest_version()

    def test_check_only_uses_stable_metadata_from_github(self):
        opener = Mock()
        release = {"tag_name": "v1.2.3", "draft": False, "prerelease": False}
        opener.open.side_effect = [io.BytesIO(json.dumps(release).encode()),
                                   io.BytesIO(b"x" * (updater.MAX_METADATA + 1))]
        with patch.object(updater, "build_opener", return_value=opener):
            self.assertEqual(updater.latest_version(), "1.2.3")
            self.assertEqual(opener.open.call_args.args[0].full_url,
                             "https://api.github.com/repos/micro23/Micro-Pandora/releases/latest")
            with self.assertRaises(ValueError):
                updater.latest_version()
        self.assertIsNone(updater.FixedOrigin().redirect_request(None, None, 302, "", {}, "https://example.invalid"))

    def test_release_helper_cannot_install(self):
        result = subprocess.run([ROOT / "helpers/release-update", "install", "1.2.3", "a" * 40],
                                capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 2)
