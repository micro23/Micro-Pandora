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


if __name__ == "__main__":
    unittest.main()
