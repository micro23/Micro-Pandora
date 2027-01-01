"""Offline tests of the merged station library and playback queue."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from threading import Event
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "helpers"), str(ROOT / "portable/runtime")]
from native_pandora import PandoraError
from native_pandora_rest import DirectPandora
from radio_bridge import RadioPlaybackBridge


class RadioBridgeTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        self.messages = []
        self.render = Mock()
        self.live = Mock()
        self.client = DirectPandora(session_store=None)
        self.client.stations = Mock(return_value=[("ST:7", "Daylight Radio")])
        self.client.select = Mock(side_effect=AssertionError("Live selection sent to Pandora"))
        self.client.event = Mock(side_effect=AssertionError("Live event sent to Pandora"))
        self.client.edit_station = Mock(return_value=[("ST:7", "Sunshine Radio")])
        self.client.search_factories = Mock(return_value=[("F:7", "Sunshine")])
        self.client.sign_out = self.client._forget
        self.bridge = self.new_bridge()
        self.sign_in("first@example.invalid")

    def new_bridge(self):
        player = RadioPlaybackBridge(self.client, lambda *msg: self.messages.append(msg),
                                     directory=self.directory, render_live=self.live, render=self.render)
        player._start_renderer = Mock()
        player._volume_job = Mock()
        self.addCleanup(player.shutdown)
        return player

    def sign_in(self, email):
        with patch.object(self.client, "_authenticate", return_value="fixture"):
            self.bridge.command("login", {"email": email, "password": "fixture"})

    def test_search_cannot_delay_pause_or_replace_a_later_query(self):
        player = self.bridge
        entered, release = Event(), Event()
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 400)

        def wait(query):
            entered.set()
            self.assertTrue(release.wait(4))
            return [("SF:stale", "Old result")]

        self.client.search_factories.side_effect = wait
        try:
            player.command("search", {"request": 20, "query": "Poughkeepsie"})
            self.assertTrue(entered.wait(2))
            preview = self.messages[-1][1]
            self.assertTrue(preview["partial"])
            self.assertEqual(preview["results"][0]["musicId"], "FM:wpdh")
            player.command("pause", None)
            self.assertTrue(player.audio.paused)
            player.command("search", {"request": 21, "query": "WRRV radio"})
            self.assertEqual(self.messages[-1][1]["results"][0]["musicId"], "FM:wrrv")
        finally:
            release.set()
        player.dispatch(*player.inbox.get(timeout=4))
        self.assertEqual(self.messages[-1][1]["request"], 21)
        self.assertNotIn("SF:stale", player.factories)

    def test_catalog_merges_once_and_keeps_the_real_player_session_isolated(self):
        player = self.bridge
        reader = self.client.catalog_reader()
        self.assertIsNone(reader.session_store)
        self.assertIsNot(reader.seeds, self.client.seeds)
        player.command("search", {"request": 15, "query": "Poughkeepsie"})
        preview = self.messages[-1][1]["results"]
        player.dispatch(*player.inbox.get(timeout=4))
        full = self.messages[-1][1]["results"]
        self.assertEqual(preview, full[:-1])
        self.assertEqual(full[-1]["musicId"], "F:7")
        self.assertEqual(player.factories, {"F:7": "Sunshine"})
        player.command("search", {"request": 16, "query": "Poughkeepsie"})
        result = player.inbox.get(timeout=4)
        player.command("sign-out", None)
        player.dispatch(*result)
        self.assertFalse(player.factories)
        self.assertFalse(self.messages[-1][1]["results"])

    def test_sleep_expiry_is_serialized_and_cancelable(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 200)
        player.command("sleep-timer", 15)
        old = player._sleep_timer
        player.command("sleep-timer", 30)
        player.dispatch("sleep", 0, old)
        self.assertFalse(player.paused)
        self.assertGreater(self.messages[-1][1]["sleepUntil"], 0)
        player.dispatch("sleep", 0, player._sleep_timer)
        self.assertTrue(player.paused)
        self.assertEqual(self.messages[-1][1]["sleepUntil"], 0)
        player.command("sleep-timer", 15)
        player.command("sleep-timer", 0)
        self.assertIsNone(player._sleep_timer)
        player.command("sleep-timer", 10)
        player.command("sign-out", None)
        self.assertIsNone(player._sleep_timer)

    def test_resume_requires_new_live_audio(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 200)
        player.command("pause", None)
        player.command("resume", None)
        self.assertNotEqual(self.messages[-1][1]["status"], "Playing")
        player.dispatch("progress", player.generation, 0)
        self.assertNotEqual(self.messages[-1][1]["status"], "Playing")
        player.dispatch("progress", player.generation, 300)
        self.assertEqual(self.messages[-1][1]["status"], "Playing")

    def test_short_audio_bursts_do_not_restart_the_live_retry_budget(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 800)
        with patch("native_pandora_bridge.Timer") as timer:
            for delay in (1, 2, 4):
                player.dispatch("finished", player.generation, 0)
                self.assertEqual(timer.call_args.args[0], delay)
                player._recover()
                player.dispatch("progress", player.generation, 250)
                self.assertEqual(self.messages[-1][1]["status"], "Playing")
            player.dispatch("download-interrupted", player.generation, 0)
        self.assertEqual(timer.call_count, 3)
        self.assertIsNone(player.item)
        self.assertEqual(player.stopped_station, "FM:wpdh")
        player.command("resume", None)
        self.assertEqual(player.item.source, "FM:wpdh")
        self.assertEqual(player.retry_delay, 1)

    def test_stable_live_audio_restores_retries_and_old_metadata_stays_hidden(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 900)
        with patch("native_pandora_bridge.Timer") as timer:
            player.dispatch("download-interrupted", player.generation, 0)
            player._recover()
            player.dispatch("radio-metadata", player.generation, ("Old title", "Old artist"))
            player.dispatch("progress", player.generation, 0)
            self.assertTrue(self.messages[-1][1]["reconnecting"])
            player.dispatch("progress", player.generation, 61200)
            self.assertEqual(self.messages[-1][1]["radioTitle"], "")
            self.assertFalse(self.messages[-1][1]["reconnecting"])
            player.dispatch("progress", player.generation, 62000)
            self.assertEqual(player.retry_delay, 2)
            player.command("pause", None)
            player.command("resume", None)
            player.dispatch("progress", player.generation, 200)
            self.assertEqual(player.retry_delay, 2)
            player.dispatch("progress", player.generation, 31200)
            player.dispatch("download-interrupted", player.generation, 0)
            self.assertEqual(timer.call_args.args[0], 1)

    def test_broadcast_text_never_changes_art_identity_or_survives_a_station_change(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        player.dispatch("progress", player.generation, 300)
        old, audio = player.generation, player.audio
        song = ("Fixture song", "Fixture artist")
        player.dispatch("audio-session", audio, song)
        info = self.messages[-1][1]
        self.assertEqual((info["radioTitle"], info["radioArtist"]), song)
        self.assertEqual(info["stationPath"], "FM:wpdh")
        self.assertEqual(info["title"], "101.5 WPDH")
        self.assertTrue(info["libraryScope"])
        self.assertFalse(info["canRate"] or info["canGoNext"] or info["canSnooze"])
        player.command("pause", None)
        self.assertFalse(self.messages[-1][1]["radioTitle"])
        player.command("play", "FM:wrrv")
        player.dispatch("progress", player.generation, 450)
        player.dispatch("radio-metadata", old, song)
        player.dispatch("audio-session", audio, song)
        self.assertFalse(self.messages[-1][1]["radioArtist"])
        player.dispatch("failed", player.generation, 0)
        self.assertTrue(next(m["radioError"] for k, m in reversed(self.messages) if k == "state"))
        player.command("resume", None)
        self.assertFalse(self.messages[-1][1]["radioError"])
        self.assertEqual(player.item.source, "FM:wrrv")

    def test_live_tune_starts_before_logo_lookup_and_preserves_art_queue(self):
        player = self.bridge
        order = []
        player._start_renderer.side_effect = lambda: order.append("audio")
        player.logos = Mock()
        player.logos.local.side_effect = lambda url: order.append("logo") or self.directory / "cached.station-image"
        with patch("native_pandora_bridge.PlaybackBridge._station_art_library") as rescan:
            player.command("play", "FM:wpdh")
            player.command("create", {"request": 1, "factory": "FM:wrrv", "playAfter": True})
            player.dispatch("progress", player.generation, 400)
            rescan.assert_not_called()
        self.assertEqual(order, ["audio", "logo", "audio", "logo"])
        self.assertEqual(player.item.source, "FM:wrrv")
        self.assertEqual(player.cover["artUrl"], (self.directory / "cached.station-image").as_uri())
        self.assertEqual(set(player.stations), {"ST:7", "FM:wpdh", "FM:wrrv"})
        self.assertTrue(any(data.get("switchingStation") for kind, data in self.messages if kind == "state"))

    def test_add_station_keeps_scope_and_cached_art_without_fetching(self):
        self.bridge.logos = Mock()
        logo = self.directory / "cached.station-image"
        self.bridge.logos.local.return_value = logo
        self.bridge.command("search", {"request": 1, "query": "WRRV"})
        row = self.messages[-1][1]["results"][0]
        self.assertEqual((row["scope"], row["callSign"]), ("local", "WRRV"))
        self.assertEqual(row["cachedThumbnail"], logo.as_uri())
        self.assertNotIn("https:", repr(row))
        self.bridge.logos.fetch.assert_not_called()

    def test_selection_pause_reconnect_and_stale_events(self):
        player = self.bridge
        player.command("play", "FM:wpdh")
        first = player.generation
        self.assertIs(player._renderer_for(player.item), self.live)
        self.assertIn("wpdh", player.item.url)
        player.dispatch("progress", first, 200)
        for action in ("next", "snooze", "rate"):
            player.command(action, {"track": player.track_key, "rating": "UP"} if action == "rate" else None)
        player.command("pause", None)
        self.assertTrue(player.audio.paused)
        player.command("resume", None)
        self.assertFalse(player.audio.paused)
        player.command("play", "FM:wrrv")
        player.dispatch("finished", first, 0)
        self.assertEqual(player.item.source, "FM:wrrv")
        player.dispatch("progress", player.generation, 200)
        snapshot = self.messages[-1][1]
        self.assertEqual(snapshot["status"], "Playing")
        self.assertFalse(any(snapshot[k] for k in ("canRate", "canGoNext", "canSnooze", "lengthMs")))
        self.assertNotIn("https:", repr(self.messages))
        with patch("native_pandora_bridge.Timer"):
            for _ in range(3):
                player.dispatch("download-interrupted", player.generation, 0)
                self.assertEqual(player.retry, "download")
                player._recover()
            player.dispatch("finished", player.generation, 0)
        self.assertIsNone(player.item)
        self.assertEqual(player.stopped_station, "FM:wrrv")
        player.command("resume", None)
        self.assertEqual(player.item.source, "FM:wrrv")
        player.dispatch("progress", player.generation, 300)
        player.command("stop", None)
        self.client.event.assert_not_called()
        self.client.select.assert_not_called()

    def test_save_rename_remove_and_refresh_are_independent(self):
        player = self.bridge
        player.command("search", {"request": 1, "query": "WRRV"})
        self.assertEqual(self.messages[-1][1]["results"][0]["musicId"], "FM:wrrv")
        self.client.search_factories.assert_not_called()
        player.command("create", {"request": 2, "factory": "FM:wrrv", "playAfter": False})
        self.assertIsNone(player.item)
        player.command("edit-station", dict(request=3, key="FM:wrrv", original=player.stations["FM:wrrv"],
                                            action="rename", name="Home radio"))
        self.client.edit_station.assert_not_called()
        player.command("refresh-stations", None)
        player.command("edit-station", dict(request=4, key="ST:7", original="Daylight Radio",
                                            action="rename", name="Sunshine Radio"))
        self.assertEqual(player.stations, {"ST:7": "Sunshine Radio", "FM:wrrv": "Home radio"})
        player.command("edit-station", dict(request=5, key="FM:wrrv", original="Home radio", action="remove"))
        self.assertEqual(player.stations, {"ST:7": "Sunshine Radio"})
        self.assertFalse(player.radio.stations())
        with self.assertRaises(PandoraError):
            player.command("play", "FM:https://invalid.example/stream")
        self.live.assert_not_called()

    def test_only_latest_directory_query_is_published_without_private_data(self):
        player = self.bridge
        original = player.radio.search
        entered, resume = Event(), Event()

        def hold(query, limit=30):
            entered.set()
            resume.wait(3)
            return original(query, limit=limit)

        with patch.object(player.radio, "search", side_effect=hold) as lookup:
            player.command("radio-search", "wrr")
            self.assertTrue(entered.wait(3))
            player.command("radio-search", "wrrv")
            player.command("radio-search", "wpdh")
            resume.set()
            for _ in range(2):
                player.dispatch(*player.inbox.get(timeout=3))
            self.assertEqual(lookup.call_count, 2)
        replies = [data for kind, data in self.messages if "radioMatches" in data]
        self.assertEqual([data["radioQuery"] for data in replies], ["wpdh"])
        self.assertEqual(replies[0]["radioMatches"][0]["path"], "FM:wpdh")
        self.assertNotIn("https:", repr(replies))
        self.assertFalse(player.radio.stations())
        self.client.search_factories.assert_not_called()

    def test_late_directory_reply_and_saved_rows_cannot_leak_into_personal_music(self):
        from music_bridge import MusicPlaybackBridge
        personal = Mock(active=False, session="music")
        personal.stations.return_value = {"PL:one": "My music"}
        player = MusicPlaybackBridge(self.client, lambda *msg: self.messages.append(msg), personal=personal,
                                     directory=self.directory, render_live=self.live, embedded_art=Mock())
        self.addCleanup(player.shutdown)
        player.snapshot()
        player._save_radio("FM:wrrv")
        player.command("radio-search", "wpdh")
        reply = player.inbox.get(timeout=3)
        player.command("music-source", {"source": "personal"})
        player.dispatch(*reply)
        self.assertIsNone(player.radio)
        self.assertEqual(player.stations, personal.stations.return_value)
        self.assertNotIn("radioMatches", self.messages[-1][1])
        with self.assertRaises(PandoraError):
            player.command("play", "FM:wpdh")
        player.command("music-source", {"source": "pandora"})
        self.assertIn("FM:wrrv", player.stations)
        self.assertNotIn("FM:wpdh", player.stations)
        self.assertNotIn("PL:one", player.stations)
        self.live.assert_not_called()

    def test_distinct_listeners_and_returning_account(self):
        player = self.bridge
        first = player._save_radio("FM:wpdh")
        pin = player.station_row(first["path"], first["name"])["pinKey"]
        player.command("sign-out", None)
        self.assertFalse(player.stations)
        self.assertIsNone(player.radio)
        with self.assertRaises(PandoraError):
            player.command("play", "FM:wpdh")
        self.sign_in("second@example.invalid")
        self.assertNotIn("FM:wpdh", player.stations)
        second = player._save_radio("FM:wpdh")
        self.assertNotEqual(pin, player.station_row(second["path"], second["name"])["pinKey"])
        player.command("sign-out", None)
        self.sign_in("first@example.invalid")
        self.assertIn("FM:wpdh", player.stations)
        self.assertEqual(pin, player.station_row(first["path"], first["name"])["pinKey"])
        for path in self.directory.rglob("*"):
            if path.is_file():
                self.assertNotIn(b"example.invalid", path.read_bytes())

    def test_radio_only_restore_play_during_blocked_refresh(self):
        self.bridge._save_radio("FM:wrrv")
        self.client.station_cache = self.directory / "stations.json"
        self.client.restore = Mock(return_value=True)
        self.client.cached_stations = Mock(return_value=None)
        release = Event()
        self.addCleanup(release.set)
        job = Mock()
        job.fetch.side_effect = lambda: release.wait(3)
        job.apply.return_value = [("ST:7", "Daylight Radio")]
        self.client.station_refresh = Mock(return_value=job)
        player = self.new_bridge()
        player.command("restore", None)
        self.assertIs(player.station_refresh, job)
        player.command("play", "FM:wrrv")
        player.dispatch("progress", player.generation, 100)
        self.assertTrue(player.started)
        release.set()
        player.dispatch(*player.inbox.get(timeout=3))
        self.assertEqual(set(player.stations), {"FM:wrrv", "ST:7"})
        self.assertTrue(player.started)

    def test_late_station_logo_updates_only_its_tile_and_decoder_failure_recovers(self):
        player = self.bridge
        logos = player.logos = Mock()
        logos.local.return_value = None
        gate = Event()
        self.addCleanup(gate.set)
        local = {player.radio.logo("FM:" + key): self.directory / (key + ".station-image")
                 for key in ("wpdh", "wrrv")}
        self.assertEqual(len(local), 2)

        def fetch(url):
            if local[url].name == "wpdh.station-image":
                gate.wait(6)
            return local[url]
        logos.fetch.side_effect = fetch
        player.command("play", "FM:wpdh")
        player.command("play", "FM:wrrv")
        player.dispatch("progress", player.generation, 300)
        self.assertTrue(player.started)
        player.dispatch(*player.inbox.get(timeout=4))
        current = player.cover["artUrl"]
        self.assertTrue(current.endswith("/wrrv.station-image"))
        gate.set()
        player.dispatch(*player.inbox.get(timeout=4))
        self.assertTrue(player._station_cover_files()["FM:wpdh"].endswith("/wpdh.station-image"))
        self.assertEqual(player.cover["artUrl"], current)
        self.assertNotIn("https:", repr(self.messages))
        player.dispatch("radio-logo-failed", "FM:wrrv", "file:///other")
        logos.invalidate.assert_not_called()
        player.dispatch("radio-logo-failed", "FM:wrrv", current)
        logos.invalidate.assert_called_once_with(player.radio.logo("FM:wrrv"))
        self.assertEqual(player.cover, {})
        self.assertTrue(player.started)
        player.command("sign-out", None)
        self.assertFalse(player._station_cover_files())

if __name__ == "__main__":
    unittest.main()
