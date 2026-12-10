import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch


HELPER = Path(__file__).resolve().parents[1] / "helpers/pandora-web"
loader = importlib.machinery.SourceFileLoader("pandora_web", str(HELPER))
spec = importlib.util.spec_from_loader(loader.name, loader)
web = importlib.util.module_from_spec(spec)
loader.exec_module(web)


class PandoraWebTests(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.root = Path(tmp)
        self.enterContext(patch.dict(os.environ, {"XDG_DATA_HOME": tmp, "XDG_CACHE_HOME": tmp}))
        self.profile = web.profile_directory()

    def make_process(self):
        self.profile.mkdir(mode=0o700)
        (self.profile / "SingletonLock").symlink_to(socket.gethostname() + "-435")
        proc = self.root / "proc/435"
        proc.mkdir(parents=True)
        (proc / "exe").symlink_to(web.EXECUTABLES[1])
        args = [web.EXECUTABLES[1], "--user-data-dir=" + str(self.profile), "--app=" + web.PANDORA]
        (proc / "cmdline").write_bytes(b"\0".join(os.fsencode(arg) for arg in args) + b"\0")
        return proc

    def test_status_is_side_effect_free(self):
        result = subprocess.run([str(HELPER), "--status"], text=True, capture_output=True, check=True)
        self.assertEqual(set(json.loads(result.stdout)), {"available", "pithosInstalled", "pid"})
        self.assertEqual(json.loads(result.stdout)["pid"], 0)
        self.assertEqual(list(self.root.iterdir()), [])
        self.assertEqual(result.stderr, "")

    def test_adopts_only_verified_local_browser(self):
        proc = self.make_process()
        self.assertEqual(web.browser_pid(self.profile, proc.parent), 435)
        with (proc / "cmdline").open("ab") as cmdline:
            cmdline.write(b"--type=renderer\0")
        with self.assertRaises(web.WebError):
            web.browser_pid(self.profile, proc.parent)
        (proc / "cmdline").write_bytes(b"chromium\0--user-data-dir=/another/profile\0")
        with self.assertRaises(web.WebError):
            web.browser_pid(self.profile, proc.parent)
        (proc / "exe").unlink()
        (proc / "exe").symlink_to("/usr/bin/sleep")
        with self.assertRaises(web.WebError):
            web.browser_pid(self.profile, proc.parent)

    def test_chrome_rewritten_process_title_matches_whole_switches_only(self):
        self.profile = self.root / "my private profile"
        proc = self.make_process()
        cmdline = proc / "cmdline"
        title = cmdline.read_bytes().rstrip(b"\0").replace(b"\0", b" ")
        cmdline.write_bytes(title + b"\0" * 16)
        self.assertEqual(web.browser_pid(self.profile, proc.parent), 435)
        for wrong in (title + b"fake", title + b" --type=renderer",
                      title.replace(b"private profile ", b"private profile-extra ")):
            cmdline.write_bytes(wrong + b"\0")
            with self.assertRaises(web.WebError):
                web.browser_pid(self.profile, proc.parent)

    def test_foreign_lock_and_nonprivate_profiles_are_never_adopted(self):
        proc = self.make_process()
        lock = self.profile / "SingletonLock"
        lock.unlink()
        lock.symlink_to("foreign-host-435")
        with self.assertRaises(web.WebError):
            web.browser_pid(self.profile, proc.parent)
        self.profile.chmod(0o755)
        with self.assertRaises(web.WebError):
            web.browser_pid(self.profile, proc.parent)
        symlink = self.root / "alias"
        symlink.symlink_to(self.profile)
        with self.assertRaises(web.WebError):
            web.browser_pid(symlink, proc.parent)

    def test_focus_filters_unrelated_or_invalid_windows(self):
        clients = [
            {"pid": 21, "address": "0xABC", "initialClass": "chrome-www.pandora.com"},
            {"pid": 35, "address": "0xBAD INJECTION"},
            {"pid": 35, "address": "0xBAD", "mapped": False},
            {"pid": 35, "address": "0xAE", "initialClass": "popup"},
            {"pid": 35, "address": "0xBC", "initialClass": "chrome-www.pandora.com__-Default"},
        ]
        results = [Mock(returncode=0, stdout=json.dumps(clients).encode()),
                   Mock(returncode=1, stdout=b""), Mock(returncode=0, stdout=b"ok\n")]
        with patch.object(web, "hyprctl", side_effect=results) as dispatch:
            self.assertTrue(web.focus_existing(35))
        self.assertEqual(dispatch.call_args.args, ("dispatch", "focuswindow", "address:0xBC"))

    def test_reopens_existing_window_without_new_browser(self):
        with patch.object(web, "browser_pid", return_value=45), \
                patch.object(web, "focus_existing", return_value=True) as focus, \
                patch.object(web.subprocess, "Popen") as launch:
            self.assertEqual(web.open_player(), 45)
        focus.assert_called_once_with(45)
        launch.assert_not_called()

    def test_launch_uses_dedicated_profile_and_waits_for_its_window(self):
        with patch.object(web, "browser_pid", side_effect=[0, 128]), \
                patch.object(web, "browser_launcher", return_value="/usr/bin/chromium"), \
                patch.object(web, "focus_existing", return_value=True) as focus, \
                patch.object(web.subprocess, "Popen") as launch:
            self.assertEqual(web.open_player(), 128)
        args = launch.call_args.args[0]
        self.assertEqual(args[0], "/usr/bin/chromium")
        self.assertIn("--user-data-dir=" + str(self.profile), args)
        self.assertIn("--app=https://www.pandora.com/", args)
        self.assertFalse(any("remote-debugging" in value for value in args))
        temp_dir = self.root / "micro-pandora/web-tmp"
        self.assertEqual(launch.call_args.kwargs["env"]["TMPDIR"], str(temp_dir))
        self.assertEqual(temp_dir.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.profile.stat().st_mode & 0o777, 0o700)
        focus.assert_called_once_with(128)

    def test_foreign_lock_blocks_launch_without_mutating_profile(self):
        self.profile.mkdir(mode=0o700)
        lock = self.profile / "SingletonLock"
        lock.symlink_to("other-host-1")
        with patch.object(web.subprocess, "Popen") as launch, self.assertRaises(web.WebError):
            web.open_player()
        launch.assert_not_called()
        self.assertEqual(os.readlink(lock), "other-host-1")
