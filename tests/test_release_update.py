import copy
import hashlib
import importlib.machinery
import importlib.util
import json
import io
import sys
import tarfile
import plistlib
import shutil
import tempfile
from pathlib import Path
import subprocess
import unittest
from unittest.mock import Mock, call, patch

ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("release_update", str(ROOT / "helpers/release-update"))
spec = importlib.util.spec_from_loader(loader.name, loader)
updater = importlib.util.module_from_spec(spec)
loader.exec_module(updater)


def mac_release(tag, *, draft=False, prerelease=True):
    def asset(name, size):
        return {"name": name, "size": size, "state": "uploaded", "digest": "sha256:" + "a" * 64,
                "browser_download_url": f"https://github.com/micro23/Micro-Pandora/releases/download/{tag}/{name}"}
    return {"tag_name": tag, "draft": draft, "prerelease": prerelease, "published_at": "2026-12-22T12:00:00Z",
            "assets": [asset(updater.MAC_ZIP, 51_000_000), asset(updater.MAC_SUMS, 96)]}


def write_mac_info(app, version, bundle=updater.PLUGIN_ID):
    (app / "Contents").mkdir(parents=True, exist_ok=True)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": bundle, "CFBundleShortVersionString": version, "CFBundleVersion": version,
    }))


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

    def test_tv_latest_alias_falls_back_to_highest_stable_desktop_tag(self):
        tv = {"tag_name": "tv-v4.0.0", "draft": False, "prerelease": False}
        newest = dict(tv, tag_name="v1.10.0")
        first = [tv, dict(tv, tag_name="v1.9.0"), dict(tv, tag_name="v1.11.0", draft=True),
                 dict(tv, tag_name="v3.0.0", prerelease=True), dict(tv, tag_name="v2.0.0-beta")] + [{}] * 5
        with patch.object(updater, "get_metadata", side_effect=[tv, first, [newest]]) as get:
            self.assertIs(updater.latest_release(), newest)
            self.assertEqual(get.call_count, 3)
        with patch.object(updater, "get_metadata", side_effect=[tv, [tv] * 10, [tv] * 10, [tv] * 10]) as get:
            with self.assertRaisesRegex(ValueError, "stable desktop"):
                updater.latest_release()
            self.assertEqual(get.call_count, 4)

    def test_linux_waits_for_verified_upload_and_rejects_short_body(self):
        name = updater.LINUX_ARCHIVE
        asset = {"name": name, "digest": "sha256:" + hashlib.sha256(b"data").hexdigest(),
                 "size": 4, "state": "uploaded",
                 "browser_download_url": updater.OMARCHY_ORIGIN[:-4] + "/releases/download/v1.2.3/" + name}
        release = {"tag_name": "v1.2.3", "draft": False, "prerelease": False, "assets": [asset]}
        work = Path(self.enterContext(tempfile.TemporaryDirectory()))
        with patch.object(updater.sys, "platform", "linux"), patch.object(updater, "linux_install_root", return_value=work), \
                patch.object(updater, "get_metadata", return_value=release):
            self.assertIs(updater.latest_desktop_release(), release)
            for assets in ([], [asset, asset], [dict(asset, state="new")], [dict(asset, size=True)],
                           [dict(asset, browser_download_url=asset["browser_download_url"].replace("micro23", "other"))]):
                with self.subTest(assets=assets), patch.dict(release, assets=assets):
                    with self.assertRaisesRegex(ValueError, "Linux download"):
                        updater.latest_desktop_release()
            with patch.object(updater, "build_opener") as opener:
                opener.return_value.open.return_value = io.BytesIO(b"dat")
                with self.assertRaisesRegex(ValueError, "unexpected size"):
                    updater.download_asset(release, name, work / "linux.tar.gz")

    def test_only_apple_silicon_desktop_selects_highest_eligible_mac_release(self):
        valid = mac_release("v1.4.57")
        newer = mac_release("v1.10.1", prerelease=False)
        first = [mac_release("v1.4.52"), mac_release("tv-v2.0.0"), mac_release("v3.0.0-rc.1"),
                 mac_release("v4.0.0", draft=True), mac_release("v1.4.51"),
                 {"tag_name": "v5.0.0", "prerelease": True, "draft": False, "assets": [{"name": "win.exe"}]}]
        first += [{}] * (10 - len(first))
        with patch.object(updater, "get_metadata", side_effect=[first, [valid, newer]]) as feed, \
                patch.object(updater.sys, "platform", "darwin"), \
                patch.object(updater.platform, "machine", return_value="arm64"):
            self.assertIs(updater.latest_desktop_release(), newer)
            self.assertEqual([c.args[0] for c in feed.call_args_list],
                             ["/releases?per_page=10&page=1", "/releases?per_page=10&page=2"])
            self.assertTrue(all(c.kwargs == {"max_size": 2 * updater.MAX_METADATA} for c in feed.call_args_list))
        stable = {"tag_name": "v1.4.49", "prerelease": False, "draft": False}
        for system, machine in (("win32", "AMD64"), ("linux", "arm64"), ("ios", "arm64"), ("darwin", "x86_64")):
            with self.subTest(system=system, machine=machine), \
                    patch.object(updater, "get_metadata", return_value=stable) as feed, \
                    patch.object(updater.sys, "platform", system), \
                    patch.object(updater.platform, "machine", return_value=machine):
                self.assertIs(updater.latest_desktop_release(), stable)
                feed.assert_called_once_with("/releases/latest")

    def test_untrusted_or_partial_mac_offers_never_win_selection(self):
        higher = mac_release("v2.0.0")
        truncated = copy.deepcopy(higher)
        truncated["assets"].pop()
        removed = copy.deepcopy(higher)
        removed["assets"][0]["state"] = "new"
        duplicated = copy.deepcopy(higher)
        duplicated["assets"].append(duplicated["assets"][0])
        different_repo = copy.deepcopy(higher)
        different_repo["assets"][0]["browser_download_url"] = different_repo["assets"][0]["browser_download_url"].replace("micro23", "someone")
        bad_sha = copy.deepcopy(higher)
        bad_sha["assets"][0]["digest"] = "sha256:xyz"
        bad_size = copy.deepcopy(higher)
        bad_size["assets"][0]["size"] = True
        unpublished = copy.deepcopy(higher)
        unpublished["published_at"] = None
        with patch.object(updater, "get_metadata", return_value=[
                truncated, removed, duplicated, different_repo, bad_sha, bad_size, unpublished]):
            with self.assertRaisesRegex(ValueError, "No compatible Mac release"):
                updater.latest_macos_release()
        valid = mac_release("v1.4.55")
        changed = copy.deepcopy(valid)
        changed["assets"][0]["digest"] = "sha256:" + "b" * 64
        with patch.object(updater, "get_metadata", return_value=[valid, changed]):
            with self.assertRaisesRegex(ValueError, "changed while checking"):
                updater.latest_macos_release()

    def test_macos_requires_matching_app_version_and_original_two_signatures(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        release = {"tag_name": "v1.4.55"}
        with patch.object(updater.subprocess, "run") as run:
            for bundle_id, version in (("wrong", "1.4.55"), (updater.PLUGIN_ID, "1.4.54")):
                write_mac_info(root, version, bundle_id)
                with self.assertRaises(ValueError):
                    updater.validate_macos_bundle(root, release)
            write_mac_info(root, "1.4.55")
            with self.assertRaisesRegex(ValueError, "Keychain helper"):
                updater.validate_macos_bundle(root, release)
            helper = root / "Contents/Helpers" / updater.MAC_HELPER
            helper.parent.mkdir()
            helper.touch()
            run.assert_not_called()
            updater.validate_macos_bundle(root, release)
            self.assertEqual(run.call_args_list, [
                call(["/usr/bin/codesign", "--verify", "--deep", "--strict",
                      "-R=" + updater.MAC_REQUIREMENT, str(root)], check=True),
                call(["/usr/bin/codesign", "--verify", "--strict",
                      "-R=" + updater.MAC_HELPER_REQUIREMENT, str(helper)], check=True)])
            run.side_effect = subprocess.CalledProcessError(1, "codesign")
            with self.assertRaises(subprocess.CalledProcessError):
                updater.validate_macos_bundle(root, release)

    def test_macos_downgrade_equal_and_changed_offer_block_before_download(self):
        app = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve() / "Micro-Pandora.app"
        exe = app / "Contents/MacOS/Micro-Pandora"
        write_mac_info(app, "1.4.55")
        with patch.object(updater.sys, "executable", str(exe)), \
                patch.object(updater.platform, "machine", return_value="arm64"), \
                patch.object(updater, "download_asset") as download:
            for version in ("v1.4.54", "v1.4.55"):
                with self.assertRaisesRegex(ValueError, "already at or newer"):
                    updater.install_macos(mac_release(version))
            with self.assertRaisesRegex(ValueError, "not an approved Mac update"):
                updater.install_macos({"tag_name": "v1.4.56"})
            download.assert_not_called()

    def test_mac_download_checks_both_exact_length_and_digest(self):
        archive = Path(self.enterContext(tempfile.TemporaryDirectory())) / "fixture.zip"
        fixture = b"known ZIP bytes"
        release = mac_release("v1.4.55")
        release["assets"][0]["size"] = len(fixture)
        release["assets"][0]["digest"] = "sha256:" + hashlib.sha256(fixture).hexdigest()
        http = Mock()
        with patch.object(updater, "build_opener", return_value=http):
            http.open.return_value = io.BytesIO(fixture)
            updater.download_asset(release, updater.MAC_ZIP, archive, exact_size=len(fixture))
            self.assertEqual(archive.read_bytes(), fixture)
            http.open.return_value = io.BytesIO(fixture)
            with self.assertRaisesRegex(ValueError, "unexpected size"):
                updater.download_asset(release, updater.MAC_ZIP, archive, exact_size=len(fixture) + 1)
            http.open.return_value = io.BytesIO(b"x" * len(fixture))
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                updater.download_asset(release, updater.MAC_ZIP, archive, exact_size=len(fixture))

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

    def test_omarchy_installs_verified_tag_not_main_and_rolls_back_invalid_result(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            repo = home / ".config/omarchy/plugins" / updater.PLUGIN_ID
            remote = home / "fixture-source"
            repo.mkdir(parents=True)
            remote.mkdir()
            command = subprocess.run

            def git(path, *args):
                return command(["git", "-C", str(path), *args], check=True,
                               capture_output=True, text=True).stdout.strip()

            def record(version):
                (remote / "manifest.json").write_text(json.dumps({"id": updater.PLUGIN_ID, "version": version}))
                git(remote, "add", "manifest.json")
                git(remote, "commit", "-m", version)
                return git(remote, "rev-parse", "HEAD")

            git(remote, "init")
            git(remote, "config", "user.email", "test@example.invalid")
            git(remote, "config", "user.name", "Offline fixture")
            old, stable = record("1.2.3"), record("1.2.4")
            git(remote, "tag", "-a", "v1.2.4", "-m", "fixture stable")
            tag_object = git(remote, "rev-parse", "v1.2.4")
            record("1.2.5")
            # Keep the installed fixture on an exact earlier release.
            git(remote, "clone", str(remote), str(repo))
            git(repo, "checkout", "--detach", old)
            git(repo, "remote", "set-url", "origin", updater.OMARCHY_ORIGIN)
            helper = repo / "helpers/release-update"
            commands, outcome = [], {"reject_install": True}

            def run(argv, *args, **kwargs):
                if argv[0] == "omarchy":
                    commands.append(argv[1:])
                    invalid = argv[1:3] == ["plugin", "validate"] and Path(argv[-1]) == repo and outcome["reject_install"]
                    return subprocess.CompletedProcess(argv, int(invalid))
                # Redirect only the final network operation to a real local Git
                # repository. All git validation, merge and rollback are real.
                if "fetch" in argv:
                    argv = [str(remote) if item == updater.OMARCHY_ORIGIN else item for item in argv]
                return command(argv, *args, **kwargs)

            with patch.object(updater.Path, "home", return_value=home), \
                    patch.object(updater, "__file__", str(helper)), \
                    patch.object(updater.platform, "system", return_value="Linux"), \
                    patch.object(updater.os, "geteuid", return_value=123), \
                    patch.object(updater, "owner_writable", return_value=True), \
                    patch.object(updater, "latest_release", return_value={"tag_name": "v1.2.4"}), \
                    patch.object(updater, "get_metadata", return_value={
                        "ref": "refs/tags/v1.2.4", "object": {"sha": tag_object}
                    }), patch.object(updater.subprocess, "run", side_effect=run), \
                    patch.object(updater.subprocess, "Popen", wraps=updater.subprocess.Popen) as spawn:
                # Spy on the optional reopen only; allow Popen used by real Git.
                real_spawn = spawn._mock_wraps
                spawn.side_effect = lambda argv, *args, **kw: (
                    Mock() if argv[0] == "/bin/sh" else real_spawn(argv, *args, **kw)
                )
                (repo / "local-note").write_text("don't discard")
                with self.assertRaisesRegex(ValueError, "Local plugin changes"):
                    updater.install_omarchy("1.2.4")
                self.assertEqual(git(repo, "rev-parse", "HEAD"), old)
                (repo / "local-note").unlink()
                with self.assertRaisesRegex(ValueError, "kept the previous"):
                    updater.install_omarchy("1.2.4")
                self.assertEqual(git(repo, "rev-parse", "HEAD"), old)
                outcome["reject_install"] = False
                self.assertIn("Reloading", updater.install_omarchy("1.2.4"))
                self.assertEqual(git(repo, "rev-parse", "HEAD"), stable)
                self.assertEqual(commands[-1], ["plugin", "validate", str(repo)])
                relaunch = [call.args[0] for call in spawn.call_args_list if call.args[0][0] == "/bin/sh"]
                self.assertEqual(len(relaunch), 1)
                self.assertIn("omarchy shell shell reloadPlugins", relaunch[0][2])
                self.assertIn('omarchy shell shell summon "$1"', relaunch[0][2])
                self.assertEqual(relaunch[0][-1], updater.PLUGIN_ID)

    def test_console_installer_adds_updates_and_reopens_without_replacing_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            remote = home / "fixture-source"
            remote.mkdir()
            plugins = home / ".config/omarchy/plugins"
            target = plugins / updater.PLUGIN_ID
            preferences = home / ".config/omarchy/player-settings.json"
            preferences.parent.mkdir(parents=True)
            preferences.write_text('{"timezone":"saved preference", "account":"fixture"}')
            saved = preferences.read_bytes()
            execute = subprocess.run

            def git(path, *args):
                return execute(["git", "-C", str(path), *args], check=True,
                               capture_output=True, text=True).stdout.strip()

            git(remote, "init", "--quiet")
            git(remote, "config", "user.email", "test@example.invalid")
            git(remote, "config", "user.name", "Offline fixture")
            commits = {}
            for version in ("1.4.31", "1.4.32", "1.4.33"):
                (remote / "manifest.json").write_text(json.dumps({"id":updater.PLUGIN_ID, "version":version}))
                git(remote, "add", "manifest.json")
                git(remote, "commit", "-qm", version)
                commits[version] = git(remote, "rev-parse", "HEAD")
                git(remote, "tag", "v" + version)
            latest = {"version": "1.4.31"}
            commands = []

            def metadata(path):
                if path == "/releases/latest":
                    return {"tag_name": "v" + latest["version"], "draft": False, "prerelease": False}
                tag = path.rsplit("/", 1)[-1]
                return {"ref":"refs/tags/" + tag, "object":{"sha":commits[tag[1:]]}}

            def run(argv, *args, **kwargs):
                if argv[0] == "omarchy":
                    commands.append(argv[1:])
                    if argv[1:4] == ["plugin", "list", "--json"]:
                        return subprocess.CompletedProcess(argv, 0, json.dumps([{"id":updater.PLUGIN_ID}]))
                    return subprocess.CompletedProcess(argv, 0)
                if argv[0] == "git" and "fetch" in argv:
                    argv = [str(remote) if item == updater.OMARCHY_ORIGIN else item for item in argv]
                if argv[0] == "mv" and sys.platform != "linux":
                    # The macOS development host does not have GNU mv. The
                    # same fixture exercises the original flags on Linux.
                    self.assertEqual(argv[1:4], ["-T", "--no-clobber", "--"])
                    source, destination = map(Path, argv[4:])
                    if not destination.exists():
                        source.rename(destination)
                    return subprocess.CompletedProcess(argv, 0)
                return execute(argv, *args, **kwargs)

            with patch.object(updater.Path, "home", return_value=home), \
                    patch.object(updater.platform, "system", return_value="Linux"), \
                    patch.object(updater.os, "geteuid", return_value=home.stat().st_uid or 123), \
                    patch.object(updater.shutil, "which", return_value="/usr/bin/omarchy"), \
                    patch.object(updater, "owner_writable", wraps=updater.owner_writable) as writable, \
                    patch.object(updater, "get_metadata", side_effect=metadata), \
                    patch.object(updater.subprocess, "run", side_effect=run), \
                    patch.object(updater, "reopen_omarchy", return_value="reopened") as reopen:
                if home.stat().st_uid == 0:
                    writable.side_effect = lambda p: not p.is_symlink()
                with patch.object(sys, "argv", ["release-update", "ensure-omarchy", "--yes"]), \
                        patch("builtins.print") as output:
                    updater.main()
                    output.assert_called_once_with("reopened", flush=True)
                self.assertEqual(git(target, "rev-parse", "HEAD"), commits["1.4.31"])
                latest["version"] = "1.4.32"
                self.assertEqual(updater.ensure_omarchy(True), "reopened")
                self.assertEqual(git(target, "rev-parse", "HEAD"), commits["1.4.32"])
                self.assertEqual(updater.ensure_omarchy(True), "reopened")
                reopen.assert_called_with("1.4.32", changed=False)
                self.assertEqual(git(target, "rev-parse", "HEAD"), commits["1.4.32"])
                self.assertEqual(preferences.read_bytes(), saved)
                self.assertEqual(commands.count(["plugin", "enable", updater.PLUGIN_ID]), 1)
                (target/"keep-this.txt").write_text("do not remove")
                with self.assertRaisesRegex(ValueError, "Local plugin changes"):
                    updater.ensure_omarchy(True)
                self.assertEqual((target/"keep-this.txt").read_text(),"do not remove")
                duplicate=plugins/"other-player"
                duplicate.mkdir()
                shutil.copyfile(target/"manifest.json", duplicate/"manifest.json")
                with self.assertRaisesRegex(ValueError, "Another Micro-Pandora"):
                    updater.ensure_omarchy(True)
                self.assertEqual(preferences.read_bytes(), saved)

    def test_linux_tar_layout_and_version(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            archive = root / "build.tar.gz"
            manifest = json.dumps({"id": updater.PLUGIN_ID, "version": "1.2.4"}).encode()

            def add(bundle, name, content, mode):
                info = tarfile.TarInfo(name)
                info.size, info.mode = len(content), mode
                bundle.addfile(info, io.BytesIO(content))

            with tarfile.open(archive, "w:gz") as bundle:
                add(bundle, "Micro-Pandora/Micro-Pandora", b"fake exe", 0o755)
                add(bundle, "Micro-Pandora/_internal/assets/manifest.json", manifest, 0o644)
            self.assertTrue(updater.unpack_linux_bundle(archive, root / "payload", "1.2.4").is_dir())
            with self.assertRaisesRegex(ValueError, "does not match"):
                updater.unpack_linux_bundle(archive, root / "wrong", "1.2.3")
            with tarfile.open(archive, "w:gz") as bundle:
                add(bundle, "Micro-Pandora/../../outside", b"bad", 0o644)
            with self.assertRaisesRegex(ValueError, "unexpected layout"):
                updater.unpack_linux_bundle(archive, root / "layout", "1.2.4")
            self.assertFalse((root / "outside").exists())

    @unittest.skipUnless(sys.platform.startswith("linux"), "requires Linux coreutils")
    def test_linux_restart_keeps_previous_bundle_when_the_new_app_cannot_start(self):
        for boots in (True, False):
            with self.subTest(boots=boots), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                old, lock, work = (root / name for name in ("install", "lock", ".micro-pandora-update-fixture"))
                old.mkdir()
                lock.mkdir()
                work.mkdir()
                new = work / "candidate"
                new.mkdir()
                opened = root / "opened"
                (old / "Micro-Pandora").write_text('#!/bin/sh\necho old > "' + str(opened) + '"\n')
                (new / "Micro-Pandora").write_text(
                    '#!/bin/sh\necho new > "' + str(opened) + '"\n'
                    + ('touch "$MICRO_PANDORA_UPDATE_READY"\n' if boots else 'exit 1\n')
                )
                for app in (old, new):
                    (app / "Micro-Pandora").chmod(0o700)
                script = work / "restart.sh"
                script.write_text(updater.LINUX_RESTART)
                process = subprocess.run(["/bin/sh", str(script), "2147483647", str(old),
                                          str(new), str(work), str(lock)], timeout=12)
                self.assertEqual(process.returncode, 0 if boots else 1)
                expected = "new" if boots else "old"
                self.assertIn(expected, (old / "Micro-Pandora").read_text())
                self.assertFalse(lock.exists())
                self.assertFalse(work.exists())

    def test_release_helper_rejects_user_supplied_install_arguments(self):
        result = subprocess.run([ROOT / "helpers/release-update", "install", "1.2.3", "a" * 40],
                                capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 2)
