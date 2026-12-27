"""Offline tests for broadcaster text metadata and lyrics, using fictional text."""
import importlib.machinery
import importlib.util
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/"helpers"), str(ROOT/"portable/runtime")]
import radio_metadata as songs
from live_radio import LiveRadio

loader = importlib.machinery.SourceFileLoader("radio_lyrics", str(ROOT/"helpers"/"lyrics"))
lyrics = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(lyrics)


class RadioMetadataTests(unittest.TestCase):
    def test_station_catalog_does_not_supply_untrusted_song_feed_addresses(self):
        station = LiveRadio(ROOT, "fixture")
        for key in ("wpdh", "wrrv"):
            item = station.search(key + " radio")[0]
            self.assertEqual(item["id"], "FM:" + key)
            host, path = songs.feed(item["id"], "")
            self.assertEqual(host, "nowplaying.amperwave.net")
            self.assertTrue(path.endswith(".json"))
        self.assertIsNone(songs.feed("FM:test", "https://ice3.somafm.com.invalid/channel-256-mp3"))
        self.assertIsNone(songs.feed("FM:test", "https://ice3.somafm.com/../../radio-256-mp3"))
        self.assertEqual(songs.feed("FM:test", "https://ice3.somafm.com/test-256-mp3"),
                         ("somafm.com", "/songs/test.json"))

    def test_recent_metadata_and_unreliable_records(self):
        entry = dict(title="Moon Fixture", artist="Test Singer", time="2024-01-01T00:00:00+0000")
        host = "nowplaying.amperwave.net"
        self.assertEqual(songs.parse(host, dict(performances=[entry]), 1704067280),
                         ("Moon Fixture", "Test Singer"))
        self.assertIsNone(songs.parse(host, dict(performances=[entry]), 1704068280))
        self.assertIsNone(songs.parse(host, dict(performances=[entry]), 1704067080))
        self.assertEqual(songs.clean("Test Singer - Moon Fixture", ""), ("Moon Fixture", "Test Singer"))
        for value in ("", "unknown", "ad break", "https://example.invalid", "bad\x00tag"):
            self.assertIsNone(songs.clean(value, "Test Singer"))
        self.assertIsNone(songs.clean("Station", "Test Singer", station="Station"))

    def test_radio_lyrics_require_exact_artist_and_title_and_drop_timestamps(self):
        row = {"trackName": "Moon Fixture", "artistName": "Test Singer",
               "syncedLyrics": "[00:20.01]<00:20.01>First fixture\n[00:30.50]Second fixture"}
        def text(**change):
            return lyrics.radio_text("Test Singer", "Moon Fixture", request=lambda _: [dict(row, **change)])
        self.assertEqual(text(), "First fixture\nSecond fixture")
        self.assertEqual(text(plainLyrics="Plain fixture"), "Plain fixture")
        for change in [dict(artistName="Other Artist"), dict(instrumental=True),
                       dict(trackName="Moon Fixture (Part 2)"), dict(plainLyrics="x" * 201000)]:
            self.assertFalse(text(**change))

    def test_limit_extends_the_existing_prefix(self):
        station = LiveRadio(ROOT, "fixture")
        first = station.search_tiles("rock")
        more = station.search_tiles("rock", limit=60)
        self.assertEqual(first, more[:30])
        self.assertEqual(len({r["id"] for r in more}), 60)
        self.assertTrue(all("logo" not in r for r in more))
