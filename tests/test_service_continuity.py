"""Test the managed update service without touching devices or a live mirror."""
from contextlib import redirect_stdout
from io import StringIO
import hashlib
import json
import os
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError, URLError

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "portable/tv"))
try:
    import tv_service as service
    if sys.platform != "win32":
        import sync_https_mirror as mirror
        import stage_https_mirror as stage
finally:
    del sys.path[:2]


@unittest.skipIf(sys.platform == "win32", "TV host requires POSIX directory locks")
class ServiceContinuity(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "public"
        self.latest = self.root / "latest.json"
        self.receipt = self.root.parent / "public.verified.json"
        tag = "tv-v1.4.74"
        self.downloads = self.root / "releases" / tag
        self.downloads.mkdir(parents=True)
        self.release = dict(tag_name=tag, draft=False, prerelease=False, published_at="2026-12-26",
                            html_url=f"{stage.GITHUB}/tag/{tag}", assets=[])
        manifest = dict(tag=tag, minSdk=24, schema=1, versionCode=1047400, package=stage.TV_PACKAGE,
                        certificateSha256=stage.TV_SIGNER, variants={})
        for name in mirror.FILES:
            data = name.encode()
            digest = hashlib.sha256(data).hexdigest()
            self.release["assets"].append(dict(name=name, size=len(data), state="uploaded",
                                               digest="sha256:" + digest,
                                               browser_download_url=f"{stage.GITHUB}/download/{tag}/{name}"))
            for abi, filename in stage.TV_NAMES.items():
                if name == filename:
                    (self.downloads / name).write_bytes(data)
                    manifest["variants"][abi] = dict(filename=name, size=len(data), sha256=digest)
        self.latest.write_text(json.dumps(manifest))
        self.now = 1800000000

    def run_sync(self, error=None, rows=None):
        with patch.object(mirror.time, "time", return_value=self.now):
            if error:
                with patch.object(mirror, "build_opener") as factory:
                    factory.return_value.open.side_effect = error
                    return mirror.sync(self.root, Path("tools"), managed=True)
            with patch.object(mirror, "metadata", return_value=rows if rows is not None else [self.release]):
                return mirror.sync(self.root, Path("tools"), managed=True)

    def test_cached_does_not_extend_freshness_and_real_check_renews_it(self):
        self.run_sync()
        start = self.latest.stat().st_mtime
        self.assertEqual(start, self.now)
        self.assertEqual(self.receipt.stat().st_mode & 0o777, 0o600)
        self.now += 1
        self.assertIn("cooldown", self.run_sync(AssertionError("network used too soon")))
        self.now += 900
        self.assertIn("last verified", self.run_sync(URLError("offline")))
        self.assertEqual(self.latest.stat().st_mtime, start)
        self.now += 901
        self.run_sync()
        self.assertEqual(self.latest.stat().st_mtime, self.now)
        self.now += 86401
        with self.assertRaises(ValueError):
            self.run_sync(TimeoutError())
        self.assertEqual(self.latest.stat().st_mtime, start + 1802)

    def test_transient_failures_only_after_successful_verification(self):
        with self.assertRaises(ValueError):
            self.run_sync(URLError("offline"))
        self.run_sync()
        for code, headers in [(403, {"X-RateLimit-Remaining": "0"}), (429, {}), (503, {})]:
            self.now += 901
            self.assertIn("last verified", self.run_sync(HTTPError(mirror.API, code, "", headers, None)))
        for error in [HTTPError(mirror.API, 404, "", {}, None), HTTPError(mirror.API, 403, "", {}, None),
                      URLError(ssl.SSLCertVerificationError("untrusted"))]:
            self.now += 901
            with self.assertRaises(URLError):
                self.run_sync(error)
            with self.assertRaises(ValueError):
                self.run_sync(URLError("outage after failed verification"))
            self.run_sync()

    def test_changed_feed_apk_and_downgrade_rejected(self):
        self.run_sync()
        original = self.latest.read_bytes()
        for value in (original + b" ", original.replace(b"1047400", b"1047300")):
            self.latest.write_bytes(value)
            os.utime(self.latest, (self.now, self.now))
            with self.assertRaises(ValueError):
                self.run_sync(URLError("offline"))
        self.latest.write_bytes(original)
        os.utime(self.latest, (self.now, self.now))
        file = self.downloads / next(iter(stage.TV_NAMES.values()))
        file.write_bytes(b"x" * file.stat().st_size)
        with self.assertRaises(ValueError):
            self.run_sync(URLError("offline"))

    def test_rejected_github_release_blocks_later_offline_install(self):
        self.run_sync()
        self.now += 901
        self.release["assets"][1]["digest"] = "sha256:" + "0" * 64
        with self.assertRaisesRegex(ValueError, "changed bytes"):
            self.run_sync()
        with self.assertRaises(ValueError):
            self.run_sync(URLError("offline"))

    def test_only_page_through_confirmed_release_between_full_scans(self):
        page = [dict(self.release, tag_name="v1.4.62")] * 99 + [self.release]
        with patch.object(mirror, "metadata", side_effect=[page, []]) as fetch:
            self.assertEqual(mirror.latest_release(self.release["tag_name"]), self.release)
            self.assertEqual(fetch.call_count, 1)
        with patch.object(mirror, "metadata", side_effect=[page, []]) as fetch:
            self.assertEqual(mirror.latest_release(), self.release)
            self.assertEqual(fetch.call_count, 2)

    def test_service_never_installs_on_error_or_timeout(self):
        config = self.root.parent / "devices.json"
        config.write_text(json.dumps(dict(mirror=str(self.root), tools="tools")))
        success = Mock(returncode=0, stdout="verified", stderr="")
        failed = Mock(returncode=1, stdout="", stderr="integrity failure")
        for first in [failed, subprocess.TimeoutExpired("sync", 600), success]:
            with patch.object(service.subprocess, "run", side_effect=[first, success]) as run, \
                    redirect_stdout(StringIO()):
                self.assertEqual(service.run(config), 0 if first is success else 1)
                self.assertIn("--managed", run.call_args_list[0].args[0])
                self.assertEqual(run.call_count, 2 if first is success else 1)
