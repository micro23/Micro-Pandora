import hashlib
import importlib.machinery
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from zipfile import ZipFile

from portable.runtime import windows_update as updater


class WindowsUpdateTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve() / "My Music"
        self.cache = self.root / "cache"
        self.work = self.root / "staging"
        self.info = self.root / "app/assets/manifest.json"
        self.info.parent.mkdir(parents=True)
        self.info.write_text('{"id":"test","version":"1.0.0"}')
        (self.root / updater.EXE).touch()
        (self.root / "runtime").mkdir()
        self.enterContext(patch.object(updater, "ROOT", self.root))

    def package(self, extra=None):
        data = io.BytesIO()
        with ZipFile(data, "w") as z:
            for name in (updater.EXE, "runtime/pythonw.exe", "app/main.py"):
                z.writestr("Micro-Pandora/" + name, "new")
            z.writestr("Micro-Pandora/app/assets/manifest.json", '{"id":"test","version":"1.1.0"}')
            if extra:
                z.writestr(extra, "bad")
        return data.getvalue()

    @staticmethod
    def player_ready(*args, **kwargs):
        Path(kwargs["env"]["MICRO_PANDORA_UPDATE_READY"]).touch()
        process = Mock()
        process.poll.return_value = None
        return process

    def test_ready_marker_does_not_override_a_crashed_process(self):
        for detached, result in [(False, 0), (False, 1), (True, 1)]:
            def crashed(*args, **kwargs):
                child = self.player_ready(*args, **kwargs)
                child.poll.return_value = result
                return child
            with self.subTest(detached=detached, result=result), self.assertRaises(OSError):
                updater.launch_checked(crashed, ["fixture"], self.root, self.root, detached=detached)

    def test_stale_marker_and_unresponsive_direct_child(self):
        marker = self.root / "player-ready"
        marker.touch()
        child = Mock()
        child.poll.return_value = None
        with patch.object(updater.time, "sleep"), self.assertRaises(OSError):
            updater.launch_checked(lambda *args, **kw: child, ["fixture"], self.root, self.root)
        self.assertFalse(marker.exists())
        child.terminate.assert_called_once()
        child.wait.assert_called_once()

    def test_detached_launcher_success_without_a_player_is_not_ready(self):
        with patch.object(updater.time, "sleep"):
            launcher = Mock()
            launcher.return_value.poll.return_value = 0
            with self.assertRaisesRegex(OSError, "finish starting"):
                updater.launch_checked(launcher, ["fixture"], self.root, self.root, detached=True)

    def test_single_executable_updates_and_rolls_back(self):
        target = self.root / "My player.exe"
        target.write_bytes(b"old")
        current = self.root / hashlib.sha256(b"old").hexdigest()[:24]
        data = io.BytesIO(b"MZ")
        with ZipFile(data, "a") as archive:
            archive.writestr("app/assets/manifest.json", '{"id":"test","version":"1.1.0"}')
            archive.writestr("app/main.py", "fixture")
            archive.writestr("runtime/pythonw.exe", "fixture")
        with patch.object(updater, "ROOT", current), patch.object(updater.subprocess, "Popen") as launch:
            launch.side_effect = OSError("locked")
            with self.assertRaises(OSError):
                updater.replace_single(data, "1.1.0", "test", target)
            self.assertEqual(target.read_bytes(), b"old")
            launch.side_effect = self.player_ready
            updater.replace_single(data, "1.1.0", "test", target)
            self.assertEqual(target.read_bytes(), data.getvalue())
            with self.assertRaises(ValueError):
                updater.replace_single(data, "1.1.0", "test", target)

    def test_failed_restore_retains_the_previous_executable(self):
        target = self.root / "player.exe"
        target.write_bytes(b"old")
        current = self.root / hashlib.sha256(b"old").hexdigest()[:24]
        data = io.BytesIO(b"MZ")
        with ZipFile(data, "a") as archive:
            archive.writestr("app/assets/manifest.json", '{"id":"test","version":"1.1.0"}')
            archive.writestr("app/main.py", "fixture")
            archive.writestr("runtime/pythonw.exe", "fixture")
        original = Path.replace

        def locked(path, destination):
            if path.name == "old.exe":
                raise PermissionError("locked")
            return original(path, destination)

        with patch.object(updater, "ROOT", current), patch.object(Path, "replace", locked), \
                patch.object(updater, "launch_checked", side_effect=OSError("failed")):
            with self.assertRaisesRegex(OSError, "restore the previous"):
                updater.replace_single(data, "1.1.0", "test", target)
        self.assertEqual([p.read_bytes() for p in self.root.glob(".mp-update-*/old.exe")], [b"old"])

    def test_cached_launcher_checks_payload_before_update(self):
        target = self.root / "player.exe"
        key = hashlib.sha256(b"original").hexdigest()
        target.write_bytes(b"modified" + key.encode())
        with patch.object(updater, "ROOT", self.root / key):
            with self.assertRaisesRegex(ValueError, "launcher has changed"):
                updater.replace_single(io.BytesIO(), "1.1.0", "test", target)
            target.write_bytes(b"original" + key.encode())
            with self.assertRaisesRegex(KeyError, "manifest.json"):
                updater.replace_single(io.BytesIO(self.package()), "1.1.0", "test", target)

    def test_swap_rolls_back_on_failure_then_retries(self):
        with ZipFile(io.BytesIO(self.package())) as z:
            updater.unpack(z, self.work, "1.1.0", "test")
        personal = self.root / "notes"
        personal.write_text("keep")
        with self.assertRaises(OSError):
            updater.swap(self.root, self.work, Mock(side_effect=OSError()))
        self.assertEqual(json.loads(self.info.read_text())["version"], "1.0.0")
        crashed = Mock()
        crashed.return_value.poll.return_value = 1
        with self.assertRaisesRegex(OSError, "finish starting"):
            updater.swap(self.root, self.work, crashed)
        self.assertEqual(json.loads(self.info.read_text())["version"], "1.0.0")
        launch = Mock(side_effect=self.player_ready)
        updater.swap(self.root, self.work, launch)
        self.assertEqual(launch.call_args.args[0], [self.root / "runtime/pythonw.exe", "-B",
                                                   self.root / "app/main.py"])
        self.assertEqual(json.loads(self.info.read_text())["version"], "1.1.0")
        self.assertEqual(personal.read_text(), "keep")

    def test_rejects_wrong_version_identity_and_paths(self):
        for version, identity, extra in (("1.2.0", "test", None), ("1.1.0", "other", None),
                                         ("1.1.0", "test", "Micro-Pandora/app/../bad")):
            with ZipFile(io.BytesIO(self.package(extra))) as z, self.assertRaises(ValueError):
                updater.unpack(z, self.work, version, identity)

    def release_helper(self):
        source = Path(__file__).resolve().parents[1] / "helpers/release-update"
        loader = importlib.machinery.SourceFileLoader("release_update", str(source))
        releases = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
        loader.exec_module(releases)
        self.enterContext(patch.dict(sys.modules, release_update=releases))
        return releases

    def test_mirror_and_github_fallback_preserve_the_checked_windows_download(self):
        releases = self.release_helper()
        data = self.package()
        for launcher, extension in ((None, ".zip"), (str(self.root / "my-player.exe"), ".exe")):
            name = "Micro-Pandora-Windows-x64" + extension
            github = releases.OMARCHY_ORIGIN[:-4] + "/releases/download/v1.1.0/" + name
            mirror = releases.MIRROR + "/releases/v1.1.0/" + name
            asset = {"name": name, "size": len(data), "state": "uploaded",
                     "digest": "sha256:" + hashlib.sha256(data).hexdigest(), "browser_download_url": github}
            release = {"tag_name": "v1.1.0", "_verified_mirror": True, "assets": [asset]}
            with self.subTest(name=name), patch.object(updater, "LAUNCHER", launcher), \
                    patch.object(updater, "ASSET", name), patch.object(releases, "build_opener") as opener, \
                    patch.object(updater, "stage") as stage, patch.object(updater, "replace_single") as replace, \
                    patch.object(sys, "executable", str(self.root / "runtime/pythonw.exe")):
                fetch = opener.return_value.open
                fetch.side_effect = [TimeoutError(), io.BytesIO(data)]
                self.assertEqual(updater.prepare(self.cache, release), "1.1.0")
                self.assertEqual([c.args[0].full_url for c in fetch.call_args_list], [mirror, github])
                self.assertEqual((self.cache / name).read_bytes(), data)
                stage.assert_not_called()
                replace.assert_not_called()
                updater.prepare(self.cache, release, install=True)
                self.assertEqual(fetch.call_count, 2)
                (replace if launcher else stage).assert_called_once()

    def test_verified_download_reuse_and_corruption(self):
        releases = self.release_helper()
        data = self.package()
        asset = {"name": updater.ASSET, "size": len(data), "state": "uploaded",
                 "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
                 "browser_download_url": "https://github.com/micro23/Micro-Pandora/releases/download/v1.1.0/" + updater.ASSET}
        release = {"tag_name": "v1.1.0", "assets": [asset]}
        releases.latest_release = Mock(side_effect=AssertionError("Do not reselect the release"))
        releases.build_opener = Mock()
        fetch = releases.build_opener.return_value.open
        fetch.side_effect = [io.BytesIO(data), io.BytesIO(b"x" * len(data)), io.BytesIO(b"x" * len(data))]
        for assets in ([None], [asset, asset], [dict(asset, state="new")], [dict(asset, digest="invalid")]):
            with self.subTest(assets=assets), self.assertRaisesRegex(ValueError, "verified Windows download"):
                updater.prepare(self.cache, dict(release, assets=assets))
        fetch.assert_not_called()
        self.assertEqual(updater.prepare(self.cache, release), "1.1.0")
        with patch.object(sys, "executable", str(self.root / "runtime/pythonw.exe")), patch.object(updater, "stage") as stage:
            updater.prepare(self.cache, release, install=True)
            stage.assert_called_once()
            fetch.assert_called_once()
            (self.cache / updater.ASSET).write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                updater.prepare(self.cache, release, install=True)
            stage.assert_called_once()
        release["tag_name"] = "v0.9.0"
        with self.assertRaisesRegex(ValueError, "No newer"):
            updater.prepare(self.cache, release, install=True)
