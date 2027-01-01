"""Check bridge behavior with local fixtures and no account or internet."""

import json
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from dataclasses import replace
from http.client import HTTPResponse
from io import BytesIO
import base64
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, "build/tv/assets/chaquopy/app.imy")
from native_pandora_rest import _track
from native_pandora_rest_session import LOGIN, LOGOUT, STATIONS, SessionExpired

import engine
import station_art_cache

PHOTO = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")


class Vault:
    value = ""

    def save(self, s):
        self.value = s
        return True

    def clear(self):
        self.value = ""
        return True

    def load(self):
        return self.value


def call(action, x="", y="", ms=0):
    return json.loads(engine.dispatch(action, x, y, ms))


class DiagnosticPrivacy(unittest.TestCase):
    def test_runtime_logs_exclude_raw_throwables(self):
        # Exception messages and stack traces may include a private path or URL.
        for source in Path(__file__).parent.glob("*.java"):
            code = source.read_text(encoding="utf-8")
            self.assertNotIn(".printStackTrace(", code, source.name)
            self.assertNotRegex(code, r"Log\.[ew]\([^;]*,\s*(e|ex|error|throwable)\s*\)", source.name)


class FullscreenTouchRouting(unittest.TestCase):
    def test_fullscreen_has_no_exit_pill_or_special_hit_target(self):
        base = Path(__file__).resolve().parent
        full = (base / "FullScreen.java").read_text()
        deck = (base / "Deck.java").read_text()
        self.assertNotIn('d.target(10,', full)
        self.assertNotIn('"Exit"', full)
        self.assertNotIn('pressedArea==10', deck)
        self.assertNotIn('area==10', deck)
        # The visible note keeps its touch action; unoccupied visualizer taps
        # dispatch through the normal Back key, as do physical remote keys.
        self.assertIn('d.target(9,', full)
        self.assertIn('activateTarget(pressedArea, pressedItem,', deck)
        self.assertIn('activateTarget(areas[n], items[n], false)', deck)
        self.assertIn('area==9 && full', deck)
        self.assertIn('pressedArea==-1 && (popup!=0 || full)) key(KEYCODE_BACK,0)', deck)
        self.assertIn('key == KEYCODE_BACK || key == KEYCODE_DPAD_UP || key == KEYCODE_DPAD_DOWN', deck)
        self.assertIn('Tap the visualizer or press Back to return', deck)


    def test_fullscreen_right_uses_the_visible_effect_cycle(self):
        # AudioTest exhausts Shuffle.nextSelection. Ensure the remote uses it
        # rather than advancing through every menu item (including Off).
        deck = (Path(__file__).resolve().parent / "Deck.java").read_text()
        handler = deck.split("void nextVisualizer() {", 1)[1].split("}", 1)[0]
        self.assertIn("rotation.nextSelection()", handler)
        self.assertIn("nextVisualizer();", deck.split("boolean key(int key, int repeat)", 1)[1])

    def test_footer_keeps_targets_without_shared_pill(self):
        deck = (Path(__file__).resolve().parent / "Deck.java").read_text()
        self.assertNotIn("footerPlate(", deck)
        self.assertIn("target(0,k,x-17,478,34,41)", deck)
        self.assertIn("footerTime(elapsed, 350)", deck)
        self.assertIn("footerTime(total, 610)", deck)
        self.assertIn("footerTrackStart(elapsedWidth)", deck)


class Port(unittest.TestCase):
    def setUp(self):
        self.v = Vault()
        engine.client = None
        engine.current = None
        engine.station_cache = None
        self.assertFalse(call("boot", self.v)["signed"])

    def test_audio_requires_a_complete_nonempty_response(self):
        engine.current = _track("ST:1", 7, dict(
            trackType="Track", trackToken="fixture", audioURL="https://audio.pandora.com/track"))
        block = b"a" * 65536
        for length, body, expected in [
            (65537, block, False), (65537, b"short", False), (0, b"", False),
            (None, b"", False), (None, block, True), (65536, block, True),
            (65537, block + b"b", True),
        ]:
            with self.subTest(length=length, received=len(body)), tempfile.TemporaryDirectory() as folder:
                # HTTPResponse.read(size) can return an empty block without
                # raising IncompleteRead when the server closes too early.
                header = b"" if length is None else f"Content-Length: {length}\r\n".encode()
                stream = BytesIO(b"HTTP/1.1 200 OK\r\n" + header + b"\r\n" + body)
                response = HTTPResponse(Mock(makefile=Mock(return_value=stream)))
                response.begin()
                with patch("engine.build_opener") as opener:
                    opener.return_value.open.return_value = response
                    path = engine.audio(7, folder)
                if expected:
                    self.assertEqual(Path(path).read_bytes(), body)
                else:
                    self.assertEqual(path, "")
                    self.assertEqual(list(Path(folder).iterdir()), [])

    def test_audio_discarded_if_station_changes_at_end_of_download(self):
        engine.current = _track("ST:1", 7, dict(
            trackType="Track", trackToken="fixture", audioURL="https://audio.pandora.com/track"))

        class DelayedEnd(BytesIO):
            def read(self, n):
                chunk = super().read(n)
                if not chunk:
                    engine.current = replace(engine.current, source="ST:2")
                return chunk

        with tempfile.TemporaryDirectory() as folder, patch("engine.build_opener") as opener:
            opener.return_value.open.return_value = DelayedEnd(b"audio")
            self.assertEqual(engine.audio(7, folder), "")
            self.assertEqual(list(Path(folder).iterdir()), [])

    def test_album_lookup_without_playback_url(self):
        engine.current = _track("ST:1", 0, dict(trackType="Track", trackToken="fixture",
            artistName="Styles P", songTitle="Good Times", albumTitle="A Gangster And A Gentleman",
            audioURL="https://audio.pandora.com/track"))
        engine.client.session = "fixture"
        with patch.object(engine.client, "catalog_reader") as reader, patch("engine.build_opener") as opener:
            lookup = reader.return_value.album_covers
            lookup.return_value = ["https://cont-1.p-cdn.com/cover"]
            opener.return_value.open.return_value = BytesIO(PHOTO)
            self.assertEqual(engine.art(0), PHOTO)
            lookup.assert_called_once_with(engine.current.artist, engine.current.album)
            def skip(*args):
                engine.current = None
                return lookup.return_value
            lookup.side_effect = skip
            self.assertFalse(engine.art(0))
            opener.return_value.open.assert_called_once()

    def test_first_song_cover_fallback_is_bounded_to_the_current_track(self):
        url = "https://cont-1.p-cdn.com/"
        row = dict(trackType="Track", songTitle="First song", trackToken="fixture",
                   audioURL="https://audio.pandora.com/track",
                   albumArt=[dict(size=n,url=url + str(n)) for n in (640, 960)])
        engine.current = _track("ST:1", 0, row)
        with patch("engine.build_opener") as opener:
            opener.return_value.open.side_effect = [OSError("preferred cover unavailable"), BytesIO(PHOTO)]
            self.assertEqual(engine.art(0), PHOTO)
            self.assertEqual([c.args[0] for c in opener.return_value.open.call_args_list],
                             [url + "960", url + "640"])

        def switch(*args, **kwargs):
            engine.current = replace(engine.current, source="ST:2")
            return BytesIO(PHOTO)

        with patch("engine.build_opener") as opener:
            opener.return_value.open.side_effect = switch
            self.assertFalse(engine.art(0))
            opener.return_value.open.assert_called_once()

    def test_station_switch_rejects_explicit_other_station_without_parroting_selected_title(self):
        engine.client.session = "fixture"
        engine.client.station_ids = {"ST:1": "1", "ST:2": "2"}
        song = dict(type="Track", index=9, trackToken="fixture", pandoraId="TR:1",
                    audioUrl="https://audio.pandora.com/test", songName="Station fixture")
        with patch.object(engine.client, "request", side_effect=[
            {"item": {**song, "stationId": 1}},
            {"item": {**song, "stationId": 2}, "source": {"pandoraId": "ST:0:2"}},
        ]) as request:
            result = call("play", "ST:2")
            self.assertIn("different station", result["error"])
            self.assertNotIn("track", result)
            self.assertIsNone(engine.current)
            self.assertEqual(call("play", "ST:2")["track"]["source"], "ST:2")
        self.assertEqual([call.args[1]["sourceId"] for call in request.call_args_list], ["ST:0:2", "ST:0:2"])

    def test_station_art_pages(self):
        host = "https://cont-1.p-cdn.com/"
        sizes = [dict(size=n, url=host + str(n)) for n in (90, 500, 130)]
        page = [dict(stationId=str(i), name="Radio", art=sizes) for i in range(1, 51)]
        last = dict(stationId="51", name="Last", art=[{"url": "https://example.org/x"}])
        with patch.object(
            engine.DirectPandora,
            "request",
            side_effect=[
                dict(stations=page, totalStations=51),
                dict(stations=[last], totalStations=51),
            ],
        ) as request:
            rows = call("stations")["rows"]
            self.assertEqual(request.call_count, 2)
            self.assertEqual(rows[0], ["ST:1", "Radio", host + "500"])
            self.assertEqual(rows[-1], ["ST:51", "Last", ""])
        with patch.object(
            engine.DirectPandora,
            "request",
            return_value=dict(stations=[dict(stationId="1", name="Radio")]),
        ):
            self.assertEqual(call("stations")["rows"], [["ST:1", "Radio", ""]])

    def launch(self, directory, preview=None):
        engine.client = engine.station_cache = engine.current = None
        return json.loads(engine.dispatch("boot", self.v, directory, 0, preview))

    def radio_login(self, email="fixture@example.invalid", remember=0, *, empty=False):
        stations = [] if empty else [dict(stationId="1", name="Saved")]
        with patch.object(engine.client, "_authenticate", return_value="fixture"), \
                patch.object(engine.client, "request", return_value=dict(stations=stations)):
            return call("login", email, "fixture", remember)

    def test_radio_from_packaged_directory_is_local_and_never_reports_playback(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.assertIn("error", call("play", "FM:wpdh"))
            self.radio_login()
            with patch.object(engine.client, "request") as request, \
                    patch.object(engine.client, "event") as event, \
                    patch.object(engine, "build_opener") as opener:
                row = call("radio-search", "101.5")["results"][0]
                self.assertEqual(row[:2], ["FM:wpdh", "101.5 WPDH"])
                self.assertTrue(row[2].startswith("https://"))
                self.assertEqual(len(row[3]), 64)
                self.assertIn("NY", row[4])
                self.assertEqual(call("search", "WRRV")["results"][0][0], "FM:wrrv")
                self.assertFalse(engine.client.radio.stations())
                self.assertIn("error", call("create", "FM:outside-directory"))
                response = call("play", "FM:wpdh")
                self.assertNotIn("created", response)
                track = response["track"]
                self.assertEqual((track["kind"], track["artist"]), ("live", row[4]))
                self.assertFalse(any(track[k] for k in ("length_ms", "can_skip", "can_rate", "can_snooze")))
                idx = track["index"]
                stream = engine.live_stream(idx)
                self.assertTrue(stream.startswith("https://"))
                self.assertNotIn(stream, json.dumps(response))
                self.assertFalse(engine.audio(idx, directory))
                self.assertEqual(engine.lines(idx, 0), "[]")
                for command in ("started", "paused", "ended", "recover-end", "skip", "rate", "snooze"):
                    self.assertEqual(call(command, str(idx)), dict(signed=True))
                self.assertIn("error", call("remove", "FM:wpdh"))
                self.assertEqual(call("create", "FM:wrrv")["created"][0], "FM:wrrv")
                self.assertEqual(engine.live_stream(idx), stream)
                next_track = call("play", "FM:wrrv")["track"]
                self.assertNotEqual(next_track["index"], idx)
                self.assertFalse(engine.live_stream(idx))
                self.assertFalse(engine.art(idx))
                request.assert_not_called()
                event.assert_not_called()
                opener.assert_not_called()

    def test_slow_add_publishes_live_first_and_rejects_stale_pandora_results(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            preview, resume = Event(), Event()
            pages = []
            def wait_for_network(*_):
                self.assertTrue(resume.wait(5))
                return [("SF:mcR1", "Artist", "")]
            callback = Mock()
            callback.accept.side_effect = lambda data: (pages.append(json.loads(data)), preview.set())
            with patch.object(engine.client, "search_factories", side_effect=wait_for_network):
                job = engine.CatalogLookup("Poughkeepsie")
                with ThreadPoolExecutor(max_workers=1) as pool:
                    finished = pool.submit(job.fetch, callback)
                    try:
                        self.assertTrue(preview.wait(3))
                        self.assertEqual(pages[0][0][0], "FM:wpdh")
                        self.assertFalse(finished.done())
                        self.assertEqual(call("play", "FM:wrrv")["track"]["source"], "FM:wrrv")
                        next_job = engine.CatalogLookup("WRRV")
                    finally:
                        resume.set()
                    finished.result()
                self.assertIn("error", json.loads(job.finish()))
                next_job.fetch(callback)
                self.assertEqual(json.loads(next_job.finish())["results"][0][0], "FM:wrrv")
                self.assertFalse(engine.client.seeds)

    def test_radio_add_search_merges_pandora_and_falls_back_to_local(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            with patch.object(engine.client, "search_factories", return_value=[("SF:mcR1", "Artist", "")]):
                found = call("search", "Hudson Valley")["results"]
                self.assertEqual(found[-1][0], "SF:mcR1")
                self.assertIn("FM:wrrv", [row[0] for row in found])
            with patch.object(engine.client, "search_factories", side_effect=engine.PandoraError("Offline")):
                self.assertTrue(call("search", "Hudson Valley")["results"])
                self.assertEqual(call("search", "zzzzzzzzzzzzzz")["error"], "Offline")

    def test_live_tune_precedes_slow_outgoing_event_and_does_not_rewrite_saved_stations(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            row = call("create", "FM:wpdh")["created"]
            previous = engine.Item("ST:1", 5, "", "Song", "Track", "", "Artist", 1000, False)
            engine.current = previous
            with patch.object(engine.client, "event") as pause, \
                    patch.object(engine.client.radio, "save") as save, \
                    patch.object(engine.client.radio, "get") as get, \
                    patch.object(engine, "build_opener") as network:
                response = call("play", "FM:wpdh", "5")
                self.assertNotIn("created", response)
                self.assertEqual(response["track"]["logoKey"], row[3])
                self.assertTrue(engine.live_stream(response["track"]["index"]))
                pause.assert_not_called()
                call("pause-previous", "5", "", 670)
                call("pause-previous", "5", "", 670)
                pause.assert_called_once_with("paused", previous, 670)
                self.assertEqual(call("play", "FM:wpdh")["track"]["source"], "FM:wpdh")
                save.assert_not_called()
                get.assert_not_called()
                network.assert_not_called()

    def test_radio_labels_fallback_alias_and_search_thumbnail_are_local(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            radio = engine.client.radio
            station = dict(radio.search("wpdh")[0], callSign="WPDH", frequency="101.5", scope="local")
            with patch.object(radio, "search", return_value=[station]), \
                    patch.object(engine.client, "search_factories") as search, \
                    patch("radio_logos._download") as fetch:
                found = call("search", "101.5")["results"][0]
                self.assertEqual(found[5:], ["local", "WPDH", "101.5"])
                logo = engine.station_art(found[2], True, True)
                self.assertTrue(logo.startswith(b"\xff\xd8") and logo.endswith(b"\xff\xd9"))
                with patch.object(radio, "save", side_effect=AssertionError("Implicit save")):
                    track = call("play", "FM:wpdh")["track"]
                self.assertEqual(track["mark"], "WPDH")
                engine.client.replace_radio([dict(station, callSign="", name="Renamed")])
                self.assertEqual(call("play", "FM:wpdh")["track"]["mark"], "101.5")
                self.assertEqual(call("radio-search", "WPDH")["results"][0][1], station["name"])
                search.assert_not_called()
                fetch.assert_not_called()

    def test_search_scopes_remain_local_and_removing_an_alias_keeps_the_catalog_name(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            with patch.object(engine.client, "request") as request, patch("radio_logos._download") as fetch:
                prior = call("play", "FM:wrrv")["track"]["index"]
                local = call("search", "local")["results"]
                national = call("search", "national")["results"]
                self.assertTrue(local and all(row[5] == "local" for row in local))
                self.assertTrue(national and all(row[5] == "national" for row in national))
                self.assertIn("FM:npr", [row[0] for row in national])
                self.assertEqual(call("search", "96.9")["results"][0][0], "FM:wrrv")
                found = call("radio-search", "Poughkeepsie")["results"]
                wpdh = next(row for row in found if row[0] == "FM:wpdh")
                self.assertEqual(wpdh[5:], ["local", "WPDH", "101.5"])
                for search in ("radio-search", "search"):
                    self.assertEqual(call(search, "WPDH")["results"][0], wpdh)
                    self.assertEqual(call("create", "FM:wpdh")["created"], wpdh)
                    renamed = call("rename", "FM:wpdh", "Private Favorite")["rows"]
                    self.assertEqual(renamed[-1][1], "Private Favorite")
                    # An explicit alias still counts if a directory refresh now matches it.
                    same = call("rename", "FM:wpdh", wpdh[1])["rows"]
                    self.assertEqual(same[-1], wpdh + [True])
                    # The UI overlays this canonical copy with saved rows by ID.
                    # Removing the saved copy must also remove the only alias.
                    self.assertEqual(call(search, "WPDH")["results"][0], wpdh)
                    removed = call("remove", "FM:wpdh")["rows"]
                    self.assertNotIn("FM:wpdh", [row[0] for row in removed])
                    self.assertEqual(call(search, "WPDH")["results"][0], wpdh)
                    self.assertEqual(engine.current.index, prior)
                    self.assertTrue(engine.live_stream(prior))
                request.assert_not_called()
                fetch.assert_not_called()

    def test_return_from_personal_preserves_saved_radio_without_a_stale_stream(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login()
            with patch.object(engine.client, "request") as request:
                call("create", "FM:wpdh")
                idx = call("play", "FM:wpdh")["track"]["index"]
                self.assertTrue(engine.live_stream(idx))
                restored = call("boot", self.v, directory)
                self.assertEqual(restored["rows"][-1][0], "FM:wpdh")
                self.assertFalse(engine.live_stream(idx))
                self.assertEqual([row[0] for row in call("remove", "FM:wpdh")["rows"]], ["ST:1"])
                request.assert_not_called()

    def test_radio_edits_survive_refresh_and_token_only_restore_per_account(self):
        with tempfile.TemporaryDirectory() as directory, \
                patch.object(engine.TVPandora, "_post", return_value={}):
            self.launch(directory)
            first = self.radio_login()
            job = engine.client.station_refresh()
            with patch.object(job.reader, "request", return_value=dict(stations=[dict(stationId="1", name="New")])):
                job.fetch()
            call("create", "FM:wpdh")
            idx = call("play", "FM:wpdh")["track"]["index"]
            renamed = call("rename", "FM:wpdh", "My local station")
            self.assertEqual([row[1] for row in renamed["rows"]], ["Saved", "My local station"])
            self.assertEqual(engine.current.name, "My local station")
            self.assertIs(renamed["rows"][-1][8], True)
            self.assertEqual([row[1] for row in call("refresh", job)["rows"]], ["New", "My local station"])
            restored = self.launch(directory)
            self.assertTrue(restored["cached"])
            self.assertEqual(restored["radioScope"], first["radioScope"])
            self.assertEqual(restored["rows"][-1][1], "My local station")
            self.assertFalse(engine.live_stream(idx))
            late = engine.client.station_refresh()
            self.assertFalse(call("logout")["signed"])
            self.assertEqual(call("radio-search", "wpdh")["results"], [])
            other = self.radio_login("second@example.invalid", 1)
            self.assertNotEqual(other["radioScope"], first["radioScope"])
            self.assertEqual([row[0] for row in other["rows"]], ["ST:1"])
            self.assertNotIn("rows", call("refresh", late))
            call("logout")
            back = self.radio_login("FIXTURE@example.invalid", 1)
            self.assertEqual(back["radioScope"], first["radioScope"])
            self.assertEqual(back["rows"][-1][1], "My local station")
            self.assertEqual([row[0] for row in call("remove", "FM:wpdh")["rows"]], ["ST:1"])

    def test_directory_tuning_never_populates_my_stations(self):
        with tempfile.TemporaryDirectory() as directory:
            self.launch(directory)
            self.radio_login(remember=1)
            for query in ("local", "nationwide", "metro:Chicago, IL", "WPDH"):
                row = call("radio-search", query)["results"][0]
                response = call("play", row[0])
                self.assertNotIn("created", response)
                self.assertEqual(response["track"]["logoKey"], row[3])
                self.assertFalse(engine.client.radio.stations())
            self.assertEqual([row[0] for row in self.launch(directory)["rows"]], ["ST:1"])
            self.assertEqual(call("create", "FM:wpdh")["created"][0], "FM:wpdh")
            self.assertEqual([row[0] for row in self.launch(directory)["rows"]], ["ST:1", "FM:wpdh"])

    def test_market_and_nationwide_marks_are_in_the_package(self):
        with tempfile.TemporaryDirectory() as directory, patch("radio_logos._download") as fetch:
            self.launch(directory)
            self.radio_login()
            areas = call("radio-areas")["areas"]
            self.assertEqual(len(set(areas)), 50)
            self.assertEqual(areas, sorted(areas))
            self.assertEqual(call("radio-search", "metro:unknown")["results"], [])
            for q in ["nationwide"] + ["metro:" + name for name in areas]:
                rows = call("radio-search", q, "", 200)["results"]
                self.assertEqual(len(rows), len({row[0] for row in rows}))
                if q == "nationwide":
                    self.assertGreaterEqual(len(rows), 100)
                    self.assertEqual(call("radio-search", q)["results"], rows[:30])
                    self.assertIn("FM:npr", [row[0] for row in rows])
                else:
                    self.assertEqual(len(rows), 5, q)
                for row in rows:
                    self.assertEqual(row[5], "national" if q == "nationwide" else "local")
                    self.assertTrue(engine.station_art(row[2], True, True), (q, row[1]))
                    self.assertTrue(engine.client.radio.url(row[0]).startswith("https://"))
            fetch.assert_not_called()

    def test_first_launch_radio_logos_work_from_apk_without_network_or_cache(self):
        with tempfile.TemporaryDirectory() as directory, patch("radio_logos._download") as fetch:
            self.launch(directory)
            self.radio_login(empty=True)
            local = call("radio-search", "local")["results"]
            self.assertGreaterEqual(len(local), 13)
            for row in local:
                self.assertTrue(engine.station_art(row[2], True, True), row[1])
            marks = set()
            for station in ("wpdh", "wrrv"):
                found = call("radio-search", station + " radio")["results"][0]
                self.assertEqual(found[0], "FM:" + station)
                mark = engine.station_art(found[2], True, True)
                self.assertTrue(mark.startswith(b"\xff\xd8") and len(mark) > 20000)
                marks.add(found[3])
                track = call("play", found[0])["track"]
                self.assertEqual(track["logoKey"], found[3])
                self.assertTrue(engine.art(track["index"]) == mark)
                engine.invalid_station_art(found[2])
                self.assertTrue(engine.station_art(found[2], True, True) == mark)
            self.assertEqual(len(marks), 2)
            fetch.assert_not_called()

    def test_radio_cover_reuses_logo_and_saved_radio_opens_without_pandora_rows(self):
        with tempfile.TemporaryDirectory() as directory, patch("radio_logos._download", return_value=PHOTO) as fetch:
            self.launch(directory)
            self.radio_login(empty=True)
            # Use an unbundled mark for the download/invalidation fallback.
            station = next(row[0] for row in call("radio-search", "jazz", "", 100)["results"]
                           if row[2] and not engine.packaged_mark(row[2]))
            saved = call("create", station)["created"]
            url = saved[2]
            self.assertFalse(engine.station_art(url, True, True))
            fetch.assert_not_called()
            self.assertEqual(engine.station_art(url, True), PHOTO)
            with patch.object(engine.TVPandora, "request") as request:
                restored = self.launch(directory)
                self.assertEqual(restored["rows"], [saved])
                self.assertTrue(restored["cached"])
                idx = call("play", station)["track"]["index"]
                self.assertEqual(engine.art(idx), PHOTO)
                request.assert_not_called()
            fetch.assert_called_once_with(url)
            engine.invalid_station_art(url)
            self.assertFalse(engine.station_art(url, True, True))
            song = dict(type="Track", index=9, trackToken="fixture", pandoraId="TR:1",
                        audioUrl="https://audio.pandora.com/test", songName="Song")
            engine.client.station_ids = {"ST:1": "1"}
            with patch.object(engine.client, "request", return_value=dict(item=song)):
                self.assertEqual(call("play", "ST:1")["track"]["source"], "ST:1")
            self.assertFalse(engine.live_stream(idx))

    def test_first_page_is_available_before_the_rest_and_never_saved_alone(self):
        self.v.value = json.dumps(["d57c4d27-9b18-46d2-aba8-9c363dde6599", "fixture"])
        url = "https://cont-1.p-cdn.com/cover"
        first = [dict(stationId=str(i), name=f"Radio {i}", artUrl=url) for i in range(1, 51)]
        pages = []
        preview = Mock()
        preview.accept.side_effect = lambda payload: pages.append(json.loads(payload))

        def serve(_, payload):
            if payload["startIndex"] == 0:
                return dict(stations=first, totalStations=51)
            self.assertEqual(len(pages[0]["rows"]), 50)
            self.assertEqual(pages[0]["rows"][0], ["ST:1", "Radio 1", url, station_art_cache.cache_key(url)])
            self.assertTrue(pages[0]["radioScope"])
            self.assertFalse(engine.client.station_cache.exists())
            self.assertEqual(engine.client.station_ids["ST:1"], "1")
            return dict(stations=[dict(stationId="51", name="Last")], totalStations=51)

        with tempfile.TemporaryDirectory() as directory:
            with patch.object(engine.DirectPandora, "request", side_effect=serve):
                response = self.launch(directory, preview)
                self.assertTrue(response["paged"])
                self.assertEqual(len(response["rows"]), 50)
                job = engine.client.launch_refresh(True)
                job.fetch()
                response["rows"] = call("refresh", job)["rows"]
            self.assertEqual(pages[0]["radioScope"], response["radioScope"])
            self.assertEqual(len(response["rows"]), 51)
            preview.accept.assert_called_once()
            with patch.object(engine.DirectPandora, "request") as request:
                self.assertEqual(self.launch(directory)["rows"], response["rows"])
                request.assert_not_called()

    def test_saved_library_plays_before_background_refresh_returns(self):
        self.v.value = json.dumps(["d57c4d27-9b18-46d2-aba8-9c363dde6599", "fixture"])
        url = "https://cont-1.p-cdn.com/cover"
        station = dict(stationId="2", pandoraId="ST:shared:42", name="Radio", artUrl=url)
        song = dict(type="Track", index=9, trackToken="fixture", pandoraId="TR:1",
                    audioUrl="https://audio.pandora.com/test", songName="Song")
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(engine.DirectPandora, "request", return_value=dict(stations=[station])):
                live = self.launch(directory)
            with patch.object(engine, "_station_image", return_value=PHOTO):
                self.assertEqual(engine.station_art(url, True), PHOTO)
            with patch.object(engine.DirectPandora, "request") as request:
                saved = self.launch(directory)
                self.assertTrue(saved["cached"])
                self.assertEqual(saved["rows"], live["rows"])
                self.assertEqual(engine.station_art(url, True, True), PHOTO)
                request.assert_not_called()
            job = engine.client.station_refresh()
            fetching, release = Event(), Event()

            def slow_read(*args):
                fetching.set()
                self.assertTrue(release.wait(5))
                return dict(stations=[dict(station, name="Renamed")])

            with ThreadPoolExecutor(1) as executor, patch.object(job.reader, "request", side_effect=slow_read):
                worker = executor.submit(job.fetch)
                try:
                    self.assertTrue(fetching.wait(5))
                    with patch.object(engine.client, "request", return_value=dict(item=song)) as play:
                        track = call("play", "ST:shared:42")["track"]
                    self.assertEqual(play.call_args.args[1]["sourceId"], "ST:shared:42")
                    self.assertEqual(track["source"], "ST:shared:42")
                finally:
                    release.set()
                worker.result(timeout=5)
            self.assertEqual(call("refresh", job)["rows"][0][1], "Renamed")
            self.assertEqual(engine.current.source, "ST:shared:42")

    def test_late_or_failed_refresh_cannot_leak_a_previous_library(self):
        self.v.value = json.dumps(["d57c4d27-9b18-46d2-aba8-9c363dde6599", "fixture"])
        previous = dict(stations=[dict(stationId="1", name="Shuffle", isShuffle=True)])
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(engine.DirectPandora, "request", return_value=previous):
                self.launch(directory)
            self.assertTrue(self.launch(directory)["cached"])
            offline = engine.client.station_refresh()
            with patch.object(offline.reader, "request", side_effect=engine.PandoraError("Offline")):
                offline.fetch()
            self.assertEqual(call("refresh", offline), dict(error="Offline", signed=True))
            self.assertIn("cannot be changed", call("remove", "ST:1")["error"])
            late = engine.client.station_refresh()
            with patch.object(late.reader, "request", return_value=previous):
                late.fetch()
            snapshot = engine.client.station_cache
            with patch.object(engine.client, "_post", return_value={}):
                call("logout")
            self.assertFalse(snapshot.exists())
            self.v.value = json.dumps(["f2dfe3a4-40ef-46fa-8e57-af4ab78e09bd", "other"])
            with patch.object(engine.DirectPandora, "request", return_value=dict(stations=[])):
                self.assertEqual(self.launch(directory)["rows"], [])
            self.assertNotIn("rows", call("refresh", late))
            self.assertFalse(engine.client.station_ids)

    def test_manage_stations(self):
        engine.client.session = "fixture"
        engine.client.station_ids = {"ST:1": "1"}
        with patch.object(engine.client, "request", side_effect=[
            {}, {"stations": [{"stationId": "1", "name": "Late night"}]},
            {}, {"stations": []},
        ]):
            self.assertEqual(call("rename", "ST:1", "Late night")["rows"], [["ST:1", "Late night", ""]])
            self.assertEqual(call("remove", "ST:1")["rows"], [])
            self.assertIn("error", call("remove", "ST:1"))

    def test_search_thumbnails(self):
        url = "https://mediaserver-cont-1.pandora.com/image.jpg"
        artists = [
            dict(musicId="R10", artistName="Artist", art=[dict(size=90, url=url)])
        ]
        with patch.object(
            engine.DirectPandora, "request", return_value=dict(artists=artists)
        ):
            self.assertEqual(
                call("search", "Artist")["results"], [["SF:mcR10", "Artist", url]]
            )

    def test_add_is_explicit_and_does_not_interrupt_playback(self):
        previous = engine.current = _track("ST:1", 7, dict(
            trackType="Track", trackToken="fixture", audioURL="https://audio.pandora.com/audio"))
        engine.client.session = "fixture"
        url = "https://cont-1.p-cdn.com/artist.jpg"
        artists = [dict(musicId="R10", artistName="Artist", art=[dict(size=90, url=url)])]
        with patch.object(engine.client, "request", return_value=dict(artists=artists)) as request:
            factory = call("search", "Artist")["results"][0][0]
            self.assertIn("error", call("play", factory))
            self.assertEqual(request.call_count, 1)
        with patch.object(engine.client, "create_station", create=True,
                          return_value=("ST:2", "Artist Radio")) as save:
            created = call("create", factory)["created"]
            self.assertEqual(created, ["ST:2", "Artist Radio", url])
            self.assertIs(engine.current, previous)
            engine.client.station_ids["ST:2"] = "2"
            song = dict(type="Track", index=9, trackToken="new", pandoraId="TR:1",
                        audioUrl="https://audio.pandora.com/test", interactions=["SKIP", "THUMB"])
            with patch.object(engine.client, "request", side_effect=[
                engine.PandoraError("Playback unavailable"), {"item": song},
            ]):
                self.assertIn("error", call("play", created[0]))
                self.assertIs(engine.current, previous)
                self.assertEqual(call("play", created[0])["track"]["source"], "ST:2")
            save.assert_called_once_with(factory)

    def test_legacy_public_station_image(self):
        path = "/images/public/int/1/cover_130W_130H.jpg"
        url = "https://mediaserver-cont-1.pandora.com" + path
        with patch.object(
            engine, "_station_image", side_effect=[b"", b"original"]
        ) as fetch:
            self.assertEqual(engine.station_art(url), b"original")
            self.assertEqual(
                fetch.call_args_list[0].args, ("https://cont-1.p-cdn.com" + path,)
            )
            self.assertEqual(fetch.call_args_list[1].args, (url,))

    def test_thumbnail_download(self):
        url = "https://cont-1.p-cdn.us/thumb"
        self.assertEqual(
            engine.thumbnail(dict(artUrl=url.replace("https:", "http:"))), url
        )
        with patch.object(station_art_cache, "build_opener") as opener:
            fetch = opener.return_value.open
            self.assertFalse(engine.station_art("https://example.org/image"))
            fetch.assert_not_called()
            fetch.return_value = BytesIO(PHOTO)
            self.assertEqual(engine.station_art(url), PHOTO)
            fetch.return_value = BytesIO(b"x" * 1048577)
            self.assertFalse(engine.station_art(url))
            fetch.side_effect = TimeoutError
            self.assertFalse(engine.station_art(url))

    def test_saved_thumbnail_survives_restart_but_search_does_not_persist(self):
        url = "https://cont-1.p-cdn.com/cover"
        search = "https://cont-1.p-cdn.com/search"
        stations = {"stations": [{"stationId": "1", "name": "Station", "artUrl": url}]}
        with tempfile.TemporaryDirectory() as directory:
            call("boot", self.v, directory)
            with patch.object(engine.client, "request", return_value=stations):
                call("stations")
            with patch.object(engine, "_station_image", return_value=PHOTO) as fetch:
                self.assertEqual(engine.station_art(search), PHOTO)
                self.assertEqual(engine.station_art(url, saved=True), PHOTO)
                self.assertEqual(fetch.call_count, 2)
                self.assertIsNone(engine.station_cache.path(search))
            engine.client = engine.station_cache = None
            call("boot", self.v, directory)
            with patch.object(engine.client, "request", return_value=stations):
                call("stations")
            with patch.object(engine, "_station_image") as fetch:
                self.assertEqual(engine.station_art(url, saved=True), PHOTO)
                fetch.assert_not_called()
            call("logout")
            self.assertFalse(list((Path(directory) / "saved-station-art").iterdir()))

    def test_saved_thumbnails_reuse_rotated_links_and_detect_replacements(self):
        base = "https://cont-1.p-cdn.com/images/public/int/1/c.jpg"
        url = base + "?Expires=42&Signature=old&v=3"
        rotated = base.replace("cont-1", "cont-2") + "?Expires=84&Signature=new&v=3"
        updated = rotated.replace("v=3", "v=4")

        def station(link):
            response = {"stations": [{"stationId": "1", "name": "Station", "artUrl": link}]}
            with patch.object(engine.client, "request", return_value=response):
                return call("stations")["rows"][0]

        with tempfile.TemporaryDirectory() as directory, patch.object(
                engine, "_station_image", return_value=PHOTO) as fetch:
            call("boot", self.v, directory)
            row = station(url)
            self.assertEqual(row[2], url)
            self.assertFalse(engine.station_art(url, True, True))
            fetch.assert_not_called()
            self.assertEqual(engine.station_art(url, True), PHOTO)
            engine.client = engine.station_cache = None
            call("boot", self.v, directory)
            self.assertEqual(station(rotated)[3], row[3])
            self.assertEqual(engine.station_art(rotated, True, True), PHOTO)
            self.assertFalse(engine.station_art(url, True))
            self.assertNotEqual(station(updated)[3], row[3])
            self.assertFalse(engine.station_art(updated, True, True))
            fetch.assert_called_once_with(url)

    def test_create_admits_art_before_refresh_and_invalid_decode_refills(self):
        url = "https://cont-1.p-cdn.com/new"
        with tempfile.TemporaryDirectory() as directory, patch.object(
                engine, "_station_image", return_value=PHOTO) as fetch:
            call("boot", self.v, directory)
            engine.client.search_images["SF:mcR10"] = url
            with patch.object(engine.client, "create_station", return_value=("ST:2", "New")):
                created = call("create", "SF:mcR10")["created"]
            self.assertEqual(created, ["ST:2", "New", url, station_art_cache.cache_key(url)])
            self.assertEqual(engine.station_art(url, True), PHOTO)
            self.assertEqual(engine.station_art(url, True, True), PHOTO)
            engine.invalid_station_art(url)
            self.assertFalse(engine.station_art(url, True, True))
            self.assertEqual(engine.station_art(url, True), PHOTO)
            self.assertEqual(fetch.call_count, 2)

    def test_session(self):
        with (
            patch.object(engine.client, "_authenticate", return_value="mock-session"),
            patch.object(engine.client, "stations", return_value=[["ST:1", "Radio"]]),
        ):
            result = call("login", "test@example.org", "test-password")
            self.assertTrue(result["saved"])
            self.assertNotIn("test-password", self.v.value)
            self.assertNotIn("mock-session", str(result))
            self.assertEqual(result["rows"][0][1], "Radio")
        with patch.object(engine.client, "_post", return_value={}):
            call("logout")
        self.assertFalse(self.v.value)

    def test_remembered_login_survives_relaunch_expiry_and_sign_out(self):
        library = dict(stations=[dict(stationId="1", name="Fixture radio")])
        with patch.object(engine.client, "_post", side_effect=[
            {"authToken": "initial-token"}, library,
        ]):
            signed = call("login", "fixture@example.invalid", "fixture-password", 1)
        self.assertTrue(signed["saved"])
        self.assertNotIn("fixture-password", repr(signed))
        self.assertNotIn("initial-token", repr(signed))
        self.assertEqual(engine.client.session_store.load().login.email, "fixture@example.invalid")

        engine.client = None  # Fresh runtime using the same encrypted-store double.
        with patch.object(engine.TVPandora, "_post", side_effect=[
            SessionExpired("expired"), {"authToken": "renewed-token"}, library,
        ]) as post:
            restored = call("boot", self.v)
        self.assertTrue(restored["signed"])
        self.assertEqual(restored["rows"], [["ST:1", "Fixture radio", ""]])
        self.assertEqual([rpc.args[0] for rpc in post.call_args_list], [STATIONS, LOGIN, STATIONS])
        self.assertEqual(post.call_args_list[1].args[1]["password"], "fixture-password")
        self.assertEqual(post.call_args_list[2].args[2], "renewed-token")
        self.assertEqual(engine.client.session_store.load().token, "renewed-token")
        for value in ("fixture-password", "initial-token", "renewed-token"):
            self.assertNotIn(value, repr(restored))
        with patch.object(engine.TVPandora, "_post", return_value=library) as post:
            engine.client = None
            self.assertTrue(call("boot", self.v)["signed"])
            post.assert_called_once_with(STATIONS, {"pageSize": 50, "startIndex": 0}, "renewed-token")
        with patch.object(engine.client, "_post", return_value={}) as post:
            self.assertFalse(call("logout")["signed"])
            post.assert_called_once_with(LOGOUT, {}, "renewed-token")
        self.assertFalse(self.v.value)
        engine.client = None
        self.assertFalse(call("boot", self.v)["signed"])

    def test_previous_tv_builds_token_is_kept_after_upgrade(self):
        self.v.value = json.dumps(["d57c4d27-9b18-46d2-aba8-9c363dde6599", "old-issue"])
        engine.client = None
        with patch.object(engine.TVPandora, "_post", return_value={"stations": []}):
            self.assertTrue(call("boot", self.v)["signed"])
        self.assertFalse(engine.client.keep_signed_in)
        self.assertEqual(engine.client.session, "old-issue")

    def test_unavailable_vault_does_not_destroy_saved_login(self):
        self.v.value = json.dumps(["d57c4d27-9b18-46d2-aba8-9c363dde6599", "old-issue"])
        with patch.object(self.v, "load", return_value=None), patch.object(self.v, "clear", wraps=self.v.clear) as clear, patch("native_pandora_rest_session.sleep"):
            self.assertTrue(call("restore")["retryRestore"])
            clear.assert_not_called()
        with patch.object(engine.TVPandora, "_post", return_value={"stations": []}):
            self.assertTrue(call("restore")["signed"])

    def test_login_and_feedback_use_the_same_session_and_current_song(self):
        song = dict(type="Track", index=9, trackToken="fixture-track", pandoraId="TR:1",
                    audioUrl="https://audio.pandora.com/test", interactions=["SKIP", "THUMB"])
        following = dict(song, index=10, trackToken="next-track", pandoraId="TR:2")
        with patch.object(engine.client, "_post", side_effect=[
            {"authToken": "fixture-session"}, {"stations": [{"stationId": "1", "name": "Radio"}]},
            {"item": song}, {},
            {}, {"item": dict(song, feedbackValue=1)},
            {"success": False},
            {}, {"item": dict(song, feedbackValue=-1)},
            {"item": following},
        ]) as post:
            self.assertTrue(call("login", " user@example.org ", "test password")["signed"])
            self.assertEqual(post.call_args_list[0].args[1]["username"], "user@example.org")
            index = str(call("play", "ST:1")["track"]["index"])
            call("started", index)
            self.assertEqual(call("rate", index, "UP", 3500)["rating"], "UP")
            self.assertEqual(str(engine.current.index), index)
            rejected = call("rate", index, "DOWN", 3500)
            self.assertIn("error", rejected)
            self.assertNotIn("rating", rejected)
            self.assertEqual(engine.current.rating, "UP")
            self.assertEqual(call("rate", index, "DOWN", 3500)["rating"], "DOWN")
            self.assertIn("track", call("snooze", index, "", 3500))
            self.assertEqual(call("rate", index, "DOWN"), {"signed": True})
            self.assertEqual([c.args[0] for c in post.call_args_list[4:]], [
                "/v1/action/thumbUp", "/v1/playback/current", "/v1/action/thumbDown",
                "/v1/action/thumbDown", "/v1/playback/current", "/v1/action/snooze",
            ])
            for request in post.call_args_list[4:]:
                endpoint, payload, token = request.args
                self.assertEqual(token, "fixture-session")
                self.assertEqual(payload["sourceId"], "ST:0:1")
                if endpoint == "/v1/playback/current":
                    self.assertTrue(payload["includeItem"])
                    self.assertNotIn("trackToken", payload)
                else:
                    self.assertEqual(payload["trackToken"], "fixture-track")
                    self.assertEqual(payload["index"], 9)
                    self.assertEqual(payload["elapsedTime"], 3)

    def test_saved_snooze_cannot_be_repeated_when_refresh_fails(self):
        engine.current = _track("ST:1", 7, dict(
            trackType="Track", trackToken="fixture", allowTiredOfTrack=True,
            audioURL="https://audio.pandora.com/audio"))
        engine.client.index = 7
        with patch.object(engine.client, "request", return_value={}) as post, patch.object(
            engine.client, "after_snooze", side_effect=engine.PandoraError("Unavailable")
        ):
            self.assertTrue(call("snooze", "7")["snoozed"])
            self.assertIn("error", call("snooze", "7"))
            post.assert_called_once_with("/v3/station/addTiredSong", {"trackToken": {"value": "fixture"}})

    def test_next_song_once(self):
        song = _track(
            "ST:1",
            7,
            dict(
                songTitle="First",
                trackType="Track",
                trackToken="fixture",
                audioURL="https://audio.pandora.com/audio",
                allowSkip=True,
            ),
        )
        engine.current = song
        following = replace(song, index=8, name="Second")
        with patch.object(engine.client, "event", return_value=following) as event:
            self.assertEqual(call("skip", "7", "", 3000)["track"]["name"], "Second")
            self.assertNotIn("track", call("skip", "7", "", 3000))
            event.assert_called_once_with("skip", song, 3000)

    def test_lost_end_response_reconciles_before_advancing_again(self):
        song = dict(type="Track", index=9, trackToken="fixture-track", pandoraId="TR:1",
                    audioUrl="https://audio.pandora.com/test", interactions=["SKIP", "THUMB"])
        following = dict(song, index=10, trackToken="next-track", pandoraId="TR:2")
        with patch.object(engine.client, "_post", side_effect=[
            {"authToken": "fixture-session"}, {"stations": [{"stationId": "1", "name": "Radio"}]},
        ]):
            self.assertTrue(call("login", "user@example.org", "test password")["signed"])
        for advanced in (True, False):
            with self.subTest(advanced=advanced):
                replies = [
                    {"item": song}, engine.PandoraError("Response lost"),
                    {"item": following if advanced else song},
                ]
                if not advanced:
                    replies.append({"item": following})
                with patch.object(engine.client, "_post", side_effect=replies) as post:
                    index = str(call("play", "ST:1")["track"]["index"])
                    self.assertIn("error", call("ended", index, "", 3500))
                    self.assertEqual(str(engine.current.index), index)
                    retry = call("recover-end", index, "", 3500)
                    self.assertNotEqual(str(retry["track"]["index"]), index)
                    self.assertEqual(engine.current.track_token, "next-track")
                    self.assertNotIn("track", call("recover-end", index, "", 3500))
                    expected = ["/v1/event/ended", "/v1/playback/current"]
                    if not advanced:
                        expected.append("/v1/event/ended")
                    self.assertEqual([c.args[0] for c in post.call_args_list[1:]], expected)

    def test_word_timing_for_android_text(self):
        engine.current = _track(
            "ST:1",
            7,
            dict(
                songTitle="Night",
                trackType="Track",
                trackToken="fixture",
                audioURL="https://audio.pandora.com/audio",
            ),
        )
        text = "[offset:100]\n[00:02.00]<00:02.00>Moon 🌙 <00:02.50>rises\n[00:05.00]Daylight"
        with patch("lyrics.lookup", return_value={"syncedLyrics": text}):
            self.assertEqual(
                json.loads(engine.lines(7, 60)),
                [
                    [1900, "Moon 🌙 rises", [[1900, 0, 7], [2400, 8, 13]]],
                    [4900, "Daylight"],
                ],
            )
            self.assertEqual(json.loads(engine.lines(8, 60)), [])

    def test_lyric_repeats_and_stops(self):
        rows = engine.lyric_rows(
            "[00:02][00:12]<00:02>One <00:02.72>two<00:03.4>\n"
            "[00:12]\n[00:12]One two\n[00:04]\n[offset:100]"
        )
        self.assertEqual(rows, [
            [1900, "One two", [[1900, 0, 3], [2620, 4, 7]], 3300],
            [3900, ""],
            [11900, "One two", [[11900, 0, 3], [12620, 4, 7]], 13300],
        ])

    def test_track(self):
        item = _track(
            "ST:1",
            1,
            dict(
                songTitle="Tune",
                trackType="Track",
                trackToken="secret",
                audioURL="https://audio.pandora.com/audio",
                allowFeedback=True,
                allowSkip=False,
            ),
        )
        with patch.object(engine.client, "select", return_value=item):
            result = call("play", "ST:1")
            self.assertEqual(result["track"]["name"], "Tune")
            self.assertNotIn("secret", str(result))
            self.assertNotIn("https:", str(result))
        engine.client.index = 1
        self.assertIn("error", call("skip", "1"))
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(engine, "build_opener") as f,
        ):
            f.return_value.open.return_value = BytesIO(b"example")
            self.assertEqual(Path(engine.audio(1, folder)).read_bytes(), b"example")
        with patch(
            "lyrics.lookup",
            return_value={"syncedLyrics": "[00:12.90]First line"},
        ):
            self.assertEqual(json.loads(engine.lines(1, 24)), [[12900, "First line"]])


if __name__ == "__main__":
    unittest.main()
