import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch


HELPER = Path(__file__).resolve().parents[1] / "helpers/pandora-web"
sys.path.insert(0, str(HELPER.parent))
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

    def test_cold_browser_gets_time_to_map_its_first_window(self):
        with (patch.object(web, "browser_pid", side_effect=[0, 128, 128]),
              patch.object(web, "browser_launcher", return_value="/usr/bin/chromium"),
              patch.object(web, "mapped_window", side_effect=[None, "0xBC"]),
              patch.object(web.subprocess, "Popen") as launch,
              patch.object(web.time, "monotonic", side_effect=[100, 101, 115]),
              patch.object(web.time, "sleep")):
            launch.return_value.poll.return_value = None
            self.assertEqual(web.open_player(), 128)
        launch.assert_called_once()

    def test_second_open_waits_for_a_starting_process_and_reopens_an_idle_one(self):
        proc = self.make_process()
        ticks = os.sysconf("SC_CLK_TCK")
        (proc / "stat").write_text("435 (chrome (browser)) S " + "0 " * 18 + str(100 * ticks))
        with patch.object(web.time, "clock_gettime", return_value=102):
            remaining = web.remaining_startup_time(435, proc.parent)
        self.assertEqual(remaining, web.STARTUP_TIMEOUT - 2)
        with (patch.object(web, "browser_pid", return_value=435),
              patch.object(web, "remaining_startup_time", return_value=remaining),
              patch.object(web, "focus_existing", side_effect=[False, False, True]),
              patch.object(web.time, "monotonic", side_effect=[100, 101, 115]),
              patch.object(web.time, "sleep"),
              patch.object(web.subprocess, "Popen") as launch):
            self.assertEqual(web.open_player(), 435)
            launch.assert_not_called()
        with patch.object(web.time, "clock_gettime", return_value=200):
            self.assertEqual(web.remaining_startup_time(435, proc.parent), 0)
        with (patch.object(web, "browser_pid", return_value=435),
              patch.object(web, "remaining_startup_time", return_value=0),
              patch.object(web, "focus_existing", return_value=False),
              patch.object(web, "mapped_window", return_value="0xBC"),
              patch.object(web, "browser_launcher", return_value="/usr/bin/chromium"),
              patch.object(web.time, "sleep") as sleep,
              patch.object(web.subprocess, "Popen") as launch):
            self.assertEqual(web.open_player(), 435)
            launch.assert_called_once()
            sleep.assert_not_called()

    def test_launch_uses_dedicated_profile_and_waits_for_its_window(self):
        with patch.object(web, "browser_pid", side_effect=[0, 128]), \
                patch.object(web, "browser_launcher", return_value="/usr/bin/chromium"), \
                patch.object(web, "hyprctl", return_value=Mock(returncode=0, stdout=json.dumps([
                    {"pid": 128, "mapped": True, "address": "0xBC"}
                ]).encode())) as compositor, \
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
        compositor.assert_called_once_with("-j", "clients")

    def test_long_cache_path_launches_with_private_readable_artwork(self):
        from web_media import web_cover
        long_cache = self.root / ("long-" * 13)
        with (patch.dict(os.environ, XDG_CACHE_HOME=str(long_cache), XDG_RUNTIME_DIR=str(self.root)),
              patch.object(web, "browser_pid", side_effect=[0, 128]),
              patch.object(web, "browser_launcher", return_value="/usr/bin/chromium"),
              patch.object(web, "mapped_window", return_value="0xBC"),
              patch.object(web.subprocess, "Popen") as launch):
            self.assertEqual(web.open_player(), 128)
            temp_dir = Path(launch.call_args.kwargs["env"]["TMPDIR"])
        self.assertEqual(temp_dir.parent, self.root)
        self.assertLessEqual(len(os.fsencode(temp_dir)), 55)
        self.assertEqual(temp_dir.stat().st_mode & 0o777, 0o700)
        thumbnail = temp_dir / ".org.chromium.Chromium.Abc123"
        thumbnail.write_bytes((HELPER.parent / "micro-pandora.png").read_bytes())
        with patch.dict(os.environ, XDG_CACHE_HOME=str(long_cache), XDG_RUNTIME_DIR=str(self.root)):
            result = web_cover(thumbnail.as_uri())
            self.assertTrue(result["artUrl"].startswith(self.root.as_uri() + "/"))
            self.assertTrue(result["artPalette"]["accent"])

    def test_foreign_lock_blocks_launch_without_mutating_profile(self):
        self.profile.mkdir(mode=0o700)
        lock = self.profile / "SingletonLock"
        lock.symlink_to("other-host-1")
        with patch.object(web.subprocess, "Popen") as launch, self.assertRaises(web.WebError):
            web.open_player()
        launch.assert_not_called()
        self.assertEqual(os.readlink(lock), "other-host-1")
