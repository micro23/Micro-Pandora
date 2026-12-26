"""A private host may upgrade only an identified, idle, previously installed TV."""
import hashlib
import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location("tv_fleet", Path(__file__).resolve().parents[1] / "scripts/tv_fleet.py")
fleet = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fleet)


class FleetTests(unittest.TestCase):
    def setUp(self):
        self.work = TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.apk = Path(self.work.name) / "signed.apk"
        self.apk.write_bytes(b"test candidate")
        self.digest = hashlib.sha256(self.apk.read_bytes()).hexdigest()
        self.ready = {"armeabi-v7a": (self.apk, 200, self.digest, 24)}
        self.old = (100, "armeabi-v7a", 30, "/old")
        self.new = (200, "armeabi-v7a", 30, "/new")
        self.tv = Mock()
        self.tv.matches.return_value = True
        self.tv.idle.return_value = True
        self.tv.installed_digest.return_value = self.digest
        self.tv.inventory.return_value = self.old

    def run_update(self, apply=True):
        return fleet.update(self.tv, {}, self.ready, None, apply=apply)

    def test_transport_stays_pinned_and_verified_after_replace(self):
        self.tv.inventory.side_effect = [self.old, self.old, self.new]
        self.assertIn("upgraded", self.run_update())
        self.tv.verify_installed.assert_called_once_with("/old", None)
        self.tv.install.assert_called_once_with(self.apk)
        self.tv.installed_digest.assert_called_once_with("/new")

    def test_no_install_on_older_or_equal_release(self):
        for code in (200, 300):
            self.tv.inventory.return_value = (code, *self.new[1:])
            self.run_update()
        self.tv.install.assert_not_called()

    def test_existing_signer_must_match(self):
        self.tv.verify_installed.side_effect = ValueError("wrong certificate")
        with self.assertRaises(ValueError):
            self.run_update()
        self.tv.install.assert_not_called()

    def test_cannot_switch_to_another_tv_between_checks(self):
        self.tv.matches.side_effect = [True, False]
        with self.assertRaises(ValueError):
            self.run_update()
        self.tv.install.assert_not_called()

    def test_race_with_playback_and_dry_run(self):
        self.assertIn("audit only", self.run_update(False))
        self.tv.idle.side_effect = [True, False]
        self.assertIn("deferred", self.run_update())
        self.tv.install.assert_not_called()

    def test_changed_candidate_and_invalid_result(self):
        self.apk.write_bytes(b"other")
        with self.assertRaises(ValueError):
            self.run_update()
        self.tv.install.assert_not_called()
        self.apk.write_bytes(b"test candidate")
        self.tv.inventory.side_effect = [self.old, self.old, self.new]
        self.tv.installed_digest.return_value = "other"
        with self.assertRaises(ValueError):
            self.run_update()

    def test_real_package_paths_and_no_split_or_missing_installation(self):
        tv = fleet.Device("adb", "1")
        for folder in ("~~first==/package-hash==", "package-old"):
            path = "/data/app/" + folder + "/base.apk"
            tv.shell = Mock(side_effect=["package:" + path, "versionCode=100 minSdk=24\nprimaryCpuAbi=armeabi-v7a", "30"])
            self.assertEqual(tv.inventory(), (*self.old[:3], path))
        for value in ("", "package:/data/app/base.apk\npackage:/data/app/split.apk"):
            tv.shell = Mock(return_value=value)
            with self.assertRaises(ValueError):
                tv.inventory()

    def test_legacy_ps_and_only_confirmed_cached_activity_is_idle(self):
        tv = fleet.Device("adb", "8")
        ps = "USER PID PPID NAME\nroot 1 0 /init\n"
        player = "u0_a64 12570 291 S " + fleet.PACKAGE
        cached = "  Proc # 6: cch   B/ /CA trm: 0 12570:" + fleet.PACKAGE + "/u0a64 (cch-act)"
        for version in ("25", "30"):
            tv.shell = Mock(side_effect=[version, ps])
            self.assertTrue(tv.idle())
            self.assertEqual(tv.shell.call_args.args, ("ps",) if version == "25" else ("ps", "-A"))
            for suffix, details, idle in (
                    ("", cached, True), ("", cached.replace("12570", "8"), False),
                    ("", cached.replace("cch   ", "fg   "), False),
                    ("", cached.replace("cch-act", "service"), False),
                    ("", "", False), (":playing", cached, False),
                    ("\n" + player + ":remote", cached, False)):
                tv.shell = Mock(side_effect=[version, ps + player + suffix, details])
                self.assertEqual(tv.idle(), idle)
            tv.shell = Mock(side_effect=[version, "bad pid '-A'"])
            with self.assertRaises(ValueError):
                tv.idle()

    def test_legacy_installed_digest_hashes_pulled_file_locally(self):
        tv = fleet.Device("adb", "8")
        tv.shell = Mock(return_value="25")

        def pull(*args, **kwargs):
            self.assertEqual(args[:-1], ("adb", "-t", "8", "pull", "/old"))
            Path(args[-1]).write_bytes(self.apk.read_bytes())
        with patch.object(fleet, "command", side_effect=pull):
            self.assertEqual(tv.installed_digest("/old"), self.digest)

    def test_changed_address_requires_previously_connected_matching_transport(self):
        target = dict(address="192.168.0.2:5555", serial="correct", model="TV")
        rows = "192.168.0.2:5555 device transport_id:3\n192.168.0.5:5555 device transport_id:8"
        with patch.object(fleet, "command", side_effect=[rows, "wrong", "correct", "TV"]):
            self.assertEqual(fleet.find_tv("adb", target).prefix, ["adb", "-t", "8"])
        with self.assertRaises(ValueError):
            fleet.address("1.1.1.1:5555")
