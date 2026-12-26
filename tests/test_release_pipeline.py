"""Exercise the release gates without GitHub, keys, a live mirror or devices."""
from copy import deepcopy
import hashlib
from io import BytesIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "portable/tv")]
try:
    import check_release as desktop
    if sys.platform != "win32":
        import stage_https_mirror as stage
        import sync_https_mirror as mirror
finally:
    del sys.path[:2]


def release(tag, data):
    return dict(tag_name=tag, target_commitish="a" * 40, id=77, draft=False, prerelease=False,
                html_url=f"{desktop.RELEASES}/tag/{tag}", published_at="2026-12-01T12:00:00Z",
                assets=[dict(name=name, size=len(body), digest="sha256:" + hashlib.sha256(body).hexdigest(),
                             browser_download_url=f"{desktop.RELEASES}/download/{tag}/{name}", state="uploaded")
                        for name, body in data.items()])


def sums(data, names):
    return "".join(f"{hashlib.sha256(data[n]).hexdigest()}  {n}\n" for n in names).encode()


class DesktopGate(unittest.TestCase):
    def test_draft_and_public_assets_match_legacy_and_current_clients(self):
        files = ("Micro-Pandora-1.4.61-source.zip", "Micro-Pandora-Linux-x64.tar.gz",
                 "Micro-Pandora-Omarchy.tar.gz", "Micro-Pandora-Windows-x64.exe",
                 "Micro-Pandora-Windows-x64.zip", "Micro-Pandora-macOS-arm64.zip")
        data = {n: n.encode() for n in files}
        data["SHA256SUMS"] = sums(data, files)
        data["SHA256SUMS-macOS"] = sums(data, files[-1:])
        data["SHA256SUMS-Linux-Omarchy"] = sums(data, files[1:3])
        row = release("v1.4.61", data)
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)
            for name in data.keys() - set(files):
                (folder / name).write_bytes(data[name])

            def check(value, previous=None):
                desktop.check(value, "v1.4.61", "a" * 40, folder, previous=previous)

            check(row)
            draft = dict(row, draft=True)
            check(draft, "v1.4.60")
            with self.assertRaises(ValueError):
                check(draft, "v1.4.61")
            for override in (dict(assets=[]), dict(prerelease=True), dict(target_commitish="b" * 40),
                             dict(tag_name="tv-v1.4.61"), dict(assets=row["assets"] * 2)):
                with self.assertRaises(ValueError):
                    check(dict(draft, **override), "v1.4.60")
            for item in row["assets"]:
                with self.subTest(item["name"]), self.assertRaises(ValueError):
                    check(dict(draft, assets=[a for a in row["assets"] if a != item]), "v1.4.60")
            row["assets"][0]["digest"] = "sha256:" + "1" * 64
            with self.assertRaisesRegex(ValueError, "digests"):
                check(row)


@unittest.skipIf(sys.platform == "win32", "POSIX mirror uses an advisory directory lock")
class TVMirror(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "public"
        self.root.mkdir()
        self.latest = self.root / "latest.json"
        self.data = {name: name.encode() for name in mirror.APKS}
        self.data["SHA256SUMS"] = sums(self.data, mirror.APKS)
        self.release = release("tv-v1.4.72", self.data)
        self.badging = ("package: name='org.micro23.micropandora.tv32' versionCode='1047200' "
                        "versionName='1.4.72-tv'\nminSdkVersion:'24'\n")
        self.signer = stage.TV_SIGNER

    def tool(self, exe, *args):
        if exe.name == "apksigner":
            return f"Signer #1 certificate SHA-256 digest: {self.signer}\n"
        filename = Path(args[-1]).name
        abis = [a for a, f in stage.TV_NAMES.items() if f == filename or filename == stage.ASSET]
        return self.badging + "native-code: " + " ".join(repr(a) for a in abis) + "\n"

    def sync(self, **kwargs):
        def open_file(req, timeout):
            return BytesIO(self.data[req.full_url.split("/")[-1]])

        with patch.object(mirror, "latest_release", return_value=self.release), \
                patch.object(mirror, "metadata", return_value=self.release), \
                patch.object(stage, "read_tool", side_effect=self.tool), \
                patch.object(mirror, "build_opener") as opener:
            opener.return_value.open.side_effect = open_file
            return mirror.sync(self.root, Path("tools"), **kwargs)

    def test_paging_numeric_order_and_stable_channel(self):
        first = [dict(self.release, tag_name="v1.8.50")] * 98
        first += [release("tv-v1.4.9", self.data), dict(self.release, draft=True)]
        second = [dict(self.release, tag_name="tv-v1.4.73", prerelease=True), self.release]
        with patch.object(mirror, "metadata", side_effect=[first, second]):
            self.assertIs(mirror.latest_release(), self.release)

    def test_dry_run_promote_and_recheck_unchanged(self):
        self.sync(dry_run=True)
        self.assertFalse(list(self.root.iterdir()))
        self.sync()
        current = json.loads(self.latest.read_text())
        self.assertEqual(current["versionCode"], 1047200)
        for abi in stage.TV_NAMES:
            self.assertTrue(stage.choose_mirror(current, 1047100, 24, abi))
        with patch.object(mirror, "get_assets") as download:
            self.assertIn("already current", self.sync())
            download.assert_not_called()
        self.data[next(iter(stage.TV_NAMES.values()))] = b"modified"
        self.release = release("tv-v1.4.72", self.data)
        with self.assertRaisesRegex(ValueError, "changed bytes"):
            self.sync()

    def test_partial_or_invalid_release_keeps_prior_feed(self):
        self.sync()
        old = json.loads(self.latest.read_text())
        old.update(tag="tv-v1.4.71", versionCode=1047100)
        self.latest.write_text(json.dumps(old))
        original = deepcopy(self.release)
        for field, value in (("signer", "0" * 64), ("badging", self.badging.replace("24", "25")),
                             ("badging", self.badging.replace("1.4.72-tv", "1.4.76-tv"))):
            with patch.object(self, field, value), self.assertRaises(ValueError):
                self.sync()
        self.release["assets"].pop()
        with self.assertRaises(ValueError):
            self.sync()
        self.release = original
        self.assertEqual(json.loads(self.latest.read_text()), old)
        # A previous attempt put APKs in place, but not latest.json.
        self.sync()
        self.assertEqual(json.loads((self.root.parent / "public.previous.json").read_text()), old)
        self.assertEqual(json.loads(self.latest.read_text())["tag"], "tv-v1.4.72")
        self.release = release("tv-v1.4.70", self.data)
        with self.assertRaisesRegex(ValueError, "newer"):
            self.sync()

    def test_wrong_checksum_universal_abi_or_truncated_download_fails_closed(self):
        self.data["SHA256SUMS"] = b"bad sums"
        self.release = release("tv-v1.4.72", self.data)
        with self.assertRaisesRegex(ValueError, "SHA256SUMS"):
            self.sync()
        self.data["SHA256SUMS"] = sums(self.data, mirror.APKS)
        self.release = release("tv-v1.4.72", self.data)
        with patch.object(self, "badging", self.badging + "native-code: 'x86'\n"), self.assertRaises(ValueError):
            self.sync()
        self.data[stage.ASSET] = b"short"
        with self.assertRaisesRegex(ValueError, "size"):
            self.sync()
        self.assertFalse(self.latest.exists())
