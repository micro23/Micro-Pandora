"""Exercise the native player from listener sign-in to decoded audio without a network."""

import io
import json
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
from native_pandora import PandoraError, render_audio
from native_pandora_bridge import PlaybackBridge, serve
from native_pandora_rest import DirectPandora
from test_native_pandora import fixture_audio
from test_rest_session import head, login, response, PASSWORD, EMAIL, TOKEN


STATION = {"stationId": "123", "pandoraId": "ST:123", "name": "Test radio"}
LIBRARY = {"stations": [STATION], "totalStations": 1}
TRACK = {"songTitle": "Example", "artistName": "The Fixtures", "albumTitle": "Test",
         "trackType": "Track", "trackToken": "track-secret", "trackLength": 12,
         "audioURL": "https://audio.pandora.com/access?token=secret",
         "audioReceiptURL": "https://audio.pandora.com/receipt?opaque",
         "audioSkipUrl": "https://audio.pandora.com/skip?opaque",
         "allowSkip": True, "allowFeedback": True, "rating": 0,
         "albumArt": [{"size": 90, "url": "small"}, {"size": 640, "url": "large"}]}
AD = {"trackType": "AudioAd", "allowSkip": True, "allowFeedback": True,
      "audioURL": "https://audio.pandora.com/ad", "trackLength": 10}


class DirectTests(unittest.TestCase):
    def setUp(self):
        self.connection = Mock()
        self.http = self.connection.return_value
        self.receipt = Mock()
        self.client = DirectPandora(session_store=None, connection=self.connection, receipt=self.receipt)
        self.events = []

    def emit(self, kind, payload):
        self.events.append((kind, payload))

    def player(self, *replies, **options):
        self.http.getresponse.side_effect = [head(), login(), response(LIBRARY), *map(response, replies)]
        bridge = PlaybackBridge(self.client, self.emit, artwork=lambda _: {}, volume=lambda *_: 0.5, **options)
        self.addCleanup(bridge.close)
        bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        return bridge

    def test_login_station_audio_and_logout_through_bridge(self):
        sample = fixture_audio(0.3)
        opener = Mock()
        opener.open.return_value = io.BytesIO(sample)

        def play(url, progress, *, control):
            render_audio(url, progress, control=control, opener=opener, output=("null", "-"))

        bridge = self.player({"tracks": [TRACK, AD]}, {}, {}, render=play)
        self.assertEqual(bridge.stations, {"ST:123": "Test radio"})
        bridge.command("play", "ST:123")
        while not bridge.started:
            bridge.audio_event(*bridge.inbox.get(timeout=8))
        opener.open.assert_called_once_with(TRACK["audioURL"], timeout=10)
        self.assertTrue(any(data.get("status") == "Playing" and data["positionMs"] > 0 for _, data in self.events))
        self.assertEqual(bridge.item.cover_url, "large")
        self.assertEqual(bridge.item.length_ms, 12000)
        self.assertEqual(bridge.item.album, "Test")
        self.assertTrue(bridge.item.can_rate)
        bridge.command("sign-out", None)
        self.assertIsNone(self.client.session)
        self.assertFalse(self.client.queue)
        self.assertFalse(self.client.station_ids)
        self.assertFalse(bridge.stations)
        self.assertFalse(bridge.item)
        for secret in (EMAIL, PASSWORD, TOKEN, "track-secret", "token=secret"):
            self.assertNotIn(secret, json.dumps(self.events))
        requests = self.http.request.call_args_list
        self.assertEqual([call.args[1] for call in requests], ["/", "/api/v1/auth/login",
                          "/api/v1/station/getStations", "/api/v1/playlist/getFragment",
                          "/api/v1/station/trackStarted", "/api/v1/auth/logout"])
        fragment = json.loads(requests[3].kwargs["body"])
        self.assertTrue(fragment["isStationStart"])
        self.assertEqual(fragment["stationId"], "123")

    def test_queue_keeps_ads_and_honors_track_permissions_and_receipts(self):
        self.player({"tracks": [TRACK, AD]}, {"tracks": [{**TRACK, "allowSkip": False}]})
        item = self.client.select("ST:123")
        ad = self.client.event("skip", item, 500)
        self.receipt.assert_called_once_with(TRACK["audioSkipUrl"])
        self.assertFalse(ad.can_skip or ad.can_rate)
        with self.assertRaises(PandoraError):
            self.client.event("skip", ad, 0)
        with self.assertRaises(PandoraError):
            self.client.rate(ad, "UP", 0)
        track = self.client.event("ended", ad, 10000)
        self.assertFalse(track.can_skip)
        self.assertFalse(json.loads(self.http.request.call_args.kwargs["body"])["isStationStart"])

    def test_pause_resume_and_feedback(self):
        self.player({"tracks": [TRACK, AD]}, {}, {}, {}, {"feedbackId": "456"}, {})
        track = self.client.select("ST:123")
        for event in ("started", "paused", "started"):
            self.client.event(event, track, 500)
        loved = self.client.rate(track, "UP", 500)
        self.assertEqual(loved.rating, "UP")
        self.assertEqual(self.client.rate(loved, "", 500).rating, "")
        self.assertEqual(json.loads(self.http.request.call_args.kwargs["body"]), {"feedbackId": "456"})
        self.client.event("ended", track, 1000)
        self.receipt.assert_called_once_with(TRACK["audioReceiptURL"])
        paths = [call.args[1].split("/")[-1] for call in self.http.request.call_args_list]
        self.assertEqual(paths[-5:], ["trackStarted", "playbackPaused", "playbackResumed", "addFeedback", "deleteFeedback"])

    def test_only_create_from_current_search(self):
        self.player({"artists": [{"musicId": "R1234", "name": "Example"}]},
                    {"name": "Example Radio", "stationId": "456"}, {"tracks": [TRACK]})
        client = self.client
        self.assertEqual(client.search_factories("Example"), [("SF:mcR1234", "Example")])
        with self.assertRaises(PandoraError):
            client.select("SF:other", create=True)
        self.assertEqual(client.select("SF:mcR1234", create=True).source, "ST:456")

    def test_invalid_audio_or_unsupported_items_never_advance_silently(self):
        for bad in (None, {"trackType": "Unknown"}, {**TRACK, "audioURL": "file:///tmp/track.mp3"},
                    {**TRACK, "audioURL": "https://pandora.com.example.invalid/"}):
            self.client.station_ids["ST:123"] = "123"
            with patch.object(self.client, "request", return_value={"tracks": [bad, TRACK]}):
                with self.assertRaises(PandoraError):
                    self.client.select("ST:123")
            self.assertFalse(self.client.current)
        self.receipt.assert_not_called()

    def test_reject_untrusted_receipt_and_unknown_station(self):
        self.player({"tracks": [{**TRACK, "audioReceiptURL": "https://example.invalid/"}]})
        with self.assertRaises(PandoraError):
            self.client.select("ST:100")
        item = self.client.select("ST:123")
        with self.assertRaises(PandoraError):
            self.client.event("ended", item, 1)
        self.receipt.assert_not_called()

    def test_invalid_login_over_pipe_and_mixed_modes_are_rejected(self):
        data = json.dumps({"action": "login", "value": {"email": None, "password": PASSWORD}})
        output = io.StringIO()
        with patch("native_pandora_bridge.signal.signal"):
            serve(self.client, io.StringIO(data + "\n"), output)
        self.assertNotIn(PASSWORD, output.getvalue())
        self.assertIn('"type": "error"', output.getvalue())
        self.connection.assert_not_called()
        result = subprocess.run([str(ROOT / "helpers/native-pandora"), "--direct", "--bridge", "--sign-in-url",
                                 "https://sign-in.example.invalid"], input=b"", capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 2)
