"""Exercise the shipped feed verifier with throwaway, offline release data."""
import base64
import ctypes
from email.utils import formatdate
import hashlib
import importlib.machinery
import importlib.util
import io
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("release_update", str(ROOT / "helpers/release-update"))
updater = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(updater)


def release(version="1.4.62"):
    tag = "v" + version

    def file(name):
        data = name.encode()
        return {"name": name, "size": len(data), "digest": "sha256:" + hashlib.sha256(data).hexdigest()}

    names = (updater.MAC_ZIP, updater.MAC_SUMS, updater.LINUX_ARCHIVE, "Micro-Pandora-Windows-x64.zip",
             "Micro-Pandora-Windows-x64.exe", "Micro-Pandora-Omarchy.tar.gz", "SHA256SUMS",
             "SHA256SUMS-Linux-Omarchy", f"Micro-Pandora-{version}-source.zip")
    url = "https://github.com/micro23/Micro-Pandora/releases/download/" + tag + "/"
    return {"tag_name": tag, "draft": False, "prerelease": False, "schema": 1,
            "target_commitish": "a" * 40, "published_at": "2026-12-22T12:00:00Z",
            "assets": [dict(file(name), state="uploaded", browser_download_url=url + name) for name in names],
            "bundle": file(updater.PLUGIN_BUNDLE)}


@unittest.skipUnless(sys.platform in ("darwin", "linux") and Path("/usr/bin/openssl").is_file(),
                     "requires the macOS or Linux system OpenSSL executable")
class FeedVerificationTests(unittest.TestCase):
    @classmethod
    def openssl(cls, *args, content=b""):
        return subprocess.run(["/usr/bin/openssl", *args], input=content, capture_output=True, check=True,
                              env={"PATH": "/usr/bin:/bin"}, timeout=45).stdout

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.key = Path(directory.name) / "ephemeral.pem"
        cls.openssl("genrsa", "-out", cls.key, "3072")
        cls.public = cls.openssl("rsa", "-in", cls.key, "-pubout")

    def setUp(self):
        self.enterContext(patch.object(updater, "FEED_PUBLIC", self.public))
        self.enterContext(patch.object(updater, "__file__", str(self.key.parent / "release_update.py")))

    def sign(self, row, context=updater.FEED_CONTEXT):
        payload = json.dumps(row, separators=(",", ":")).encode()
        signature = self.openssl("dgst", "-sha256", "-sign", self.key, content=context + payload)
        return json.dumps({"payload": base64.b64encode(payload).decode(),
                           "signature": base64.b64encode(signature).decode()}).encode()

    def test_native_verifier_and_full_mirror_check(self):
        row = release()
        envelope = self.sign(row)
        self.assertEqual(updater.verified_mirror(envelope), row)
        response = io.BytesIO(envelope)
        response.headers = {"Date": formatdate(usegmt=True), "Last-Modified": formatdate(usegmt=True)}
        with patch.object(updater, "build_opener") as opener:
            opener.return_value.open.return_value = response
            offered = updater.latest_release()
            self.assertEqual(offered, dict(row, _verified_mirror=True, _mirror_stale=False))
            opener.return_value.open.assert_called_once()

    def test_requires_exact_signed_bytes_and_channel(self):
        valid = json.loads(self.sign(release()))
        changed = json.loads(base64.b64decode(valid["payload"]))
        changed["assets"][0]["size"] += 1
        altered = base64.b64encode(json.dumps(changed).encode()).decode()
        for envelope in (self.sign(release(), context=b"other channel\n"), json.dumps(dict(valid, payload=altered)),
                         json.dumps(dict(valid, signature=valid["signature"][:-4])), json.dumps(dict(valid, payload="!")),
                         b'{}', b'null', b'no json', b'X' * (updater.MAX_MIRROR_METADATA + 1)):
            with self.subTest(length=len(envelope)), self.assertRaises(ValueError):
                updater.verified_mirror(envelope)

    def test_even_signed_metadata_must_be_a_complete_stable_release(self):
        row = release()
        assets = row["assets"]
        for bad in (dict(row, draft=True), dict(row, prerelease=True), dict(row, schema=True),
                    dict(row, schema=2), dict(row, tag_name="tv-v1.4.62"), dict(row, target_commitish="main"),
                    dict(row, published_at=None), dict(row, assets=assets[:-1]),
                    dict(row, assets=assets[:-1] + [assets[0]]),
                    dict(row, assets=[dict(assets[0], browser_download_url="https://example.invalid")] + assets[1:]),
                    dict(row, assets=[dict(assets[0], size=True)] + assets[1:]),
                    dict(row, bundle=dict(row["bundle"], digest="invalid")),
                    dict(row, bundle=dict(row["bundle"], name="../plugin.bundle")), release("1.4.51")):
            with self.subTest(tag=bad["tag_name"]), self.assertRaises(ValueError):
                updater.verified_mirror(self.sign(bad))

    def test_signed_older_release_cannot_replace_installed_bundles(self):
        older = updater.verified_mirror(self.sign(release()))
        app = Path(self.enterContext(tempfile.TemporaryDirectory())) / "Micro-Pandora.app"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": updater.PLUGIN_ID, "CFBundleShortVersionString": "1.4.63", "CFBundleVersion": "1.4.63",
        }))
        info = app / "_internal/assets/manifest.json"
        info.parent.mkdir(parents=True)
        info.write_text(json.dumps({"id": updater.PLUGIN_ID, "version": "1.4.63"}))
        with patch.object(updater.sys, "executable", str(app / "Contents/MacOS/Micro-Pandora")), \
                patch.object(updater.platform, "machine", return_value="arm64"), \
                patch.object(updater, "linux_install_root", return_value=app), \
                patch.object(updater, "download_asset") as download:
            for install in (updater.install_macos, updater.install_linux):
                with self.assertRaisesRegex(ValueError, "already at or newer"):
                    install(older)
            download.assert_not_called()

    def test_signed_omarchy_bundle_imports_only_the_checked_commit_offline(self):
        folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        remote = folder / "repo"
        remote.mkdir()

        def git(path, *args):
            return subprocess.run(["git", "-C", str(path), "-c", "core.hooksPath=/dev/null", *args],
                                  capture_output=True, check=True, timeout=15).stdout

        git(remote, "init", "-q")
        git(remote, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
            "commit", "--no-gpg-sign", "--allow-empty", "-m", "checked")
        row = release()
        git(remote, "tag", row["tag_name"])
        ref = "refs/tags/" + row["tag_name"]
        row["target_commitish"] = git(remote, "rev-parse", "HEAD").decode().strip()
        archive = folder / updater.PLUGIN_BUNDLE
        git(remote, "bundle", "create", str(archive), ref)
        data = archive.read_bytes()
        row["bundle"].update(size=len(data), digest="sha256:" + hashlib.sha256(data).hexdigest())
        checked = dict(updater.verified_mirror(self.sign(row)), _verified_mirror=True)
        for retry in (False, True):
            destination = folder / ("retry" if retry else "first")
            destination.mkdir()
            git(destination, "init", "-q")
            fetches = []

            def offline(*args):
                if args[0] == "fetch":
                    fetches.append(args)
                    self.assertEqual(args[-2:], (updater.OMARCHY_ORIGIN, ref))
                    return git(destination, "fetch", "--no-tags", str(remote), ref)
                return git(destination, *args)

            with patch.object(updater, "build_opener") as opener:
                fetch = opener.return_value.open
                fetch.return_value = io.BytesIO(b"wrong" if retry else data)
                selected = updater.fetch_stable_plugin(offline, "1.4.62", checked)
                self.assertEqual(selected, row["target_commitish"])
                self.assertEqual(len(fetches), int(retry))
                fetch.assert_called_once()
                self.assertEqual(fetch.call_args.args[0].full_url,
                                 updater.MIRROR + "/releases/v1.4.62/" + updater.PLUGIN_BUNDLE)

    @unittest.skipUnless(sys.platform == "linux", "the packaged Linux path uses OpenSSL EVP")
    def test_embedded_linux_verifier_uses_real_evp_without_a_cli(self):
        try:
            library = ctypes.CDLL("libcrypto.so.3")
        except OSError:
            self.skipTest("OpenSSL 3 unavailable")
        signed, wrong_channel = self.sign(release()), self.sign(release(), context=b"other channel\n")
        with patch.object(sys, "frozen", True, create=True), patch.object(sys, "_MEIPASS", "/app", create=True), \
                patch.object(ctypes, "CDLL", return_value=library) as loaded, patch.object(subprocess, "run") as cli:
            self.assertEqual(updater.verified_mirror(signed), release())
            loaded.assert_called_once_with("/app/libcrypto.so.3")
            with self.assertRaises(ValueError):
                updater.verified_mirror(wrong_channel)
            cli.assert_not_called()
