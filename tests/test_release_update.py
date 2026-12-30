import copy
from email.utils import formatdate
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
from urllib.error import HTTPError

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


class MirrorTests(unittest.TestCase):
    now = 1800000000

    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(updater, "__file__", str(self.root / "release_update.py")))
        self.offer = mac_release("v1.4.80", prerelease=False)
        self.payload = b"checked release bytes"
        self.asset = self.offer["assets"][0]
        self.asset.update(size=len(self.payload), digest="sha256:" + hashlib.sha256(self.payload).hexdigest())
        self.mirror_asset = updater.MIRROR + "/releases/v1.4.80/" + updater.MAC_ZIP
        self.enterContext(patch.object(updater.time, "time", return_value=self.now))
        self.opener = self.enterContext(patch.object(updater, "build_opener"))
        self.fetch = self.opener.return_value.open
        self.verify = self.enterContext(patch.object(updater, "verified_mirror", return_value=self.offer))

    def feed(self, age=0, data=b"signed envelope"):
        response = io.BytesIO(data)
        response.headers = {"Date": formatdate(self.now, usegmt=True),
                            "Last-Modified": formatdate(self.now - age, usegmt=True)}
        return response

    def urls(self):
        return [args.args[0].full_url for args in self.fetch.call_args_list]

    def test_fresh_verified_mirror_needs_no_github_api_calls(self):
        for platform, cpu in (("darwin", "arm64"), ("linux", "x86_64"), ("win32", "AMD64")):
            with self.subTest(platform=platform), patch.object(updater.sys, "platform", platform), \
                    patch.object(updater.platform, "machine", return_value=cpu), \
                    patch.object(updater, "linux_install_root", return_value=None):
                self.fetch.reset_mock()
                self.fetch.side_effect = [self.feed()]
                release = updater.latest_desktop_release()
                self.assertTrue(release["_verified_mirror"])
                self.assertFalse(release["_mirror_stale"])
                self.assertEqual(self.urls(), [updater.MIRROR + "/latest.json"])
                self.assertIsInstance(self.opener.call_args.args[0], updater.FixedOrigin)
                self.verify.assert_called_with(b"signed envelope")

    def test_invalid_or_stale_mirror_falls_back_to_bounded_github_metadata(self):
        github = mac_release("v1.4.81", prerelease=False)
        github.update(_verified_mirror=True, _mirror_stale=False)
        missing_date = self.feed()
        missing_date.headers = {}
        for response in (TimeoutError(), self.feed(data=b"x" * 65537), missing_date,
                         self.feed(age=updater.MIRROR_MAX_AGE + 1), self.feed(age=-3600), self.feed(data=b"forged")):
            with self.subTest(response=response):
                self.verify.side_effect = None
                if isinstance(response, io.BytesIO) and response.getvalue() == b"forged":
                    self.verify.side_effect = ValueError("Bad signature")
                self.fetch.reset_mock()
                self.fetch.side_effect = [response, io.BytesIO(json.dumps([github]).encode())]
                release = updater.latest_macos_release()
                self.assertEqual(release["tag_name"], "v1.4.81")
                self.assertNotIn("_verified_mirror", release)
                self.assertNotIn("_mirror_stale", release)
                self.assertEqual(self.urls(), [updater.MIRROR + "/latest.json",
                                               updater.API + "/releases?per_page=30&page=1"])

    def test_stale_signed_offer_when_github_is_unavailable_requires_an_upgrade(self):
        info = self.root / "assets/manifest.json"
        info.parent.mkdir()
        for status in (403, 429, 503, None):
            for installed in ("1.4.79", "1.4.80", "1.4.81"):
                with self.subTest(status=status, installed=installed):
                    info.write_text(json.dumps({"id": updater.PLUGIN_ID, "version": installed}))
                    error = HTTPError(updater.API, status, "Unavailable", {}, None) if status else TimeoutError()
                    self.fetch.reset_mock()
                    self.fetch.side_effect = [self.feed(age=2 * updater.MIRROR_MAX_AGE), error]
                    if installed == "1.4.79":
                        release = updater.latest_release()
                        self.assertEqual(release["tag_name"], self.offer["tag_name"])
                        self.assertTrue(release["_verified_mirror"] and release["_mirror_stale"])
                    else:
                        with self.assertRaises(OSError):
                            updater.latest_release()
                    self.assertEqual(self.fetch.call_count, 2)

    def test_same_tag_cannot_switch_commit_or_digest_during_stale_recheck(self):
        self.offer["target_commitish"] = "a" * 40
        changed = copy.deepcopy(self.offer)
        changed["assets"][0]["digest"] = "sha256:" + "b" * 64
        for row in (changed, dict(self.offer, target_commitish="b" * 40)):
            self.fetch.side_effect = [self.feed(age=90000), io.BytesIO(json.dumps(row).encode())]
            with self.assertRaisesRegex(ValueError, "changed"):
                updater.latest_release()
        self.fetch.side_effect = [self.feed(age=90000), io.BytesIO(json.dumps(self.offer).encode())]
        self.assertTrue(updater.latest_release()["_verified_mirror"])

    def test_even_a_fresh_mirror_behind_the_local_build_checks_github(self):
        info = self.root / "assets/manifest.json"
        info.parent.mkdir()
        info.write_text(json.dumps({"id": updater.PLUGIN_ID, "version": "1.4.81"}))
        online = mac_release("v1.4.82", prerelease=False)
        self.fetch.side_effect = [self.feed(), io.BytesIO(json.dumps(online).encode())]
        self.assertEqual(updater.latest_release(), online)

    def test_two_origin_failure_retries_later_instead_of_claiming_current(self):
        self.verify.side_effect = ValueError("Bad signature")
        self.fetch.side_effect = [self.feed(), HTTPError(updater.API, 429, "Too many requests", {}, None)]
        with self.assertRaises(HTTPError):
            updater.latest_release()
        self.assertEqual(self.fetch.call_count, 2)

    def test_download_fallback_in_both_directions_pins_the_same_asset(self):
        destination = self.root / "release.zip"
        for verified in (False, True):
            for failure in (OSError("Outage"), io.BytesIO(b"short"), io.BytesIO(b"X" * len(self.payload)),
                            io.BytesIO(self.payload + b"extra")):
                with self.subTest(verified=verified, failure=failure):
                    self.fetch.reset_mock()
                    self.fetch.side_effect = [failure, io.BytesIO(self.payload)]
                    updater.download_asset(dict(self.offer, _verified_mirror=verified), updater.MAC_ZIP, destination)
                    self.assertEqual(destination.read_bytes(), self.payload)
                    urls = [self.mirror_asset, self.asset["browser_download_url"]]
                    self.assertEqual(self.urls(), urls if verified else urls[::-1])
                    handlers = [type(c.args[0]) for c in self.opener.call_args_list[-2:]]
                    expected = [updater.FixedOrigin, updater.ReleaseRedirect]
                    self.assertEqual(handlers, expected if verified else expected[::-1])

    def test_corruption_at_both_origins_never_overwrites_previous_verified_file(self):
        destination = self.root / "cached.zip"
        destination.write_bytes(b"previous")
        self.fetch.side_effect = [io.BytesIO(b"short"), io.BytesIO(b"X" * len(self.payload))]
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            updater.download_asset(dict(self.offer, _verified_mirror=True), updater.MAC_ZIP, destination)
        self.assertEqual(destination.read_bytes(), b"previous")
        self.assertEqual(list(self.root.iterdir()), [destination])

    def test_untrusted_redirects_and_asset_paths_do_not_reach_network(self):
        for host in ("http://github.com", "https://github.com:8443", "https://user@github.com",
                     "https://github.com.example.invalid", "https://example.invalid"):
            self.assertIsNone(updater.ReleaseRedirect().redirect_request(None, None, 302, "", {}, host))
        for name in ("../other", "/other", "bad?query", "..", "https://example.invalid"):
            with self.assertRaises(ValueError):
                updater.download_mirror_asset(self.offer, name, self.root / "test", len(self.payload), self.asset["digest"])
        self.fetch.assert_not_called()


class ReleaseUpdateTests(unittest.TestCase):
    def test_mac_install_requires_a_live_player_before_retiring_backup(self):
        for healthy in (False, True):
            with self.subTest(healthy=healthy), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                app, backup, work = (root / name for name in ("My Player.app", "previous", "stage"))
                work.mkdir()
                replacement = work / "replacement"
                app.write_text("old")
                replacement.write_text("new")
                # Exercise the real shell moves with a local LaunchServices stand-in.
                fake = root / "open"
                fake.write_text("#!/bin/sh\n" + ('[ "$1" = -n ] && touch "$5"\n' if healthy else "exit 0\n"))
                fake.chmod(0o700)
                script = updater.MAC_INSTALL_SCRIPT.replace("/usr/bin/open", f'"{fake}"').replace(
                    "--update-ready=$temp/ready", "$temp/ready")
                result = subprocess.run(["/bin/sh", "-c", script, "fixture", "99999999", app, replacement,
                                         backup, work], timeout=8)
                self.assertEqual(result.returncode, 0 if healthy else 1)
                self.assertEqual(app.read_text(), "new" if healthy else "old")
                self.assertFalse(backup.exists())

    def setUp(self):
        # Exercise the GitHub and offline installer paths without contacting a live mirror.
        self.enterContext(patch.object(updater, "mirror_release", side_effect=OSError("Offline mirror")))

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
        with patch.object(updater, "get_metadata", side_effect=[tv, first + [newest]]) as get:
            self.assertIs(updater.latest_release(), newest)
            self.assertEqual(get.call_count, 2)
        with patch.object(updater, "get_metadata", side_effect=[tv, [tv] * 30]) as get:
            with self.assertRaisesRegex(ValueError, "stable desktop"):
                updater.latest_release()
            self.assertEqual(get.call_count, 2)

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
                opener.return_value.open.side_effect = [io.BytesIO(b"dat"), io.BytesIO(b"dat")]
                with self.assertRaisesRegex(ValueError, "unexpected size"):
                    updater.download_asset(release, name, work / "linux.tar.gz")

    def test_only_apple_silicon_desktop_selects_highest_eligible_mac_release(self):
        valid = mac_release("v1.4.57")
        newer = mac_release("v1.10.1", prerelease=False)
        first = [mac_release("v1.4.52"), mac_release("tv-v2.0.0"), mac_release("v3.0.0-rc.1"),
                 mac_release("v4.0.0", draft=True), mac_release("v1.4.51"),
                 {"tag_name": "v5.0.0", "prerelease": True, "draft": False, "assets": [{"name": "win.exe"}]}]
        first += [{}] * (10 - len(first))
        with patch.object(updater, "get_metadata", return_value=first + [valid, newer]) as feed, \
                patch.object(updater.sys, "platform", "darwin"), \
                patch.object(updater.platform, "machine", return_value="arm64"):
            self.assertIs(updater.latest_desktop_release(), newer)
            feed.assert_called_once_with("/releases?per_page=30&page=1", max_size=6 * updater.MAX_METADATA)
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
            http.open.side_effect = [io.BytesIO(b"x" * len(fixture)), io.BytesIO(b"x" * len(fixture))]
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
                self.assertIn("omarchy restart shell", relaunch[0][2])
                self.assertIn("omarchy shell shell reloadPlugins", relaunch[0][2])
                self.assertIn('omarchy shell shell summon "$1"', relaunch[0][2])
                self.assertEqual(relaunch[0][-1], updater.PLUGIN_ID)

    def test_validate_omarchy_plugin_rejects_portable_only_ui_properties(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            qml_dir = root / "qml-1.1.1"
            qml_dir.mkdir()
            (root / "manifest.json").write_text(json.dumps({
                "id": updater.PLUGIN_ID,
                "version": "1.4.74",
                "entryPoints": {"panel": "qml-1.1.1/Panel.qml"},
            }))
            (qml_dir / "Panel.qml").write_text("import QtQuick\nItem { }\n")
            (qml_dir / "TransportButton.qml").write_text("import QtQuick\nOpticalGlyph {\n  centerInk: true\n}\n")
            with patch.object(updater.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)):
                self.assertFalse(updater.validate_omarchy_plugin(root))
                (qml_dir / "TransportButton.qml").write_text("import QtQuick\nOpticalGlyph {\n  text: \"x\"\n}\n")
                self.assertTrue(updater.validate_omarchy_plugin(root))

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
