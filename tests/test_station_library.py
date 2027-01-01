"""Offline launch library checks, including delayed replies from previous sessions."""
from contextlib import nullcontext
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from native_pandora import PandoraError
from native_pandora_rest import DirectPandora
from native_pandora_rest_session import SessionExpired
from native_pandora_session import SavedSession
import station_library


DEVICE = "fixture-listener-device"
TOKEN = "fixture-login-session"
COVER = "https://cont-2.p-cdn.com/images/public/cover.jpg"
STATION = {"stationId": "42", "pandoraId": "ST:0:42", "name": "Evening Radio", "artUrl": COVER}
MIX = {"stationId": "7", "name": "Mélange", "isQuickMix": True}
ROWS = [("ST:0:42", "Evening Radio"), ("ST:7", "Mélange")]


class StationLibraryTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "library" / "stations.json"
        self.client = self.restored()
        self.assertEqual(self.fetch(self.client, STATION, MIX), ROWS)

    def listener(self, device=DEVICE, token=TOKEN):
        store = Mock()
        store.transaction.side_effect = nullcontext
        store.load.return_value = SavedSession(device, token)
        return DirectPandora(session_store=store, station_cache=self.path,
                             connection=Mock(side_effect=AssertionError("Unexpected network request")))

    def restored(self, *args, **kwargs):
        client = self.listener(*args, **kwargs)
        self.assertTrue(client.restore())
        return client

    def fetch(self, client, *stations):
        with patch.object(client, "request", return_value={"stations": list(stations)}):
            return client.stations()

    def test_restore_requires_the_saved_listener_but_allows_token_rotation(self):
        raw = self.path.read_bytes()
        self.assertNotIn(DEVICE.encode(), raw)
        self.assertNotIn(TOKEN.encode(), raw)
        client = self.listener(token="rotated")
        self.assertIsNone(client.cached_stations())
        self.assertTrue(client.restore())
        self.assertEqual(client.cached_stations(), ROWS)
        self.assertEqual(client.station_ids, {"ST:0:42": "42", "ST:7": "7"})
        self.assertEqual(client.station_images["ST:0:42"], COVER)
        self.assertEqual(client.locked_stations, {"ST:7"})
        other = self.restored(device="another-listener")
        self.assertIsNone(other.cached_stations())
        self.assertFalse(other.station_ids)

    def test_one_session_login_neither_reads_nor_overwrites_a_saved_library(self):
        client = self.restored()
        client.saved_session = False
        self.assertIsNone(client.cached_stations())
        self.assertEqual(self.fetch(client, MIX), ROWS[1:])
        self.assertEqual(self.restored().cached_stations(), ROWS)

    def test_changed_truncated_or_oversized_files_are_cache_misses(self):
        original = self.path.read_bytes()
        for raw in (original.replace(b"Evening", b"Morning"), original[:-1], b"",
                    b"x" * (station_library.MAX_BYTES + 1)):
            with self.subTest(size=len(raw)):
                self.path.write_bytes(raw)
                client = self.restored()
                self.assertIsNone(client.cached_stations())
                self.assertFalse(client.station_ids)
                self.assertFalse(client.station_images)

    @unittest.skipUnless(os.name == "posix", "Private directory modes require POSIX")
    def test_untrusted_directory_and_symlink_are_ignored(self):
        self.path.parent.chmod(0o755)
        self.assertIsNone(self.restored().cached_stations())
        self.fetch(self.client, MIX)
        self.path.parent.chmod(0o700)
        self.assertEqual(self.restored().cached_stations(), ROWS)
        target = self.path.rename(self.path.with_suffix(".old"))
        self.path.symlink_to(target)
        self.assertIsNone(self.restored().cached_stations())
        station_library.clear(self.path, DEVICE)
        self.assertTrue(self.path.is_symlink())
        self.assertTrue(target.exists())

    def test_signed_artwork_preserves_only_unambiguous_public_paths(self):
        images = [COVER + "?Signature=private-value&Expires=100",
                  COVER + "?size=500&token=private-value",
                  "https://cont-2.p-cdn.com/custom.jpg?token=private-value",
                  COVER + "#private-value"]
        self.fetch(self.client, *({"stationId": str(i), "artUrl": url} for i, url in enumerate(images, 1)))
        raw = self.path.read_bytes()
        self.assertNotIn(b"private-value", raw)
        self.assertNotIn(b"Signature=", raw)
        self.assertNotIn(b"token=", raw)
        client = self.restored()
        self.assertEqual(len(client.cached_stations()), len(images))
        self.assertEqual(client.station_images, {"ST:1": COVER, "ST:2": "", "ST:3": "", "ST:4": COVER})

    def test_expired_catalog_cannot_modify_the_playback_client(self):
        self.client.queue.append("next")
        reader = self.client.catalog_reader()
        with patch.object(reader, "_post", side_effect=SessionExpired("expired")):
            with self.assertRaises(SessionExpired):
                reader.search_factories("artist")
        self.assertEqual(self.client.station_ids["ST:0:42"], "42")
        self.assertEqual(self.client.station_images["ST:0:42"], COVER)
        self.assertIn("ST:7", self.client.locked_stations)
        self.assertEqual(list(self.client.queue), ["next"])
        self.assertEqual(self.client.session, TOKEN)

    def test_first_page_can_play_before_the_remaining_pages(self):
        from threading import Event
        from native_pandora_bridge import PlaybackBridge
        gate, entered = Event(), Event()
        bridge = PlaybackBridge(self.client, lambda *args: None)
        self.addCleanup(bridge.shutdown)
        first = [dict(stationId=str(i), name=str(i)) for i in range(1, 51)]

        def respond(endpoint, payload):
            if payload["startIndex"] == 0:
                return dict(stations=first, totalStations=51)
            entered.set()
            if not gate.wait(5):
                raise OSError("blocked page")
            return dict(stations=[dict(stationId="51", name="last")])

        with patch.object(DirectPandora, "request", side_effect=respond):
            try:
                bridge._first_library()
                self.assertTrue(entered.wait(2))
                self.assertFalse(bridge.stations_loaded)
                self.assertEqual(len(bridge.stations), 50)
                with patch.object(bridge, "_select_item", return_value=None) as select:
                    bridge.command("play", "ST:5")
                    select.assert_called_once_with("ST:5")
                self.assertEqual(self.restored().cached_stations(), ROWS)
            finally:
                gate.set()
            bridge.dispatch(*bridge.inbox.get(timeout=3))
        self.assertTrue(bridge.stations_loaded)
        self.assertEqual(len(self.restored().cached_stations()), 51)

    def test_empty_library_removes_old_preview(self):
        self.assertEqual(self.fetch(self.client), [])
        self.assertFalse(self.path.exists())
        self.assertIsNone(self.restored().cached_stations())

    def test_failed_second_page_never_replaces_completed_snapshot(self):
        first = [{"stationId": str(i), "name": str(i)} for i in range(1, 51)]
        preview = Mock()
        with patch.object(self.client, "request", side_effect=[{"stations": first}, OSError("offline")]):
            with self.assertRaises(OSError):
                self.client.stations(first_page=preview)
        preview.assert_called_once()
        self.assertEqual(len(preview.call_args.args[0]), 50)
        self.assertEqual(self.restored().cached_stations(), ROWS)

    def test_truncated_and_repeated_pages_preserve_the_last_complete_library(self):
        first = [dict(stationId=str(i), name=str(i)) for i in range(1, 51)]
        for pages in (
            [dict(stations=[], totalStations=2)],
            [dict(stations=first, totalStations=53), dict(stations=[dict(stationId="51")])],
            [dict(stations=first, totalStations=53), dict(stations=[], totalStations=0)],
            [dict(stations=first + [dict(stationId="51")], totalStations=51), dict(stations=[])],
            [dict(stations=first), dict(stations=first)],
            [dict(stations=first, totalStations=52),
             dict(stations=[first[-1], dict(stationId="51")])],
            [dict(stations=[dict(stationId=str(n)) for n in range(start, start + 50)],
                  totalStations=501) for start in range(1, 501, 50)],
        ):
            with self.subTest(pages=len(pages), count=pages[0].get("totalStations")):
                job = self.client.station_refresh()
                with patch.object(job.reader, "request", side_effect=pages):
                    job.fetch()
                with self.assertRaisesRegex(PandoraError, "incomplete"):
                    job.apply(self.client)
                self.assertEqual(self.client.station_images["ST:0:42"], COVER)
                self.assertEqual(self.restored().cached_stations(), ROWS)

    def test_detached_second_page_remembers_the_first_pages_total(self):
        first = [dict(stationId=str(i), name=str(i)) for i in range(1, 51)]
        jobs = []

        def show_page(rows):
            jobs.append(self.client.station_refresh(rows))
            return True

        with patch.object(self.client, "request", return_value=dict(stations=first, totalStations=51)):
            self.assertIsNone(self.client.stations(first_page=show_page))
        job, = jobs
        with patch.object(job.reader, "request", return_value=dict(stations=[])):
            job.fetch()
        with self.assertRaisesRegex(PandoraError, "incomplete"):
            job.apply(self.client)
        self.assertEqual(self.restored().cached_stations(), ROWS)
        self.assertIn("ST:1", self.client.station_ids)

    def test_last_page_can_end_exactly_at_fifty_without_a_reported_total(self):
        first = [dict(stationId=str(i), name=str(i)) for i in range(1, 51)]
        with patch.object(self.client, "request", side_effect=[dict(stations=first), dict(stations=[])]):
            complete = self.client.stations()
        self.assertEqual(len(complete), 50)
        self.assertEqual(self.restored().cached_stations(), complete)

    def test_created_station_appears_on_immediate_restart(self):
        self.client.seeds["seed"] = ("code", "query")
        created = {"stationId": "10", "name": "Morning Radio"}
        with patch.object(self.client, "request", return_value=created):
            self.client.create_station("seed")
        self.assertEqual(self.restored().cached_stations(), ROWS + [("ST:10", "Morning Radio")])

    def add_and_play(self):
        from native_pandora import Item
        from native_pandora_bridge import PlaybackBridge
        bridge = PlaybackBridge(self.client, Mock())
        self.addCleanup(bridge.shutdown)
        bridge._start_renderer = bridge._volume_job = Mock()
        bridge.stations = dict(ROWS)
        bridge.stations_loaded = True
        bridge.factories["seed"] = "Morning Radio"
        self.client.seeds["seed"] = ("code", "query")
        self.client.event = Mock()
        self.client.select = Mock(return_value=Item("ST:10", 1, "", "Song", "Track", "", "Artist", 5000, False))
        created = {"stationId": "10", "name": "Morning Radio", "artUrl": COVER}
        with patch.object(self.client, "request", return_value=created):
            bridge.command("create", dict(request=1, factory="seed", playAfter=True))
        return bridge, created

    def test_lagging_collection_after_add_and_play_cannot_erase_new_station(self):
        bridge, _ = self.add_and_play()
        with patch.object(DirectPandora, "request", return_value={"stations": [STATION, MIX]}):
            bridge.dispatch("progress", bridge.generation, 500)
            self.assertIsNotNone(bridge.station_refresh)
            bridge.dispatch(*bridge.inbox.get(timeout=3))
        self.assertTrue(bridge.started)
        self.assertEqual(bridge.stations["ST:10"], "Morning Radio")
        self.assertEqual(self.restored().cached_stations(), ROWS + [("ST:10", "Morning Radio")])
        self.assertEqual(self.client.station_images["ST:10"], COVER)

    def test_pause_during_add_and_play_collection_refresh(self):
        from threading import Event, current_thread
        bridge, created = self.add_and_play()
        owner, entered, release = current_thread(), Event(), Event()

        def delayed(*args):
            if current_thread() is not owner:
                entered.set()
                if not release.wait(4):
                    raise OSError("blocked collection")
            return {"stations": [created, STATION, MIX]}

        with patch.object(DirectPandora, "request", side_effect=delayed):
            try:
                bridge.dispatch("progress", bridge.generation, 500)
                self.assertTrue(entered.wait(2))
                self.assertTrue(bridge.started)
                bridge.command("pause", None)
                self.assertTrue(bridge.audio.paused)
            finally:
                release.set()
            bridge.dispatch(*bridge.inbox.get(timeout=3))
        self.assertTrue(bridge.paused)
        expected = [("ST:10", "Morning Radio")] + ROWS
        self.assertEqual(list(bridge.stations.items()), expected)
        self.assertEqual(self.restored().cached_stations(), expected)

    def test_optional_post_creation_refresh_cannot_renew_or_replace_the_live_session(self):
        bridge, _ = self.add_and_play()
        with patch.object(DirectPandora, "request", side_effect=SessionExpired("expired")) as request:
            bridge.dispatch("progress", bridge.generation, 500)
            bridge.dispatch(*bridge.inbox.get(timeout=3))
        request.assert_called_once()
        self.assertEqual(self.client.session, TOKEN)
        self.assertTrue(bridge.started)
        self.assertEqual(self.restored().cached_stations(), ROWS + [("ST:10", "Morning Radio")])

    def test_accepted_edit_survives_failed_confirmation_and_late_refresh(self):
        for action, name in (("rename", "New name"), ("remove", "")):
            job = self.client.station_refresh()
            with patch.object(job.reader, "request", return_value={"stations": [STATION, MIX]}):
                job.fetch()
            with patch.object(self.client, "request", side_effect=[{"success": True}, OSError("offline")]):
                with self.assertRaises(OSError):
                    self.client.edit_station("ST:0:42", action, name)
            self.assertIsNone(job.apply(self.client))
            expected = [("ST:0:42", name)] if name else []
            self.assertEqual(self.restored().cached_stations(), expected + [ROWS[1]])

    def test_stale_confirmation_cannot_undo_accepted_edit_or_replace_other_rows(self):
        for action, name in (("rename", "New name"), ("remove", "")):
            with self.subTest(action=action):
                self.fetch(self.client, STATION, MIX)
                job = self.client.station_refresh()
                stale = {"stations": [dict(STATION, artUrl=COVER + ".old")]}
                with patch.object(job.reader, "request", return_value=stale):
                    job.fetch()
                with patch.object(self.client, "request", side_effect=[{"success": True}, stale]):
                    with self.assertRaisesRegex(PandoraError, "not confirmed"):
                        self.client.edit_station("ST:0:42", action, name)
                self.assertIsNone(job.apply(self.client))
                expected = [("ST:0:42", name)] if name else []
                self.assertEqual(self.restored().cached_stations(), expected + [ROWS[1]])
                self.assertEqual(self.client.locked_stations, {"ST:7"})
                self.assertEqual(self.client.station_images["ST:0:42"], COVER)
                # A later explicit refresh must still be authoritative.
                self.assertEqual(self.fetch(self.client, STATION, MIX), ROWS)

    def test_only_owner_applies_a_refresh_and_only_once(self):
        job = self.client.station_refresh()
        with patch.object(job.reader, "request", return_value={"stations": [MIX]}):
            job.fetch()
        self.assertEqual(self.restored().cached_stations(), ROWS)
        self.assertEqual(self.client.station_images["ST:0:42"], COVER)
        self.assertEqual(job.apply(self.client), ROWS[1:])
        self.assertEqual(self.restored().cached_stations(), ROWS[1:])
        self.assertIsNone(job.apply(self.client))

    def test_newer_library_wins_over_late_reply(self):
        job = self.client.station_refresh()
        self.fetch(self.client, MIX)
        with patch.object(job.reader, "request", return_value={"stations": [STATION]}):
            job.fetch()
        self.assertIsNone(job.apply(self.client))
        self.assertEqual(self.restored().cached_stations(), ROWS[1:])
        self.assertEqual(self.client.locked_stations, {"ST:7"})

    def test_expired_reply_cannot_renew_or_clear_a_newer_token(self):
        job = self.client.station_refresh()
        with patch.object(job.reader, "request", side_effect=SessionExpired("expired")):
            job.fetch()
        self.client.session = "renewed"
        self.assertIsNone(job.apply(self.client))
        self.assertEqual(self.client.session, "renewed")
        self.assertEqual(self.client.cached_stations(), ROWS)

    def test_logout_clears_snapshot_even_if_remote_logout_fails_and_refresh_returns_late(self):
        job = self.client.station_refresh()
        with patch.object(self.client, "_post", side_effect=PandoraError("offline")):
            self.client.sign_out()
        self.client.session_store.clear.assert_called_once_with(expect_saved=True)
        self.assertFalse(self.path.exists())
        with patch.object(job.reader, "request", return_value={"stations": [MIX]}):
            job.fetch()
        self.assertIsNone(job.apply(self.client))
        self.assertFalse(self.path.exists())
        self.assertFalse(self.client.station_ids)

    def test_signing_out_a_previous_listener_does_not_clear_another_library(self):
        other = self.restored("other", "other-session")
        self.fetch(other, MIX)
        self.client.session_store.load.return_value = other.session_store.load.return_value
        with patch.object(self.client, "_post", return_value={}) as revoke:
            self.assertTrue(self.client.sign_out())
        self.assertEqual(revoke.call_args.args[-1], TOKEN)
        self.client.session_store.clear.assert_not_called()
        self.assertEqual(other.cached_stations(), ROWS[1:])


if __name__ == "__main__":
    unittest.main()
