from email.utils import formatdate
import hashlib
import json
import tempfile
import time
import unittest
from urllib.error import HTTPError
from io import BytesIO
from pathlib import Path
from unittest.mock import Mock, patch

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

    def test_every_supported_sdk_selects_only_its_own_arm_package(self):
        variants = {abi: dict(self.variant, filename=name) for abi, name in u.TV_NAMES.items()}
        manifest = dict(self.manifest, variants=variants)
        for sdk in range(24, 38):
            for abi, name in u.TV_NAMES.items():
                with self.subTest(sdk=sdk, abi=abi):
                    chosen = u.choose_mirror(manifest, 0, sdk, abi)
                    self.assertTrue(chosen[1].endswith("/" + name))
                    self.assertIsNone(u.choose_mirror(dict(manifest, minSdk=sdk + 1), 0, sdk, abi))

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


class ResilientUpdates(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.abi = "armeabi-v7a"
        self.name = u.TV_NAMES[self.abi]
        self.data = b"fixture of fully verified bytes"
        self.sha = hashlib.sha256(self.data).hexdigest()
        self.mirror, self.public = Mock(), Mock()
        self.part = self.folder / ("update-" + self.sha + ".part")
        self.candidate = self.folder / "candidate.apk"

    def feed(self, patch=73, **edit):
        variant = dict(filename=self.name, size=len(self.data), sha256=self.sha)
        row = dict(schema=1, package=u.TV_PACKAGE, certificateSha256=u.TV_SIGNER,
                   versionCode=1040000 + patch * 100, minSdk=24, tag=f"tv-v1.4.{patch}",
                   variants={self.abi: variant})
        return BytesIO(json.dumps({**row, **edit}).encode())

    def release(self, patch=73, **edit):
        tag = f"tv-v1.4.{patch}"
        asset = dict(name=self.name, size=len(self.data), digest="sha256:" + self.sha,
                     state="uploaded",
                     browser_download_url=f"https://github.com/{u.REPO}/releases/download/{tag}/{self.name}")
        return dict(tag_name=tag, draft=False, prerelease=False, assets=[{**asset, **edit}])

    def page(self, *releases):
        return BytesIO(json.dumps(releases).encode())

    def run_update(self, cached=0, sha="", stop=None, size=None, explicit=False):
        if size is None:
            size = len(self.data) if cached else 0
        return u.refresh_release(self.folder, 1047200, 28, self.abi, cached, sha,
                                 size, stop, self.mirror, self.public, explicit=explicit)

    def fresh(self, patch=73, elapsed=300, age=0, **edit):
        response = self.feed(patch, **edit)
        now = int(time.time())
        response.headers = {"Date": formatdate(now, usegmt=True), "Age": str(age),
                            "Last-Modified": formatdate(now - elapsed, usegmt=True)}
        return response

    @staticmethod
    def limited(code, **headers):
        return HTTPError(u.API, code, "Rate limited", headers, BytesIO())

    def test_current_mirror_skips_api_for_check_cache_and_download(self):
        self.mirror.open.side_effect = [self.fresh(72), self.fresh(), self.fresh(), BytesIO(self.data)]
        self.assertEqual(self.run_update(), 0)
        self.assertEqual(self.run_update(1047300, self.sha), -1047300)
        self.assertEqual(self.run_update(), 1047300)
        self.assertEqual(self.candidate.read_bytes(), self.data)
        self.public.open.assert_not_called()

    def test_explicit_rechecks_even_when_mirror_fresh(self):
        self.mirror.open.side_effect = [self.fresh(72)]
        self.public.open.side_effect = [self.page(self.release(74)), BytesIO(self.data)]
        self.assertEqual(self.run_update(explicit=True), 1047400)
        self.assertEqual(self.public.open.call_args_list[0].args[0].full_url, u.API)

    def test_stale_incomplete_old_or_malformed_freshness_checks_api(self):
        malformed = self.fresh(72)
        malformed.headers["Last-Modified"] = "invalid"
        missing = self.fresh(72)
        del missing.headers["Date"]
        stale_wall_clock = self.fresh(72)
        stale_wall_clock.headers = dict.fromkeys(("Last-Modified", "Date"),
                                                 formatdate(time.time() - 86400, usegmt=True))
        other = "arm64-v8a"
        variant = dict(filename=u.TV_NAMES[other], size=len(self.data), sha256=self.sha)
        for response in (self.fresh(71), self.fresh(72, elapsed=u.MIRROR_MAX_AGE + 5),
                         self.fresh(72, elapsed=-60), self.fresh(72, age=u.MIRROR_MAX_AGE),
                         self.fresh(72, age=-1), self.fresh(73, variants={other: variant}),
                         stale_wall_clock, missing, malformed, self.feed(72)):
            self.mirror.open.side_effect = [response]
            self.public.open.side_effect = [self.page(self.release()), BytesIO(self.data)]
            self.assertEqual(self.run_update(), 1047300)
            self.assertEqual(self.candidate.read_bytes(), self.data)
            self.candidate.unlink()

    def test_fresh_mirror_behind_verified_cache_requires_confirmation(self):
        self.mirror.open.side_effect = [self.fresh(72)]
        self.public.open.side_effect = [self.page(self.release())]
        self.assertEqual(self.run_update(1047300, self.sha), -1047300)
        self.assertEqual(self.public.open.call_count, 1)

    def test_rate_limited_mirror_download_uses_exact_official_asset_without_api(self):
        for code in (403, 429, 503):
            self.mirror.open.side_effect = [self.fresh(), self.limited(code)]
            self.public.open.side_effect = [BytesIO(self.data)]
            self.assertEqual(self.run_update(), 1047300)
            self.assertEqual(self.public.open.call_args.args[0].full_url,
                             self.release()["assets"][0]["browser_download_url"])
            self.assertEqual(self.candidate.read_bytes(), self.data)
            self.candidate.unlink()

    def test_github_download_can_use_mirror_despite_manifest_outage(self):
        for code in (403, 429, 503):
            self.mirror.open.side_effect = [self.limited(code), BytesIO(self.data)]
            self.public.open.side_effect = [self.page(self.release()), self.limited(code)]
            self.assertEqual(self.run_update(), 1047300)
            self.assertEqual(self.mirror.open.call_args.args[0].full_url,
                             f"{u.MIRROR}/releases/tv-v1.4.73/{self.name}")
            self.assertEqual(self.candidate.read_bytes(), self.data)
            self.candidate.unlink()

    def test_rate_limited_api_respects_retry_and_does_not_block_assets(self):
        for code, headers in ((403, {"X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1900000600"}),
                              (429, {"Retry-After": "600"})):
            self.mirror.open.side_effect = [self.feed(), self.limited(403), self.feed(72), self.feed(72)]
            self.public.open.side_effect = [self.limited(code, **headers), BytesIO(self.data),
                                            self.page(self.release(72))]
            with patch("updates.time.time", return_value=1900000000):
                self.assertEqual(self.run_update(), 1047300)
            self.assertEqual(self.public.open.call_args.args[0].full_url,
                             self.release()["assets"][0]["browser_download_url"])
            self.candidate.unlink()
            with patch("updates.time.time", return_value=1900000599):
                self.assertEqual(self.run_update(), 0)
            with patch("updates.time.time", return_value=1900000601):
                self.assertEqual(self.run_update(), 0)
            self.assertEqual(self.public.open.call_args.args[0].full_url, u.API)
            self.assertEqual(list(self.folder.iterdir()), [])

    def test_no_current_source_never_claims_success(self):
        self.mirror.open.side_effect = [self.fresh(71), self.limited(429)]
        self.public.open.side_effect = [self.limited(429)]
        with self.assertRaises(HTTPError):
            self.run_update()
        with self.assertRaises(BlockingIOError):
            self.run_update()
        self.assertEqual(self.public.open.call_count, 1)
        self.assertFalse(self.candidate.exists())

    def test_first_party_fallback_requires_same_verified_bytes(self):
        self.mirror.open.side_effect = [self.fresh(), self.limited(403)]
        self.public.open.side_effect = [BytesIO(b"!" + self.data[1:])]
        with self.assertRaisesRegex(ValueError, "verification failed"):
            self.run_update()
        self.assertFalse(self.candidate.exists())
        self.assertFalse(self.part.exists())

    def test_invalid_resume_offset_restarts_at_other_host_without_range(self):
        self.part.write_bytes(self.data[:5])
        self.mirror.open.side_effect = [self.fresh(), self.limited(416)]
        self.public.open.side_effect = [BytesIO(self.data)]
        self.assertEqual(self.run_update(), 1047300)
        self.assertEqual(self.mirror.open.call_args.args[0].get_header("Range"), "bytes=5-")
        self.assertIsNone(self.public.open.call_args.args[0].get_header("Range"))
        self.assertEqual(self.candidate.read_bytes(), self.data)

    def test_cached_length_must_match_publication_even_with_matching_digest(self):
        self.mirror.open.side_effect = [self.feed()]
        self.public.open.side_effect = [OSError()]
        with self.assertRaisesRegex(ValueError, "bytes changed"):
            self.run_update(1047300, self.sha, size=len(self.data) + 1)
        self.assertFalse(self.candidate.exists())
        with self.assertRaisesRegex(ValueError, "cache metadata"):
            self.run_update(1047300, self.sha, size=True)
        self.assertEqual(self.mirror.open.call_count, 1)

    def test_unfinished_variant_waits_for_exact_build_and_preserves_progress(self):
        other = "arm64-v8a"
        variant = dict(filename=u.TV_NAMES[other], size=len(self.data), sha256=self.sha)
        incomplete = self.release(74, state="starter")
        self.part.write_bytes(self.data[:4])
        for mirror, public in (
            (self.feed(74, variants={other: variant}), self.page(self.release(72))),
            (self.feed(73), self.page(incomplete, self.release(73))),
            (self.feed(72), self.page(incomplete, self.release(72))),
        ):
            self.mirror.open.side_effect = [mirror]
            self.public.open.side_effect = [public]
            with self.assertRaisesRegex(ValueError, "no verified package"):
                self.run_update()
            self.assertEqual(self.part.read_bytes(), self.data[:4])
            self.assertFalse(self.candidate.exists())
        self.mirror.open.side_effect = [self.feed(74, variants={other: variant})]
        self.public.open.side_effect = [self.page(self.release(74)), BytesIO(self.data)]
        self.assertEqual(self.run_update(), 1047400)
        self.assertEqual(self.candidate.read_bytes(), self.data)

    def test_current_tv_can_skip_versions_or_use_mirror_while_public_asset_uploads(self):
        for installed in (1030000, 1047300):
            self.mirror.open.side_effect = [self.feed(74), BytesIO(self.data)]
            self.public.open.side_effect = [self.page(self.release(74, state="starter"), self.release(73))]
            self.assertEqual(u.refresh_release(self.folder, installed, 25, self.abi, 0, "", 0,
                                               None, self.mirror, self.public), 1047400)
            self.assertEqual(self.candidate.read_bytes(), self.data)
            self.candidate.unlink()

    def test_github_overtakes_stale_mirror_across_pages(self):
        self.mirror.open.side_effect = [self.feed(72)]
        desktop = dict(tag_name="v1.5.30")
        self.public.open.side_effect = [self.page(*([desktop] * 20)),
                                        self.page(self.release(71), *([desktop] * 19)),
                                        self.page(self.release(74), self.release(73)), BytesIO(self.data)]
        self.assertEqual(self.run_update(), 1047400)
        urls = [c.args[0].full_url for c in self.public.open.call_args_list]
        self.assertEqual(urls[:3], [u.API, u.API + "&page=2", u.API + "&page=3"])
        self.assertEqual(urls[3], self.release(74)["assets"][0]["browser_download_url"])
        self.assertEqual(self.candidate.read_bytes(), self.data)

    def test_each_source_can_be_unavailable(self):
        self.mirror.open.side_effect = [TimeoutError()]
        self.public.open.side_effect = [self.page(self.release()), BytesIO(self.data)]
        self.assertEqual(self.run_update(), 1047300)
        self.mirror.open.side_effect = [self.feed(), BytesIO(self.data)]
        self.public.open.side_effect = [OSError()]
        self.assertEqual(self.run_update(), 1047300)
        self.mirror.open.side_effect = [TimeoutError()]
        self.public.open.side_effect = [TimeoutError()]
        with self.assertRaises(TimeoutError):
            self.run_update()

    def test_exact_release_only_when_mirror_offline(self):
        for bad in (dict(self.release(), draft=True), dict(self.release(), prerelease=True),
                    dict(self.release(), tag_name="v1.4.73"), dict(self.release(), assets=None),
                    self.release(state="starter"), self.release(digest=None),
                    self.release(digest="sha256:missing"), self.release(size=True),
                    self.release(name=u.ASSET), self.release(name=u.TV_NAMES["arm64-v8a"]),
                    self.release(browser_download_url="https://github.com/another/release.apk")):
            with self.subTest(bad=bad):
                self.mirror.open.side_effect = [TimeoutError()]
                self.public.open.side_effect = [self.page(bad)]
                with self.assertRaises(ValueError):
                    self.run_update()
                self.assertFalse(self.candidate.exists())

    def test_mirror_and_github_must_agree(self):
        self.mirror.open.side_effect = [self.feed()]
        self.public.open.side_effect = [self.page(self.release(digest="sha256:" + "c" * 64))]
        with self.assertRaisesRegex(ValueError, "disagree"):
            self.run_update()
        self.assertFalse(self.candidate.exists())

    def test_cache_must_be_confirmed(self):
        self.mirror.open.side_effect = [self.feed(), self.feed(), self.feed(), self.feed(72)]
        self.public.open.side_effect = [OSError()] * 4
        self.assertEqual(self.run_update(1047300, self.sha), -1047300)
        with self.assertRaises(ValueError):
            self.run_update(1047300, "0" * 64)
        with self.assertRaises(ValueError):
            self.run_update(1047400, self.sha)
        self.assertEqual(self.run_update(), 0)
        self.assertEqual(list(self.folder.iterdir()), [])

    def test_mirror_download_failure_falls_back_to_matching_github_range(self):
        self.mirror.open.side_effect = [self.feed(), BytesIO(self.data[:4])]
        segment = BytesIO(self.data[4:])
        segment.status = 206
        segment.headers = {"Content-Range": f"bytes 4-{len(self.data)-1}/{len(self.data)}"}
        self.public.open.side_effect = [self.page(self.release()), segment]
        self.assertEqual(self.run_update(), 1047300)
        self.assertEqual(self.public.open.call_args.args[0].get_header("Range"), "bytes=4-")
        self.assertEqual(self.candidate.read_bytes(), self.data)
        self.assertFalse(self.part.exists())

    def test_interrupted_download_survives_and_ignored_range_restarts(self):
        self.mirror.open.side_effect = [self.feed(), BytesIO(self.data[:5]), self.feed(), BytesIO(self.data)]
        self.public.open.side_effect = [OSError(), OSError(), OSError()]
        with self.assertRaises(OSError):
            self.run_update()
        self.assertFalse(self.candidate.exists())
        self.assertEqual(self.part.read_bytes(), self.data[:5])
        self.assertEqual(self.run_update(), 1047300)
        self.assertEqual(self.mirror.open.call_args.args[0].get_header("Range"), "bytes=5-")
        self.assertEqual(self.candidate.read_bytes(), self.data)

    def test_bad_range_bad_hash_and_excess_bytes_do_not_survive(self):
        bad_range = BytesIO(self.data[4:])
        bad_range.status, bad_range.headers = 206, {"Content-Range": "bytes 0-4/5"}
        for response in (bad_range, BytesIO(self.data + b"!"), BytesIO(b"!" + self.data[1:])):
            self.part.write_bytes(self.data[:4])
            self.mirror.open.side_effect = [self.feed(), response]
            self.public.open.side_effect = [OSError()]
            with self.assertRaises(ValueError):
                self.run_update()
            self.assertEqual(list(self.folder.iterdir()), [])

    def test_full_verified_partial_needs_no_duplicate_download(self):
        self.part.write_bytes(self.data)
        self.mirror.open.side_effect = [self.feed()]
        self.public.open.side_effect = [TimeoutError()]
        self.assertEqual(self.run_update(), 1047300)
        self.assertEqual(self.candidate.read_bytes(), self.data)
        self.assertEqual(self.mirror.open.call_count, 1)

    def test_cancelled_job_never_installs_or_creates_a_candidate(self):
        stop = Mock()
        stop.get.return_value = True
        with self.assertRaises(InterruptedError):
            self.run_update(stop=stop)
        self.mirror.open.assert_not_called()
        self.public.open.assert_not_called()
        self.assertFalse(self.candidate.exists())

    def test_redirects_cannot_leave_the_download_allowlist(self):
        for origin, dest in ((u.API, "https://github.com/other.json"),
                             ("https://github.com/file", "http://github.com/file"),
                             ("https://github.com/file", "https://github.com.example.net/file")):
            with self.assertRaises(ValueError):
                u.ReleaseRedirects().redirect_request(u.Request(origin), None, 302, None, {}, dest)


if __name__ == "__main__":
    unittest.main()
