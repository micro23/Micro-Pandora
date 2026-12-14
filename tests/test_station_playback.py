"""Exercise the signed-in station API, including the transport HTTP request."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import Mock, patch

from test_native_sign_in import FixtureKeyring
from test_rest_session import EMAIL, PASSWORD, TOKEN, head, login, response
from native_pandora import PandoraError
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
        self.assertFalse(self.events[-1][1]["highQualityAvailable"])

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
