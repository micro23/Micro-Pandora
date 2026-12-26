import base64
import hashlib
import json
import os
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from io import BytesIO

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
try:
    import desktop_freshness as job
finally:
    del sys.path[0]


@unittest.skipIf(sys.platform == "win32", "Desktop refresh runs on POSIX mirror hosts")
class DesktopFreshness(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.feed = self.root / "latest.json"
        self.files = self.root / "releases/v1.4.63"
        self.files.mkdir(parents=True)

        def file(name):
            data = name.encode()
            (self.files / name).write_bytes(data)
            return dict(name=name, size=len(data), digest="sha256:" + hashlib.sha256(data).hexdigest())

        self.updater = runpy.run_path(str(job.HELPER))
        names = ("Micro-Pandora-1.4.63-source.zip", "Micro-Pandora-Omarchy.tar.gz",
                 "Micro-Pandora-Linux-x64.tar.gz", "Micro-Pandora-macOS-arm64.zip",
                 "Micro-Pandora-Windows-x64.exe", "Micro-Pandora-Windows-x64.zip",
                 "SHA256SUMS", "SHA256SUMS-macOS", "SHA256SUMS-Linux-Omarchy")
        assets = [dict(file(name), state="uploaded", browser_download_url=
                       f"https://github.com/micro23/Micro-Pandora/releases/download/v1.4.63/{name}")
                  for name in names]
        self.public = dict(tag_name="v1.4.63", target_commitish="a" * 40, draft=False,
                           published_at="2026-12-26", prerelease=False, assets=assets)
        signed = dict(self.public, schema=1, bundle=file(self.updater["PLUGIN_BUNDLE"]))
        self.body = json.dumps(signed).encode()
        self.raw = json.dumps({"payload": base64.b64encode(self.body).decode(),
                               "signature": base64.b64encode(b"fixture").decode()}).encode()
        self.feed.write_bytes(self.raw)
        self.when = 1800000000
        os.utime(self.feed, (self.when, self.when))
        self.verify = Mock(return_value=True)
        self.updater["verified_mirror"].__globals__["verify_feed_signature"] = self.verify
        self.updater["get_metadata"] = Mock(return_value=self.public)

    def refresh(self):
        with patch.object(job.runpy, "run_path", return_value=self.updater):
            return job.refresh(self.root)

    def test_success_only_touches_verified_feed(self):
        self.public["assets"].reverse()
        self.assertEqual(self.refresh(), "v1.4.63")
        self.assertNotEqual(self.feed.stat().st_mtime, self.when)
        self.assertEqual(self.feed.read_bytes(), self.raw)
        self.verify.assert_called_once_with(self.updater["FEED_CONTEXT"] + self.body, b"fixture")
        self.updater["get_metadata"].assert_called_once_with("/releases/latest")

    def test_rejects_signature_before_contacting_github_and_outage_keeps_timestamp(self):
        self.verify.return_value = False
        with self.assertRaises(ValueError):
            self.refresh()
        self.updater["get_metadata"].assert_not_called()
        self.verify.return_value = True
        self.updater["get_metadata"].side_effect = TimeoutError()
        with self.assertRaises(TimeoutError):
            self.refresh()
        self.assertEqual(self.feed.stat().st_mtime, self.when)

    def test_mismatched_metadata_or_local_bytes(self):
        for edit in (dict(draft=True), dict(prerelease=True), dict(tag_name="v1.4.64"),
                     dict(target_commitish="b" * 40), dict(assets=self.public["assets"][:-1])):
            with patch.dict(self.public, edit), self.assertRaises(ValueError):
                self.refresh()
        for key in ("digest", "size", "state", "browser_download_url"):
            with patch.dict(self.public["assets"][0], {key: "changed"}), self.assertRaises(ValueError):
                self.refresh()
        for name in (self.updater["PLUGIN_BUNDLE"], "SHA256SUMS"):
            path = self.files / name
            path.write_bytes(b"!" * len(name))
            with self.assertRaises(ValueError):
                self.refresh()
            path.write_bytes(name.encode())
        (self.files / "Micro-Pandora-Linux-x64.tar.gz").unlink()
        with self.assertRaises(FileNotFoundError):
            self.refresh()
        self.assertEqual(self.feed.stat().st_mtime, self.when)

    def test_web_check_uses_no_api_and_rejects_wrong_tag_or_checksum(self):
        prefix = "https://github.com/micro23/Micro-Pandora/releases"
        opener = Mock()
        def check(target, data):
            redirect = job.HTTPError(prefix + "/latest", 302, "Found", {"Location": target}, BytesIO())
            opener.open.side_effect = [redirect, BytesIO(data)]
            with patch.object(job, "build_opener", return_value=opener), \
                    patch.object(job.runpy, "run_path", return_value=self.updater):
                return job.refresh(self.root, web=True)
        tag = prefix + "/tag/v1.4.63"
        for candidate, body in [(tag + "0", b"SHA256SUMS"), (tag, b"different")]:
            with self.assertRaises(ValueError):
                check(candidate, body)
            self.assertEqual(self.feed.stat().st_mtime, self.when)
        self.assertEqual(check(tag, b"SHA256SUMS"), "v1.4.63")
        self.updater["get_metadata"].assert_not_called()

    def test_concurrent_publisher_cannot_refresh_unchecked_replacement(self):
        replacement = self.root / "pending"
        replacement.write_bytes(b"new release")
        os.utime(replacement, (self.when, self.when))
        original = os.utime

        def publish(fd, **kwargs):
            self.assertIsInstance(fd, int)
            replacement.replace(self.feed)
            original(fd, **kwargs)

        with patch.object(job.os, "utime", side_effect=publish):
            self.refresh()
        self.assertEqual(self.feed.read_bytes(), b"new release")
        self.assertEqual(self.feed.stat().st_mtime, self.when)
