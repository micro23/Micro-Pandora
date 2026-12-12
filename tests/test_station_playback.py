"""Exercise the signed-in station API, including the transport HTTP request."""

import json
from unittest import TestCase
from unittest.mock import Mock, patch

from test_rest_session import EMAIL, PASSWORD, TOKEN, head, login, response
from native_pandora import PandoraError
from native_pandora_bridge import PlaybackBridge
from native_pandora_rest import DirectPandora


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
        self.assertFalse(self.bridge.item.can_skip or self.bridge.item.can_rate)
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
