import hashlib
import json
import tempfile
import unittest
from io import BytesIO
from pathlib import Path
from unittest.mock import Mock

import updates as u


class Updates(unittest.TestCase):
    def setUp(self):
        self.data = b"apk fixture"
        self.asset = dict(
            name=u.ASSET,
            size=len(self.data),
            digest="sha256:" + hashlib.sha256(self.data).hexdigest(),
            browser_download_url=f"https://github.com/{u.REPO}/releases/download/tv-v1.3.1/{u.ASSET}",
        )
        self.release = dict(tag_name="tv-v1.3.1", assets=[self.asset])

    def test_channel(self):
        self.assertEqual(u.choose([self.release], 1030000)[0], 1030100)
        self.assertIsNone(u.choose([self.release], 1030100))
        self.assertIsNone(u.choose([self.release], 1030200))
        for override in (
            dict(draft=True),
            dict(prerelease=True),
            dict(tag_name="v1.3.1"),
            dict(tag_name="tv-v1.3.1-beta"),
        ):
            self.assertIsNone(u.choose([{**self.release, **override}], 0))

    def test_unified_release(self):
        tag = "v1.4.0"
        asset = {
            **self.asset,
            "browser_download_url": f"https://github.com/{u.REPO}/releases/download/{tag}/{u.ASSET}",
        }
        release = dict(tag_name=tag, assets=[asset])
        self.assertEqual(u.choose([self.release, release], 1030800)[0], 1040000)
        self.assertIsNone(u.choose([release], 1040000))

    def test_abi_preference_and_legacy_fallback(self):
        name = u.ASSET.replace(".apk", "-arm64-v8a.apk")
        arm = dict(self.asset, name=name, browser_download_url=self.asset["browser_download_url"].replace(u.ASSET, name))
        self.release["assets"].append(arm)
        self.assertTrue(u.choose([self.release], 0, "arm64-v8a")[1].endswith(name))
        self.assertTrue(u.choose([self.release], 0, "armeabi-v7a")[1].endswith(u.ASSET))
        self.assertTrue(u.choose([self.release], 0)[1].endswith(u.ASSET))

    def test_asset(self):
        for override in (
            dict(name="other.apk"),
            dict(digest=None),
            dict(size=-1),
            dict(size=u.MAX_SIZE + 1),
            dict(browser_download_url="https://example.com"),
        ):
            self.assertIsNone(
                u.choose([{**self.release, "assets": [{**self.asset, **override}]}], 0)
            )

    def test_download(self):
        with tempfile.TemporaryDirectory() as d:
            op = Mock()
            for value in (
                self.data[:-1],
                self.data + b"!",
                b"X" + self.data[1:],
                self.data,
            ):
                op.open.side_effect = [
                    BytesIO(json.dumps([self.release]).encode()),
                    BytesIO(value),
                ]
                if value == self.data:
                    self.assertEqual(u.download(d, 0, op), 1030100)
                    self.assertEqual(
                        (Path(d) / "candidate.apk").read_bytes(), self.data
                    )
                else:
                    with self.assertRaises(ValueError):
                        u.download(d, 0, op)
                    self.assertEqual(list(Path(d).iterdir()), [])

class MirrorUpdates(unittest.TestCase):
    def setUp(self):
        self.apk = b"pinned apk data"
        self.arm = "arm64-v8a"
        self.variant = dict(filename=u.TV_NAMES[self.arm], size=len(self.apk),
                            sha256=hashlib.sha256(self.apk).hexdigest())
        self.manifest = dict(schema=1, package=u.TV_PACKAGE, certificateSha256=u.TV_SIGNER,
                             versionCode=1044900, minSdk=24, tag="tv-v1.4.49",
                             variants={self.arm: self.variant})

    def test_only_exact_compatible_newer_variant(self):
        chosen = u.choose_mirror(self.manifest, 1044800, 24, self.arm)
        self.assertEqual(chosen[1], u.MIRROR + "/releases/tv-v1.4.49/" + self.variant["filename"])
        for installed, sdk, abi in ((1044900, 24, self.arm), (1045000, 24, self.arm),
                                   (0, 23, self.arm), (0, 24, "armeabi-v7a"), (0, 24, "x86_64")):
            self.assertIsNone(u.choose_mirror(self.manifest, installed, sdk, abi))
        no_network = Mock()
        self.assertEqual(u.download_mirror("/unused", 0, 32, "x86_64", no_network), 0)
        no_network.open.assert_not_called()

    def test_manual_refresh_uses_feed_and_keeps_exact_cached_bytes(self):
        with tempfile.TemporaryDirectory() as folder:
            op = Mock()
            op.open.return_value = BytesIO(json.dumps(self.manifest).encode())
            self.assertEqual(u.refresh_mirror(folder, 1044800, 24, self.arm,
                                              1044900, self.variant["sha256"], op), -1044900)
            op.open.assert_called_once()
            self.assertTrue(op.open.call_args.args[0].full_url.endswith("/latest.json"))
            self.assertEqual(list(Path(folder).iterdir()), [])

    def test_refresh_replaces_old_cached_offer_only_with_verified_newer_bytes(self):
        latest = {**self.manifest, "tag": "tv-v1.4.50", "versionCode": 1045000}
        with tempfile.TemporaryDirectory() as folder:
            cached = Path(folder) / "old-offer.apk"
            cached.write_bytes(b"previous verified APK")
            cached_sha = hashlib.sha256(cached.read_bytes()).hexdigest()
            op = Mock()
            op.open.side_effect = [BytesIO(json.dumps(latest).encode()), BytesIO(self.apk)]
            self.assertEqual(u.refresh_mirror(folder, 1044800, 24, self.arm, 1044900, cached_sha, op), 1045000)
            self.assertEqual((Path(folder) / "candidate.apk").read_bytes(), self.apk)
            self.assertEqual(cached.read_bytes(), b"previous verified APK")
            self.assertEqual(op.open.call_count, 2)

    def test_refresh_rejects_older_withdrawn_or_changed_cached_release(self):
        variants = {self.arm: {**self.variant, "sha256": "a" * 64}}
        changed = {**self.manifest, "variants": variants}
        previous = {**self.manifest, "tag": "tv-v1.4.48", "versionCode": 1044800}
        older = {**self.manifest, "tag": "tv-v1.4.47", "versionCode": 1044700}
        # Feed falls behind the valid cached build, has no newer build, or
        # rewrites the exact release's bytes. None may be advertised as latest.
        for installed, manifest in ((1044700, previous), (1044800, older), (1044800, changed)):
            with self.subTest(manifest=manifest), tempfile.TemporaryDirectory() as folder:
                op = Mock()
                op.open.return_value = BytesIO(json.dumps(manifest).encode())
                with self.assertRaises(ValueError):
                    u.refresh_mirror(folder, installed, 24, self.arm, 1044900, self.variant["sha256"], op)
                op.open.assert_called_once()
                self.assertEqual(list(Path(folder).iterdir()), [])

    def test_refresh_failure_leaves_cache_and_no_partial_candidate(self):
        latest = {**self.manifest, "tag": "tv-v1.4.50", "versionCode": 1045000}
        with tempfile.TemporaryDirectory() as folder:
            cached = Path(folder) / "old-offer.apk"
            cached.write_bytes(b"previous verified APK")
            cached_sha = hashlib.sha256(cached.read_bytes()).hexdigest()
            for responses in ([OSError("feed unavailable")],
                              [BytesIO(json.dumps(latest).encode()), BytesIO(b"bad bytes")]):
                op = Mock()
                op.open.side_effect = responses
                with self.assertRaises((OSError, ValueError)):
                    u.refresh_mirror(folder, 1044800, 24, self.arm, 1044900, cached_sha, op)
                self.assertEqual(list(Path(folder).iterdir()), [cached])
                self.assertEqual(cached.read_bytes(), b"previous verified APK")

    def test_malformed_metadata_fails_closed(self):
        for edit in (dict(package="app.other"), dict(certificateSha256="0" * 64), dict(schema=True),
                     dict(tag="../anything"), dict(versionCode=1045000), dict(minSdk=0),
                     dict(variants={"x86": self.variant}), dict(variants={}),
                     dict(variants={self.arm: {**self.variant, "filename": "../private.apk"}}),
                     dict(variants={self.arm: {**self.variant, "sha256": "0"}}),
                     dict(variants={self.arm: {**self.variant, "size": True}})):
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                u.choose_mirror({**self.manifest, **edit}, 0, 24, self.arm)

    def test_bounded_exact_download_and_no_redirect(self):
        with self.assertRaises(ValueError):
            u.NoMirrorRedirects().redirect_request(None, None, 302, None, {},
                                                    u.MIRROR + "/next")
        with tempfile.TemporaryDirectory() as folder:
            op = Mock()
            encoded = json.dumps(self.manifest).encode()
            for bad in (self.apk + b"!", self.apk[:-1], b"x" + self.apk[1:]):
                op.open.side_effect = [BytesIO(encoded), BytesIO(bad)]
                with self.assertRaises(ValueError):
                    u.download_mirror(folder, 0, 24, self.arm, op)
                self.assertEqual(list(Path(folder).iterdir()), [])
            op.open.side_effect = [BytesIO(b" " * 8193)]
            with self.assertRaisesRegex(ValueError, "Oversized"):
                u.download_mirror(folder, 0, 24, self.arm, op)
            op.open.side_effect = [BytesIO(encoded), BytesIO(self.apk)]
            self.assertEqual(u.download_mirror(folder, 0, 24, self.arm, op), 1044900)
            self.assertEqual((Path(folder) / "candidate.apk").read_bytes(), self.apk)
            req = op.open.call_args_list[-2].args[0]
            self.assertEqual(req.full_url, u.MIRROR + "/latest.json")
            self.assertEqual({key for key, _ in req.header_items()}, {"User-agent"})




if __name__ == "__main__":
    unittest.main()
