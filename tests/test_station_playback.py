"""Exercise the signed-in station API, including the transport HTTP request."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import Mock, patch

from test_native_sign_in import FixtureKeyring
from test_rest_session import EMAIL, PASSWORD, TOKEN, head, login, response
from native_pandora import ConnectionUnavailable, PandoraError
from native_pandora_bridge import PlaybackBridge
from native_pandora_rest import DirectPandora
from native_pandora_rest_session import KEYRING_SCOPE
from native_pandora_session import KeyringSessionStore


STATION = "ST:0:123"
TRACK = {"type": "Track", "index": 17, "sourceId": STATION, "pandoraId": "TR:4",
         "interactions": ["SKIP", "THUMB"], "trackToken": "track-secret",
         "audioUrl": "https://audio.pandora.com/access?token=private",
         "audioSkipUrl": "https://audio.pandora.com/skip?token=unused",
         "duration": 208.5, "songName": "Going Home", "artistName": "Test Band",
         "albumName": "Test Album", "artUrl": "https://cont-1.p-cdn.com/image.png"}
NEXT = {**TRACK, "index": 18, "pandoraId": "TR:5", "songName": "Another Track",
        "trackToken": "next-secret", "interactions": []}
AD = {"type": "AudioAd", "index": 19, "audioUrl": "https://audio.pandora.com/ad",
      "interactions": ["SKIP", "THUMB"]}


class StationPlaybackTests(TestCase):
    def setUp(self):
        self.http = Mock()
        self.client = DirectPandora(connection=self.http, session_store=None,
                                    receipt=Mock(side_effect=AssertionError("unexpected media receipt")))
        self.events = []
        self.enterContext(patch("native_pandora_bridge.Thread"))
        self.bridge = PlaybackBridge(self.client, lambda kind, data: self.events.append((kind, data)))
        self.addCleanup(self.bridge.close)

    def play(self, *replies, track=TRACK):
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": [{"stationId": "123", "name": "Example"}]}),
            response({"item": track, "source": {"pandoraId": STATION}}), response({}), *replies]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        self.bridge.command("play", "ST:123")
        self.bridge.audio_event("progress", self.bridge.generation, 12345)
        return self.bridge.track_key

    def requests(self):
        return self.http.return_value.request.call_args_list

    def paths(self):
        return [call.args[1] for call in self.requests()]

    def test_edit_checks_membership_protects_shuffle_and_verifies_result(self):
        shuffle = {"stationId": "7", "name": "QuickMix"}
        regular = {"stationId": "8", "name": "Example"}
        rows = {"stations": [regular, shuffle]}
        with patch.object(self.client, "request", return_value=rows) as request:
            self.client.stations()
            request.reset_mock()
            for key, action, name in [("ST:7", "remove", ""), ("ST:99", "remove", ""),
                                      ("ST:8", "rename", "  "), ("ST:8", "other", "")]:
                with self.assertRaises(PandoraError):
                    self.client.edit_station(key, action, name)
            request.assert_not_called()
            with self.assertRaisesRegex(PandoraError, "not confirmed"):
                self.client.edit_station("ST:8", "remove", "")
            self.assertIn("ST:8", self.client.station_ids)
            request.side_effect = [{}, {"stations": [dict(regular, name="New")]},
                                   {}, {"stations": []}]
            self.assertEqual(self.client.edit_station("ST:8", "rename", " New "), [("ST:8", "New")])
            request.assert_any_call("/v1/station/updateStation", {"stationId": "8", "name": "New"})
            self.assertEqual(self.client.edit_station("ST:8", "remove", ""), [])
            request.assert_any_call("/v1/station/removeStation", {"stationId": "8"})
            self.assertNotIn("ST:8", self.client.station_ids)

    def test_cannot_delete_playing_station_or_stale_selection(self):
        self.play()
        with patch.object(self.client, "edit_station") as edit:
            for original in ("Example", "Previous name"):
                self.bridge.command("edit-station", {"request": 1, "key": "ST:123",
                                    "action": "remove", "name": "", "original": original})
                self.assertIn("error", self.events[-1][1])
            edit.assert_not_called()

    def test_station_card_art_size(self):
        from native_pandora_rest import thumbnail
        sizes = [130, 500, 1000, 320]
        art = [{"size": size, "url": f"https://cont-1.p-cdn.com/{size}.jpg"} for size in sizes]
        self.assertEqual(thumbnail({"art": art}), art[1]["url"])
        self.assertEqual(thumbnail({"art": [art[0], art[-1]]}), art[-1]["url"])
        self.assertEqual(thumbnail({"art": art[0], "stationArt": art[1:]}), art[1]["url"])
        self.assertEqual(thumbnail({"art": art[2], "stationArt": art[1]}), art[1]["url"])
        self.assertEqual(thumbnail({"art": art[0], "albumArt": art[1]}), art[0]["url"])
        self.assertEqual(thumbnail({"albumArt": art[1]}), art[1]["url"])

    def test_station_images_in_library_and_search(self):
        url = "https://cont-1.p-cdn.com/station.jpg"
        art = [{"size": 130, "url": url}, {"size": 500, "url": "https://other.test/private"}]
        with patch.object(self.client, "request", side_effect=[
            {"stations": [{"name": "Radio", "stationId": "123", "art": art}]},
            {"artists": [{"name": "Artist", "musicId": "R1", "art": art}]},
        ]):
            key, name = self.client.stations()[0]
            self.assertEqual(self.bridge.station_row(key, name)["thumbnail"], url)
            self.assertEqual(self.bridge._search({"query": "Artist"})["results"][0]["thumbnail"], url)
            self.assertEqual(self.bridge.station_row(key, name)["thumbnail"], url)
            self.client._forget()
            self.assertNotIn("thumbnail", self.bridge.station_row(key, name))

    def test_service_loss_preserves_track_and_user_pause_wins(self):
        track = self.play(response({}))
        audio = self.bridge.audio
        for manual in (False, True):
            self.bridge.dispatch("network", 0, False)
            self.assertTrue(self.events[-1][1]["reconnecting"])
            self.assertTrue(audio.paused)
            self.bridge.command("next", track)
            self.bridge.audio_event("progress", self.bridge.generation, 14000)
            if manual:
                self.bridge.command("pause", None)
            self.bridge.dispatch("network", 0, True)
            self.assertEqual(audio.paused, manual)
            self.assertFalse(self.events[-1][1]["reconnecting"])
            self.assertEqual(self.bridge.position, 12345)
            self.assertEqual(self.bridge.track_key, track)
            self.assertIs(self.bridge.audio, audio)
        self.bridge.command("resume", None)
        self.assertFalse(audio.paused)
        self.assertEqual(self.paths().count("/api/v1/playback/source"), 1)
        self.assertNotIn("/api/v1/action/skip", self.paths())

    def test_audio_session_can_resume_only_its_own_interruption(self):
        self.play(response({}), response({}), response({}))
        control = self.bridge.audio
        self.bridge.dispatch("audio-session", control, "interrupted")
        self.assertTrue(control.paused)
        self.bridge.dispatch("audio-session", control, "resume-allowed")
        self.assertFalse(control.paused)
        self.bridge.dispatch("audio-session", control, "interrupted")
        self.bridge.command("pause", None)
        self.bridge.dispatch("audio-session", control, "resume-allowed")
        self.assertTrue(control.paused)
        self.assertEqual(self.paths().count("/api/v1/event/started"), 2)

    def test_disconnected_headphones_cancel_resume_and_stale_events(self):
        self.play(response({}))
        control = self.bridge.audio
        self.bridge.dispatch("audio-session", control, "interrupted")
        self.bridge.dispatch("audio-session", control, "disconnected")
        self.bridge.dispatch("audio-session", control, "resume-allowed")
        self.assertTrue(control.paused)
        self.bridge._start(self.bridge.item)
        self.bridge.dispatch("audio-session", control, "disconnected")
        self.bridge.dispatch("audio-session", control, "reset")
        self.assertIsNotNone(self.bridge.audio)
        self.assertFalse(self.bridge.audio.paused)
        self.bridge.dispatch("audio-session", self.bridge.audio, "reset")
        self.assertIsNone(self.bridge.item)

    def test_retry_download_backs_off_and_cannot_restart_after_stop(self):
        self.enterContext(patch("native_pandora_bridge.Timer", side_effect=lambda *args: Mock(args=args)))
        self.play()
        self.bridge._start(self.bridge.item)
        track = self.bridge.track_key
        for delay in (1, 2, 4, 8, 16, 30, 30):
            self.bridge.audio_event("download-interrupted", self.bridge.generation, 0)
            timer = self.bridge.retry_timer
            self.assertEqual(timer.args[0], delay)
            timer.args[1]()
            self.bridge.dispatch(*self.bridge.inbox.get_nowait())
            self.assertEqual(self.bridge.track_key, track)
            self.assertTrue(self.events[-1][1]["reconnecting"])
        self.bridge.audio_event("download-interrupted", self.bridge.generation, 0)
        self.bridge.retry_timer.args[1]()
        self.bridge.command("stop", None)
        self.bridge.dispatch(*self.bridge.inbox.get_nowait())
        self.assertIsNone(self.bridge.item)
        self.assertFalse(self.events[-1][1]["reconnecting"])

    def test_offline_selection_resumes_only_the_latest_station(self):
        self.play()
        with patch.object(self.client, "select", return_value=None) as select:
            self.bridge.dispatch("network", 0, False)
            self.bridge.stations["ST:456"] = "Another"
            self.bridge.command("play", "ST:456")
            self.bridge.command("play", "ST:123")
            select.assert_not_called()
            self.bridge.dispatch("network", 0, True)
            select.assert_called_once_with("ST:123")

    def test_stale_retry_cannot_resume_an_old_station_after_switch_or_sign_out(self):
        self.enterContext(patch("native_pandora_bridge.Timer", side_effect=lambda *args: Mock(args=args)))
        self.play()
        self.bridge.stations["ST:456"] = "Another"
        with patch.object(self.client, "select", side_effect=ConnectionUnavailable) as select:
            self.bridge.command("play", "ST:456")
            old = self.bridge.retry_timer
            self.bridge.command("play", "ST:123")
            new = self.bridge.retry_timer
            old.args[1]()
            self.bridge.dispatch(*self.bridge.inbox.get_nowait())
            self.assertIs(self.bridge.retry_timer, new)
            self.assertEqual(self.bridge.stopped_station, "ST:123")
            with patch.object(self.client, "sign_out", return_value=False):
                self.bridge.command("sign-out", None)
            new.args[1]()
            self.bridge.dispatch(*self.bridge.inbox.get_nowait())
            self.assertEqual(select.call_count, 2)
            self.assertIsNone(self.bridge.item)
            self.assertIsNone(self.bridge.retry_timer)

    def test_permanent_error_ends_recovery_after_manual_resume(self):
        self.play()
        self.bridge.dispatch("network", 0, False)
        self.bridge.stations["ST:456"] = "Another"
        self.bridge.command("play", "ST:456")
        self.bridge.command("pause", None)
        self.bridge.dispatch("network", 0, True)
        with patch.object(self.client, "select", side_effect=PandoraError("Station unavailable")):
            self.bridge.dispatch("media", 0, ("resume", None))
        self.assertEqual(self.events[-1], ("error", {"message": "Station unavailable"}))
        self.assertFalse(self.events[-2][1]["reconnecting"])
        self.assertIsNone(self.bridge.retry_timer)

    def test_failed_start_acknowledgement_resumes_same_buffer(self):
        self.enterContext(patch("native_pandora_bridge.Timer"))
        track = self.play()
        self.bridge.started = False
        with patch.object(self.client, "event", side_effect=[ConnectionUnavailable(), None]) as event:
            self.bridge.audio_event("progress", self.bridge.generation, 13000)
            self.assertTrue(self.bridge.audio.paused)
            self.bridge.dispatch("network", 0, True)
            self.assertEqual(event.call_args_list[0], event.call_args_list[1])
        self.assertTrue(self.bridge.started)
        self.assertFalse(self.bridge.audio.paused)
        self.assertEqual(self.bridge.track_key, track)

    def test_end_response_lost_after_server_advanced(self):
        self.enterContext(patch("native_pandora_bridge.Timer"))
        self.play(TimeoutError(), response({"item": NEXT}))
        self.bridge.dispatch("finished", self.bridge.generation, 0)
        self.assertTrue(self.events[-1][1]["reconnecting"])
        self.bridge.dispatch("network", 0, True)
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertEqual(self.paths()[-2:], ["/api/v1/event/ended", "/api/v1/playback/current"])

    def test_outage_before_end_retries_only_if_server_is_on_same_track(self):
        self.play(response({"item": TRACK}), response({"item": NEXT}))
        self.bridge.dispatch("network", 0, False)
        self.bridge.dispatch("finished", self.bridge.generation, 0)
        self.bridge.dispatch("network", 0, True)
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertEqual(self.paths()[-2:], ["/api/v1/playback/current", "/api/v1/event/ended"])

    def test_expired_session_between_songs_renews_without_losing_playback(self):
        store = KeyringSessionStore(KEYRING_SCOPE, run=FixtureKeyring().run)
        store.path = Path(self.enterContext(TemporaryDirectory())) / "lock"
        self.client.session_store = store
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": [{"stationId": "123", "name": "Example"}]}),
            response({"item": TRACK}), response({}), response({"errorString": "AUTH_TOKEN_EXPIRED"}, 401),
            head(), response({"authToken": "replacement"}), response({"item": NEXT}), response({})]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD, "keepSignedIn": True})
        device = store.load().device
        self.bridge.command("play", "ST:123")
        self.bridge.audio_event("progress", self.bridge.generation, 12345)
        self.bridge.audio_event("finished", self.bridge.generation, 0)
        self.bridge.audio_event("progress", self.bridge.generation, 500)
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertTrue(self.bridge.started)
        self.assertEqual(store.load().token, "replacement")
        self.assertEqual(store.load().device, device)
        self.assertEqual(self.paths()[-5:], ["/api/v1/event/ended", "/", "/api/v1/auth/login",
                                             "/api/v1/event/ended", "/api/v1/event/started"])
        rejected, _, _, resumed, started = self.requests()[-5:]
        self.assertEqual(rejected.kwargs["body"], resumed.kwargs["body"])
        self.assertEqual(json.loads(resumed.kwargs["body"])["deviceUuid"], device)
        self.assertEqual(started.kwargs["headers"]["X-AuthToken"], "replacement")
        self.assertTrue(all(state["connected"] for kind, state in self.events if kind == "state"))
        for secret in (EMAIL, PASSWORD, TOKEN, "replacement"):
            self.assertNotIn(secret, json.dumps(self.events))

    def test_prefer_high_quality_without_rewriting_or_exposing_signed_urls(self):
        high = {"audioUrl": "https://audio.pandora.com/hifi?token=secret", "bitrate": "192"}
        row = {**TRACK, "bitrate": 64, "audioUrlMap": {"highQuality": high}}
        self.play(response({"item": {**NEXT, "audioUrlMap": {"highQuality": high}}}), track=row)
        self.assertEqual(json.loads(self.requests()[3].kwargs["body"])["audioFormat"], "mp3-hifi")
        self.assertEqual(self.bridge.item.url, high["audioUrl"])
        self.assertEqual(self.events[-1][1]["sourceKbps"], 192)
        self.assertFalse(self.events[-1][1]["sourceKbpsEstimated"])
        self.bridge.audio_event("finished", self.bridge.generation, 0)
        self.assertEqual(self.bridge.item.url, high["audioUrl"])
        self.assertNotIn("token=secret", json.dumps(self.events))

    def test_untrusted_high_quality_url_falls_back_to_the_same_song(self):
        self.play(track={**TRACK, "audioUrlMap": {"highQuality": {"audioUrl": "https://other.test/song"}}})
        self.assertEqual(self.bridge.item.url, TRACK["audioUrl"])
        self.assertEqual(self.bridge.item.bitrate_kbps, 0)

    def test_high_quality_map_without_explicit_bitrate_still_preferred_over_standard(self):
        high = {"audioUrl": "https://audio.pandora.com/hifi?token=secret"}
        row = {**TRACK, "bitrate": 64, "audioUrlMap": {"highQuality": high}}
        self.play(track=row)
        self.assertEqual(self.bridge.item.url, high["audioUrl"])
        self.assertEqual(self.bridge.item.bitrate_kbps, 0)

    def test_high_quality_enabled_without_flags_marks_available(self):
        self.http.return_value.getresponse.side_effect = [
            head(), response({"authToken": TOKEN, "highQualityStreamingEnabled": True})]
        self.client.login(EMAIL, PASSWORD)
        self.assertTrue(self.client.high_quality_available)
        self.assertTrue(self.client.high_quality_enabled)

    def test_unsupported_station_format_retries_only_the_initial_selection(self):
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": [{"stationId": "123", "name": "Example"}]}),
            response({"errorString": "INVALID_AUDIO_FORMAT"}, 400), response({"item": TRACK})]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        self.bridge.command("play", "ST:123")
        requests = [json.loads(call.kwargs["body"]) for call in self.requests()[3:]]
        self.assertEqual(requests[0], {**requests[1], "audioFormat": "mp3-hifi"})
        self.assertNotIn("audioFormat", requests[1])
        # One refused request format does not change account availability.
        self.assertTrue(self.events[-1][1]["highQualityAvailable"])

    def test_high_quality_format_refusal_is_scoped_to_each_playback_route(self):
        high = {"audioUrl": "https://audio.pandora.com/hifi", "bitrate": "192"}
        self.http.return_value.getresponse.side_effect = [
            head(), response({"authToken": TOKEN, "highQualityStreamingEnabled": True}),
            response({"stations": [{"stationId": "123", "name": "Example"}]}),
            response({"errorString": "INVALID_AUDIO_FORMAT"}, 400),
            response({"item": TRACK}),
            response({"item": {**NEXT, "audioUrlMap": {"highQuality": high}}}),
            response({"item": TRACK}),
        ]
        self.client.login(EMAIL, PASSWORD)
        self.client.stations()
        first = self.client.select("ST:123")
        self.assertEqual(first.url, TRACK["audioUrl"])
        self.assertTrue(self.client.high_quality_available)

        # An acknowledgement-only update already uses this read; it should
        # still ask for High after the selection route refused that format.
        item = self.client._accept_playback(first.source, self.client.playback_source, {})
        self.assertEqual(item.url, high["audioUrl"])
        self.assertEqual(item.bitrate_kbps, 192)
        self.client.select("ST:123")
        self.assertEqual(self.paths()[3:], [
            "/api/v1/playback/source", "/api/v1/playback/source",
            "/api/v1/playback/current", "/api/v1/playback/source",
        ])
        requests = [json.loads(call.kwargs["body"]) for call in self.requests()[3:]]
        self.assertEqual([r.get("audioFormat") for r in requests], ["mp3-hifi", None, "mp3-hifi", None])

    def test_skip_uses_authenticated_action_and_preserves_song_on_403(self):
        key = self.play(response(b"forbidden private data", 403), response({"item": NEXT}))
        before = self.bridge.audio
        self.assertTrue(self.bridge.item.can_skip and self.bridge.item.can_rate)
        self.assertEqual(self.bridge.item.length_ms, 208500)
        self.assertEqual(self.bridge.item.cover_url, TRACK["artUrl"])
        self.assertEqual(self.bridge.item.album, TRACK["albumName"])
        with self.assertRaisesRegex(PandoraError, "declined this skip") as error:
            self.bridge.command("next", key)
        self.assertNotIn("private", str(error.exception))
        self.assertIs(self.bridge.audio, before)
        self.assertFalse(before.cancelled)
        self.assertEqual(self.bridge.position, 12345)
        self.assertEqual(self.bridge.track_key, key)
        self.assertEqual(self.paths()[-1], "/api/v1/action/skip")
        self.bridge.command("next", key)
        self.bridge.command("next", key)
        self.assertTrue(before.cancelled)
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertFalse(self.bridge.item.can_skip)
        self.assertEqual(self.paths()[3:], ["/api/v1/playback/source", "/api/v1/event/started",
                                            "/api/v1/action/skip", "/api/v1/action/skip"])
        request = self.requests()[-1]
        self.assertEqual(request.args[0], "POST")
        self.assertEqual(request.kwargs["headers"]["X-AuthToken"], TOKEN)
        self.assertEqual(request.kwargs["headers"]["X-CsrfToken"], "example.csrf")
        self.assertEqual(json.loads(request.kwargs["body"]), {
            "deviceUuid": self.client._device, "sourceId": STATION, "index": 17, "elapsedTime": 12,
            "checkOnly": False, "includeItem": True, "includeSource": True})
        self.assertEqual(json.loads(self.requests()[3].kwargs["body"])["sourceId"], STATION)
        for secret in (TOKEN, "track-secret", "next-secret", "private", "token=unused", self.client._device):
            self.assertNotIn(secret, json.dumps(self.events))

    def test_snooze_refreshes_once_without_rating_or_skipping_twice(self):
        key = self.play(response(b"", 204), response({"item": NEXT}))
        self.assertTrue(self.events[-1][1]["canSnooze"])
        self.bridge.command("snooze", key)
        self.bridge.command("snooze", key)
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertEqual(self.paths()[5:], ["/api/v1/action/snooze", "/api/v1/playback/current"])
        self.assertEqual(json.loads(self.requests()[5].kwargs["body"]), {
            "sourceId": STATION, "deviceUuid": self.client._device, "index": 17,
            "elapsedTime": 12, "trackToken": TRACK["trackToken"]})
        self.assertNotIn(TRACK["trackToken"], json.dumps(self.events))

    def test_snooze_rejection_and_failed_refresh_keep_audio(self):
        key = self.play(response({"allowed": False}), response({}), response({"item": TRACK}))
        original = self.bridge.audio
        with self.assertRaisesRegex(PandoraError, "declined"):
            self.bridge.command("snooze", key)
        self.assertTrue(self.bridge.item.can_snooze)
        with self.assertRaisesRegex(PandoraError, "same song"):
            self.bridge.command("snooze", key)
        self.bridge.command("snooze", key)
        self.assertIs(self.bridge.audio, original)
        self.assertFalse(self.bridge.item.can_snooze)
        self.assertEqual(self.paths().count("/api/v1/action/snooze"), 2)

    def test_snooze_restriction_overrides_feedback(self):
        key = self.play(track={**TRACK, "allowTiredOfTrack": False})
        self.bridge.command("snooze", key)
        self.assertNotIn("/api/v1/action/snooze", self.paths())

    def test_acknowledgement_fetches_current_once_without_a_second_skip(self):
        key = self.play(response(b"", 204), response({"item": NEXT}))
        self.bridge.command("next", key)
        self.assertEqual(self.paths()[-2:], ["/api/v1/action/skip", "/api/v1/playback/current"])
        self.assertEqual(self.bridge.item.name, NEXT["songName"])

    def test_cold_widget_station_pick_does_not_play_mismatched_provider_track(self):
        radio = [{"stationId": "123", "name": "Country Radio"},
                 {"stationId": "456", "name": "Eminem Radio"}]
        wrong = {**TRACK, "sourceId": "ST:0:456", "songName": "Different station",
                 "stationId": "123"}
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": radio}),
            response({"item": wrong, "source": {"pandoraId": "ST:0:456"}}),
        ]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        with patch.object(self.bridge, "_start_renderer") as render:
            self.bridge.dispatch("widget", 0, ("play", "ST:456"))
        self.assertEqual(json.loads(self.requests()[3].kwargs["body"])["sourceId"], "ST:0:456")
        render.assert_not_called()
        self.assertIsNone(self.bridge.item)
        self.assertIn("different station", self.events[-1][1]["message"])

    def test_explicit_phone_station_change_stops_previous_audio_even_on_failure(self):
        self.play()
        original = self.bridge.audio
        self.bridge.stations["ST:456"] = "Eminem Radio"

        def response_from_other_station(station):
            self.assertEqual(station, "ST:456")
            # This is checked while the selection request is still in flight.
            self.assertTrue(original.cancelled)
            self.assertTrue(self.events[-1][1]["switchingStation"])
            self.bridge.snapshot()
            self.assertEqual(self.events[-1][1]["trackId"], "")
            raise PandoraError("Pandora returned an item from a different station.")

        with patch.object(self.client, "select", side_effect=response_from_other_station):
            self.bridge.dispatch("input", 0, '{"action":"play","value":"ST:456"}')
        self.assertIsNone(self.bridge.item)
        self.assertEqual(self.bridge.stopped_station, "ST:456")
        self.assertEqual(self.events[-2][0], "state")
        self.assertFalse(self.events[-2][1]["switchingStation"])
        self.assertIn("different station", self.events[-1][1]["message"])

    def test_rapid_phone_and_carplay_picks_keep_latest_exact_path_after_rejection(self):
        self.play()
        old_art = {"artUrl": "file:///country.png"}
        old_generation = self.bridge.generation
        self.bridge.audio_event("cover", old_generation, old_art)
        self.bridge.stations.update({"ST:456": "Eminem Radio", "ST:789": "Another Radio"})
        self.client.station_ids.update({"ST:456": "456", "ST:789": "789"})
        bad = {"item": {**NEXT, "sourceId": "ST:123"}}
        match = {"source": {"pandoraId": "ST:789", "stationId": "789"},
                 "item": {**NEXT, "sourceId": "ST:0:789", "songName": "Actual third station"}}
        initial_events = len(self.events)
        with patch.object(self.client, "request", side_effect=[bad, match]) as request:
            self.bridge.inbox.put(("input", 0, '{"action":"play","value":"ST:456"}'))
            self.bridge.inbox.put(("input", 0, '{"action":"play","value":"ST:789"}'))
            self.bridge.inbox.put(("cover", old_generation, old_art))
            while not self.bridge.inbox.empty():
                self.bridge.dispatch(*self.bridge.inbox.get_nowait())
        self.assertEqual([call.args[1]["sourceId"] for call in request.call_args_list], ["ST:0:456", "ST:0:789"])
        states = [data for kind, data in self.events[initial_events:] if kind == "state"]
        self.assertEqual([(state["stationPath"], state["title"]) for state in states],
                         [("ST:456", ""), ("ST:456", ""), ("ST:789", "Actual third station")])
        self.assertFalse(any(state.get("artwork") == old_art for state in states))

    def test_matching_station_does_not_filter_mix_or_compare_opaque_track_tokens(self):
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": [{"stationId": "456", "name": "Eminem Radio"}]}),
            response({"source": {"pandoraId": "ST:456", "stationId": "456"},
                      "item": {**TRACK, "stationId": "opaque-token", "sourceId": "ST:0:456",
                               "artistName": "Country Artist", "genre": "Country"}}),
        ]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        self.bridge.command("play", "ST:456")
        self.assertEqual(self.bridge.item.source, "ST:456")
        self.assertEqual(self.bridge.item.artist, "Country Artist")

    def test_recovery_does_not_send_ended_again_on_numeric_source_mismatch(self):
        self.play()
        result = {"item": {**TRACK, "stationId": "456"}}
        with patch.object(self.client, "request", return_value=result) as request:
            with self.assertRaisesRegex(PandoraError, "different station"):
                self.client.recover_end(self.bridge.item, self.bridge.position)
        request.assert_called_once()
        self.assertEqual(request.call_args.args[0], "/v1/playback/current")

    def test_denials_stale_ack_and_wrong_station_do_not_replace_audio(self):
        key = self.play(response({"errorString": "SKIP_LIMIT_REACHED"}, 403),
                        response({"success": False}), response({"errors": ["private"]}),
                        response({"item": TRACK}), response({"item": {**NEXT, "sourceId": "ST:0:456"}}),
                        response({"item": {**NEXT, "audioUrl": "https://example.org/invalid"}}))
        original = self.bridge.audio
        for expected in ("skip limit", "declined", "could not complete", "same song", "different station", "audio host"):
            with self.assertRaisesRegex(PandoraError, expected):
                self.bridge.command("next", key)
            self.assertIs(self.bridge.audio, original)
            self.assertEqual(self.client.current["index"], 17)
        self.assertEqual(self.paths().count("/api/v1/action/skip"), 6)
        self.assertNotIn("/api/v1/playlist/getFragment", self.paths())

    def test_pause_resume_and_natural_end_then_ad(self):
        self.play(response({}), response({}), response({"item": AD}))
        self.bridge.command("pause", None)
        self.bridge.command("resume", None)
        self.bridge.audio_event("finished", self.bridge.generation, 0)
        self.assertEqual(self.paths()[-3:], ["/api/v1/action/pause", "/api/v1/event/started", "/api/v1/event/ended"])
        payload = json.loads(self.requests()[-1].kwargs["body"])
        self.assertEqual(payload["reason"], "NORMAL")
        self.assertNotIn("checkOnly", payload)
        self.assertEqual(self.bridge.item.kind, "AudioAdItem")
        self.assertFalse(self.bridge.item.can_skip or self.bridge.item.can_rate or self.bridge.item.can_snooze)
        self.bridge.command("next", self.bridge.track_key)
        self.assertNotIn("/api/v1/action/skip", self.paths())

    def test_explicit_restriction_overrides_interactions(self):
        key = self.play(track={**TRACK, "allowSkip": False})
        self.bridge.command("next", key)
        self.assertFalse(self.bridge.item.can_skip)
        self.assertNotIn("/api/v1/action/skip", self.paths())

    def test_authenticated_feedback_targets_the_displayed_track(self):
        key = self.play(response({}), response({"item": {**TRACK, "feedbackValue": "UP"}}),
                        response({}), response(b"", 204), response({"item": NEXT}))
        for rating in ("UP", "", "DOWN"):
            self.bridge.command("rate", {"track": key, "rating": rating})
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbUp", "/api/v1/playback/current",
                                           "/api/v1/action/removeThumb", "/api/v1/action/thumbDown",
                                           "/api/v1/playback/current"])
        for call in [self.requests()[i] for i in (5, 7, 8)]:
            self.assertEqual(call.kwargs["headers"]["X-AuthToken"], TOKEN)
            self.assertEqual(json.loads(call.kwargs["body"]), {
                "sourceId": STATION, "deviceUuid": self.client._device, "index": 17,
                "elapsedTime": 12, "trackToken": TRACK["trackToken"], "pandoraId": TRACK["pandoraId"],
                "deviceProperties": {}})
        self.assertEqual(self.bridge.item.name, NEXT["songName"])
        self.assertNotIn(TRACK["trackToken"], json.dumps(self.events))

    def test_thumb_up_reads_server_rating_once_without_advancing(self):
        key = self.play(response({}), response({"item": {**TRACK, "feedbackValue": "", "rating": 1}}))
        original = self.bridge.audio
        self.bridge.command("rate", {"track": key, "rating": "UP"})
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbUp", "/api/v1/playback/current"])
        self.assertEqual(self.bridge.item.rating, "")
        self.assertFalse(self.events[-1][1]["loved"])
        self.assertIs(self.bridge.audio, original)

    def test_unavailable_thumb_up_readback_does_not_repeat_write(self):
        key = self.play(response({}), response({}, 503))
        for _ in range(2):
            self.bridge.command("rate", {"track": key, "rating": "UP"})
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbUp", "/api/v1/playback/current"])
        self.assertTrue(self.events[-1][1]["loved"])

    def test_wrong_song_or_station_cannot_supply_the_rating_readback(self):
        wrong_track = {"item": {**TRACK, "trackToken": "other", "feedbackValue": "DOWN"}}
        wrong_station = {"item": {**TRACK, "sourceId": "ST:0:456", "feedbackValue": "DOWN"}}
        key = self.play(response(wrong_track), response(wrong_station))
        self.bridge.command("rate", {"track": key, "rating": "UP"})
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbUp", "/api/v1/playback/current"])
        self.assertEqual(self.bridge.track_key, key)
        self.assertTrue(self.events[-1][1]["loved"])
        self.assertFalse(self.events[-1][1]["thumbedDown"])

    def test_declined_feedback_does_not_change_rating_or_skip(self):
        key = self.play(response({"success": False}), response({"allowed": False}))
        for rating in ("UP", "DOWN"):
            with self.assertRaisesRegex(PandoraError, "declined"):
                self.bridge.command("rate", {"track": key, "rating": rating})
            self.assertEqual(self.bridge.item.rating, "")
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbUp", "/api/v1/action/thumbDown"])

    def test_dislike_survives_unavailable_followup_without_resubmission(self):
        key = self.play(response({}), response({}, 503))
        for _ in range(2):
            self.bridge.command("rate", {"track": key, "rating": "DOWN"})
        self.assertTrue(self.events[-1][1]["thumbedDown"])
        self.assertEqual(self.paths()[5:], ["/api/v1/action/thumbDown", "/api/v1/playback/current"])

    def test_explicit_feedback_restriction_overrides_interactions(self):
        key = self.play(track={**TRACK, "allowFeedback": False})
        self.bridge.command("rate", {"track": key, "rating": "UP"})
        self.assertFalse(self.bridge.item.can_rate)
        self.assertEqual(self.paths()[5:], [])

    def test_thumb_down_can_advance_and_stale_next_is_ignored(self):
        key = self.play(response({"item": NEXT}))
        self.bridge.command("rate", {"track": key, "rating": "DOWN"})
        self.bridge.command("next", key)
        self.assertEqual(self.paths()[-1], "/api/v1/action/thumbDown")
        self.assertEqual(self.bridge.item.name, NEXT["songName"])

    def test_source_forbidden_does_not_try_legacy_player(self):
        self.http.return_value.getresponse.side_effect = [
            head(), login(), response({"stations": [{"stationId": "123", "name": "Example"}]}),
            response({}, 403)]
        self.bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        with self.assertRaises(PandoraError):
            self.bridge.command("play", "ST:123")
        self.assertEqual(self.paths()[-1], "/api/v1/playback/source")
