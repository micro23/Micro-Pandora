"""Offline radio directory and per-listener persistence. No streams are opened."""
import json
import os
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "helpers"), str(ROOT / "portable/runtime")]
from live_radio import LiveRadio, allowed_logo, allowed_logo_redirect
from native_pandora import PandoraError


WPDH = dict(id="wpdh", name="101.5 WPDH", location="Poughkeepsie, NY",
            url="https://audio.example.org/wpdh", keywords="classic rock Hudson Valley")
WRRV = dict(id="wrrv", name="92.7 WRRV", location="Middletown, NY",
            url="https://audio.example.org/wrrv", keywords="alternative 96.9")
OTHER = dict(id="west-coast", name="101.5 WPDH Tribute", location="San José, CA",
             url="https://audio.example.org:443/tribute")


class LiveRadioTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.file = self.root / "catalog.json"
        self.directory = self.root / "state"
        self.catalog([WRRV, OTHER, WPDH])
        self.radio = self.listener()

    def catalog(self, stations):
        self.file.write_text(json.dumps(stations), encoding="utf-8")

    def listener(self, account="fixture-listener"):
        return LiveRadio(self.directory, account, self.file)

    def test_public_lookup_by_area_call_sign_and_frequency(self):
        radio = LiveRadio(self.directory, "fixture")
        for query, expected in (("local radio", "local"), ("nationwide", "national"),
                                ("national stations", "national")):
            rows = radio.search(query)
            self.assertTrue(rows)
            self.assertEqual({row["scope"] for row in rows}, {expected})
        self.assertEqual(radio.search("local 101.5")[0]["callSign"], "WPDH")
        self.assertEqual(radio.search("local WRRV")[0]["frequency"], "92.7 / 96.9")
        self.assertEqual(radio.search("National Public Radio")[0]["path"], "FM:npr")
        self.assertEqual(radio.search("Seattle")[0]["scope"], "local")
        self.assertEqual(radio.search("KEXP")[0]["scope"], "live")
        self.assertEqual(radio.search("Seven Inch Soul")[0]["name"], "SomaFM Seven Inch Soul")
        self.assertEqual(radio.search("local KEXP"), [])

    def test_restore_reads_only_saved_public_records_then_allows_full_search(self):
        from live_radio import _index
        radio = LiveRadio(self.directory, "fixture")
        saved = [radio.save("FM:wpdh"), radio.save("FM:wrrv")]
        _index.cache_clear()
        radio = LiveRadio(self.directory, "fixture")
        with patch("live_radio.json.loads", wraps=json.loads) as decode:
            self.assertEqual(radio.stations(), saved)
            self.assertIn("wpdh", radio.url("FM:wpdh"))
            self.assertEqual(radio.logo("FM:wrrv"), saved[1]["logo"])
            self.assertTrue(all(len(call.args[0]) < 2048 for call in decode.call_args_list))
        self.assertEqual(radio.search("KEXP")[0]["path"], "FM:kexp")
        self.assertEqual(radio.stations(), saved)

    def test_directory_tiles_can_reuse_cached_logos_without_fetching(self):
        from unittest.mock import Mock
        radio = LiveRadio(self.directory, "fixture")
        logos = Mock()
        cached = self.directory / "cached.station-image"
        logos.local.return_value = cached
        row = radio.search_tiles("WPDH", logos)[0]
        self.assertNotIn("logo", row)
        self.assertEqual(row["cachedThumbnail"], cached.as_uri())
        logos.local.return_value = None
        self.assertNotIn("cachedThumbnail", radio.search_tiles("WPDH", logos)[0])
        logos.fetch.assert_not_called()
        self.assertEqual(radio.stations(), [])

    def test_search_ranking_frequency_format_location_and_accents(self):
        for query, expected in [("wpdh", "wpdh"), ("101.5 NY", "wpdh"),
                                ("Rock hudson", "wpdh"), ("PoUgH", "wpdh"),
                                ("wrrv", "wrrv"), ("927", "wrrv"), ("96,9", "wrrv"),
                                ("san jose", "west-coast"), ("CA 1015", "west-coast")]:
            with self.subTest(query=query):
                rows = self.radio.search(query, limit=1)
                self.assertEqual([r["path"] for r in rows], ["FM:" + expected])
        self.assertEqual(self.radio.search("no such station"), [])
        self.assertEqual(self.radio.search("ny", limit=0), [])
        self.assertEqual(self.radio.search("", limit=1), [
            dict(id="FM:wrrv", path="FM:wrrv", name=WRRV["name"], location=WRRV["location"], live=True)])
        self.assertFalse(self.directory.exists())

    def test_empty_library_never_loads_directory_and_search_reuses_index(self):
        self.catalog([dict(WPDH, id=f"channel-{n}") for n in range(4000)])
        with patch("live_radio.json.loads", wraps=json.loads) as decode:
            self.assertEqual(self.listener().stations(), [])
            self.assertIsNone(self.radio.get("FM:wpdh"))
            decode.assert_not_called()
            self.assertEqual(len(self.radio.search("wpdh")), 30)
            self.assertEqual(len(self.listener("other").search("NY", 7)), 7)
            decode.assert_called_once()

    def test_saved_rows_do_not_index_text_and_opaque_ids_do_not_match_frequencies(self):
        identifier = "rb-1015a927de6847ebbfea48f9fcefe030"
        self.catalog([dict(OTHER, id=identifier, name="Local News", location="Boston, MA")])
        with patch("live_radio._normalize", side_effect=AssertionError("indexed during restore")):
            expected = self.radio.save("FM:" + identifier)
            self.assertEqual(self.listener().stations(), [expected])
        self.assertEqual(self.radio.search("101.5"), [])
        self.assertEqual(self.radio.search("92.7"), [])
        self.assertEqual(self.radio.search("Boston"), [expected])

    def test_save_rename_restart_remove_and_catalog_update(self):
        self.assertIsNone(self.radio.get("FM:wpdh"))
        first = self.radio.save("FM:wpdh")
        second = self.listener().save("FM:wrrv")
        self.assertEqual(self.radio.stations(), [first, second])
        self.assertEqual(self.radio.edit_station("FM:wpdh", "rename", "  Morning music  "),
                         [dict(first, name="Morning music"), second])
        reboot = self.listener()
        self.assertEqual(reboot.save("FM:wpdh"), dict(first, name="Morning music"))
        replacement = "https://new.example.org/playlist.m3u8"
        self.catalog([dict(WPDH, url=replacement), WRRV])
        self.assertEqual(reboot.url("FM:wpdh"), replacement)
        self.assertEqual(reboot.get("FM:wpdh")["name"], "Morning music")
        self.assertEqual(reboot.edit_station("FM:wpdh", "remove"), [second])
        self.assertIsNone(self.listener().get("FM:wpdh"))

    def test_account_separation_and_no_stream_or_account_in_saved_file(self):
        with self.assertRaises(PandoraError):
            self.listener("  ")
        self.radio.save("FM:wpdh")
        self.radio.edit_station("FM:wpdh", "rename", "Only mine")
        saved, = self.directory.rglob("*.json")
        self.assertNotIn("fixture-listener", saved.name + saved.read_text())
        self.assertNotIn("https:", saved.read_text())
        if os.name == "posix":
            self.assertEqual(saved.stat().st_mode & 0o077, 0)
        other = self.listener("another-listener")
        self.assertEqual(other.stations(), [])
        self.assertIsNone(other.get("FM:wpdh"))
        self.assertEqual(other.search("wpdh")[0]["name"], WPDH["name"])
        other.save("FM:wrrv")
        target, = set(self.directory.rglob("*.json")) - {saved}
        target.write_bytes(saved.read_bytes())
        self.assertEqual(other.stations(), [])
        with self.assertRaises(PandoraError):
            other.save("FM:wpdh")
        self.assertEqual(self.radio.get("FM:wpdh")["name"], "Only mine")

    def test_invalid_ids_and_addresses_never_become_playable(self):
        bad_urls = [None, "http://audio.example.org", "file:///local", "https://127.0.0.1/test",
                    "https://localhost/live", "https://radio.local/live", "https://audio.example.org:9999/",
                    "https://user@audio.example.org/live", "https://audio.example.org/live\nother",
                    "https://audio.example.org/path#part"]
        self.catalog([dict(WPDH, id=f"bad{n}", url=url) for n, url in enumerate(bad_urls)]
                     + [dict(WRRV, id="x" * 62), dict(WRRV, id="../wpdh"), WPDH])
        self.assertEqual(len(self.radio.search("")), 1)
        self.assertEqual(self.radio.url("FM:wpdh"), WPDH["url"])
        for path in ("FM:../wpdh", "FM:bad0", "FM:wpdh\n", "ST:wpdh", WRRV["url"], None, []):
            with self.assertRaises(PandoraError):
                self.radio.url(path)
            with self.assertRaises(PandoraError):
                self.radio.save(path)

    def test_logos_follow_catalog_ids_and_never_the_saved_alias_or_caller_input(self):
        logo = "https://townsquare.media/site/295/files/2025/01/wpdh-logo.png"
        self.catalog([dict(WPDH, logo=logo), dict(WRRV, logo="https://unreviewed.example.org/logo.jpg")])
        self.assertEqual(self.radio.logo("FM:wpdh"), logo)
        self.assertEqual(self.radio.search("wpdh")[0]["logo"], logo)
        self.assertEqual(self.radio.save("FM:wpdh")["logo"], logo)
        self.radio.edit_station("FM:wpdh", "rename", "Morning radio")
        self.assertEqual(self.listener().get("FM:wpdh")["logo"], logo)
        self.assertEqual(self.radio.stations()[0]["logo"], logo)
        self.assertNotIn(logo, next(self.directory.rglob("*.json")).read_text())
        self.assertNotIn("logo", self.radio.search("wrrv")[0])
        for path in ("FM:wrrv", "FM:missing", "ST:wpdh", logo, None):
            self.assertEqual(self.radio.logo(path), "")

    def test_logo_policy_and_iheart_redirects(self):
        logo = "https://somafm.com/img3/deepspaceone-400.png"
        self.assertTrue(allowed_logo(logo))
        for url in (None, logo + "?uid=123", logo + "#x", logo.replace("https", "http"),
                    logo.replace("somafm.com", "127.0.0.1"), logo.replace("com/", "com:80/"),
                    logo.replace("somafm.com", "somafm.com.example.org"),
                    logo.replace("somafm.com", "name@somafm.com"),
                    logo.replace("img3/", "img3/%2e%2e/"), logo.replace("img3/", "img3/../"),
                    logo.replace("deepspaceone-400", "default"), logo.replace(".png", ".svg")):
            self.assertFalse(allowed_logo(url))
        channel = "https://i.iheart.com/v3/catalog/live/1493"
        hop = "https://i.iheart.com/v3/surl/" + "x" * 80 + "?sn=" + "a" * 40 + "&surrogate=" + "b" * 80
        self.assertTrue(allowed_logo(channel))
        self.assertTrue(allowed_logo_redirect(channel, hop))
        self.assertFalse(allowed_logo(hop))
        self.assertFalse(allowed_logo_redirect(logo, hop))
        self.assertFalse(allowed_logo_redirect(channel, hop + "&id=1"))
        self.assertFalse(allowed_logo_redirect(channel, hop.replace("i.iheart.com", "somewhere.example.org")))

    def test_duplicate_ids_are_ambiguous(self):
        self.catalog([WPDH, dict(WRRV, id="wpdh")])
        with self.assertRaises(PandoraError):
            self.radio.url("FM:wpdh")

    def test_invalid_edits_and_failed_replacement_keep_original(self):
        row = self.radio.save("FM:wpdh")
        for action, name in [("rename", " "), ("rename", "a\nb"), ("rename", "x" * 129),
                             ("remove", "unexpected"), ("save", "")]:
            with self.assertRaises(PandoraError):
                self.radio.edit_station("FM:wpdh", action, name)
        with self.assertRaises(PandoraError):
            self.radio.edit_station("FM:wrrv", "remove")
        before = set(self.directory.rglob("*"))
        with patch("live_radio.os.replace", side_effect=OSError("full")):
            with self.assertRaises(PandoraError):
                self.radio.edit_station("FM:wpdh", "rename", "New")
        self.assertEqual(set(self.directory.rglob("*")), before)
        self.assertEqual(self.listener().stations(), [row])

    def test_corrupt_or_missing_entries_do_not_block_regular_library(self):
        self.radio.save("FM:wpdh")
        self.catalog([WRRV])
        self.assertEqual(self.radio.stations(), [])
        self.assertIsNone(self.radio.get("FM:wpdh"))
        saved, = self.directory.rglob("*.json")
        saved.write_bytes(b"{")
        self.assertEqual(self.radio.stations(), [])
        with self.assertRaises(PandoraError):
            self.radio.save("FM:wrrv")
        self.assertEqual(saved.read_bytes(), b"{")

    def test_packaged_directory_coverage_public_urls_and_featured_stations(self):
        radio = LiveRadio(self.directory, "fixture")
        rows = radio.search("", limit=30000)
        self.assertGreater(len(rows), 4000)
        self.assertGreaterEqual(sum(bool(row.get("logo")) for row in rows), 1900)
        self.assertEqual({row.get("scope") for row in rows}, {"live", "local", "national"})
        self.assertEqual(len(rows), len({r["path"] for r in rows}))
        self.assertEqual([r["path"] for r in rows[:2]], ["FM:wpdh", "FM:wrrv"])
        self.assertTrue(all(allowed_logo(row.get("logo")) for row in rows[:21]))
        self.assertEqual(len({row["logo"] for row in rows[:21]}), 21)
        for row in rows:
            if "/v3/catalog/live/" in row.get("logo", ""):
                number = row["logo"].rsplit("/", 1)[1]
                self.assertEqual(urlsplit(radio.url(row["path"])).path.split("/")[1], "zc" + number)
        self.assertEqual({r["location"] for r in rows} & {"California", "Hawaii", "Alaska", "Wyoming"},
                         {"California", "Hawaii", "Alaska", "Wyoming"})
        urls = {radio.url(row["path"]) for row in rows}
        self.assertEqual(len(urls), len(rows))
        for url in urls:
            parts = urlsplit(url)
            self.assertTrue(parts.scheme == "https" and parts.port in (None, 443))
            self.assertFalse(parts.query or parts.fragment or parts.username or parts.password)
            self.assertNotRegex(parts.path, r"(?i)\.(pls|asx|m3u|xspf)$")
        for term, expected in [("101.5", "wpdh"), ("WPdH", "wpdh"), ("WRRV", "wrrv"),
                               ("92.7", "wrrv"), ("96.9", "wrrv"), ("WRRB", "wrrv"),
                               ("NPR", "npr"), ("KEXP", "kexp"), ("WNYC", "wnyc")]:
            self.assertEqual(radio.search(term)[0]["path"], "FM:" + expected)
        self.assertTrue(radio.search("iHeartRadio"))

    def test_builder_filters_private_routes_and_preserves_stable_station_id(self):
        builder = runpy.run_path(str(ROOT / "scripts/build-radio-directory.py"))
        row = dict(countrycode="US", lastcheckok=1, codec="MP3", bitrate=128, name="Fixture",
                   stationuuid="11111111-2222-3333-4444-555555555555",
                   url="https://streaming.live365.com/a00000")
        build = builder["build"]
        presets = build([])
        for suffix in (".m3u", ".pls", "?token=demo", "?signature=demo"):
            self.assertEqual(build([dict(row, url=row["url"] + suffix)]), presets)
        for invalid in (dict(countrycode="CA"), dict(lastcheckok=0), dict(codec="UNKNOWN"),
                        dict(url="https://unapproved.example.org/123"), dict(ssl_error=1)):
            self.assertEqual(build([dict(row, **invalid)]), presets)
        updated = dict(row, url=row["url"] + "?listenerId=example#temporary")
        self.assertEqual(build([updated, row]), build([row]))
        self.assertEqual(build([updated])[-1]["url"], row["url"])
