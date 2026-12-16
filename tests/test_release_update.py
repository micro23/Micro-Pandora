import importlib.machinery
import importlib.util
import json
import io
import plistlib
import tempfile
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

    def test_macos_requires_matching_app_version_and_signature(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        (root / "Contents").mkdir()
        info = root / "Contents/Info.plist"
        release = {"tag_name": "v1.2.3"}
        with patch.object(updater.subprocess, "run") as run:
            for bundle_id, version in (("wrong", "1.2.3"), ("io.github.micro23.micro-pandora", "1.2.2")):
                info.write_bytes(plistlib.dumps({"CFBundleIdentifier": bundle_id, "CFBundleShortVersionString": version}))
                with self.assertRaises(ValueError):
                    updater.validate_macos_bundle(root, release)
            run.assert_not_called()
            info.write_bytes(plistlib.dumps({"CFBundleIdentifier": "io.github.micro23.micro-pandora",
                                            "CFBundleShortVersionString": "1.2.3"}))
            updater.validate_macos_bundle(root, release)
            run.assert_called_once_with(["/usr/bin/codesign", "--verify", "--deep", "--strict",
                                         "-R=" + updater.MAC_REQUIREMENT, str(root)], check=True)

    def test_macos_install_keeps_the_original_offer(self):
        release = {"tag_name": "v1.2.3", "assets": [{"digest": "original"}]}
        with patch.object(updater.platform, "system", return_value="Darwin"), \
                patch.object(updater, "latest_release") as latest, \
                patch.object(updater, "install_macos") as install:
            for args in [(), (release, "1.2.4")]:
                with self.assertRaisesRegex(ValueError, "offer changed"):
                    updater.install_update(*args)
            install.assert_not_called()
            updater.install_update(release, "1.2.3")
            install.assert_called_once_with(release)
            latest.assert_not_called()

    def test_legacy_linux_install_cannot_bypass_terminal_confirmation(self):
        with patch.object(updater.platform, "system", return_value="Linux"), \
                patch.object(updater, "latest_release") as latest, \
                patch.object(updater.subprocess, "run") as run:
            with self.assertRaisesRegex(ValueError, "omarchy plugin update io.github.micro23.micro-pandora"):
                updater.install_update()
            latest.assert_not_called()
            run.assert_not_called()

    def test_release_helper_rejects_user_supplied_install_arguments(self):
        result = subprocess.run([ROOT / "helpers/release-update", "install", "1.2.3", "a" * 40],
                                capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 2)
