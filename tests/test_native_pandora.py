import importlib.machinery
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import Mock
from urllib.parse import parse_qs


ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("native_pandora", str(ROOT / "scripts/native-pandora"))
spec = importlib.util.spec_from_loader(loader.name, loader)
native = importlib.util.module_from_spec(spec)
loader.exec_module(native)
STATION = "ST:0:123"
AUDIO = "https://audio.p-cdn.us/test.mp3?token=local-fixture"


def device_response():
    return {"verification_uri": "https://www.pandora.com/activate", "user_code": "TEST1234",
            "device_code": "device-fixture", "expires_in": 60, "interval": 2}


def playback_item(kind="TrackItem"):
    return {"id": STATION, "current": {"__typename": kind, "index": 1, "audioUrl": AUDIO,
                                       "track": {"name": "Fixture track"}, "progressFrequency": 1}}


class DevicePairingTests(unittest.TestCase):
    def test_pairing_respects_pending_and_server_poll_slowdown(self):
        request = Mock(side_effect=[
            (200, device_response()), (400, {"error": "authorization_pending"}),
            (429, {"error": "slow_down"}), (200, {"token_type": "Bearer", "access_token": "demo.token"}),
        ])
        client = native.Pandora("app-fixture", request=request)
        show = Mock()
        client.pair("demo.secret", show, clock=lambda: 0, sleep=(waits := Mock()))
        show.assert_called_once_with("https://www.pandora.com/activate", "TEST1234")
        self.assertEqual([call.args[0] for call in waits.call_args_list], [2, 2, 7])
        self.assertEqual(client.session, "demo.token")
        connection, payload, headers = request.call_args_list[0].args
        self.assertEqual(connection, native.DEVICE_URL)
        self.assertEqual(payload, b"scope=webapi")
        self.assertTrue(headers["Authorization"].startswith("Basic "))
        for attempt in request.call_args_list[1:]:
            connection, payload, headers = attempt.args
            self.assertEqual(connection, native.TOKEN_URL)
            self.assertNotIn("Authorization", headers)
            self.assertEqual(parse_qs(payload.decode())["client_id"], ["app-fixture"])

    def test_untrusted_pairing_link_and_expiry_stop_before_token_request(self):
        for params in ({"verification_uri": "https://pandora.com.example.invalid/"},
                       {"expires_in": 2}):
            with self.subTest(params=params):
                request = Mock(return_value=(200, {**device_response(), **params}))
                client = native.Pandora("app-fixture", request=request)
                with self.assertRaises(native.PandoraError):
                    client.pair("demo.secret", Mock(), clock=lambda: 0, sleep=Mock())
                request.assert_called_once()
                self.assertIsNone(client.session)

    def test_credential_requests_refuse_redirects(self):
        redirect = native.NoRedirects()
        self.assertIsNone(redirect.redirect_request(None, None, 307, "", {}, "https://example.invalid/"))
        with self.assertRaises(native.PandoraError):
            native.MediaRedirects().redirect_request(None, None, 302, "", {}, "https://example.invalid/")


class NativePlaybackTests(unittest.TestCase):
    def test_documented_client_feeds_ffmpeg_and_reports_real_progress(self):
        requests = []

        def api(url, data, headers):
            self.assertEqual(url, native.GRAPHQL_URL)
            self.assertEqual(headers["Authorization"], "Bearer demo.token")
            query = json.loads(data)["query"]
            requests.append(query)
            if "NativeStations" in query:
                return 200, {"data": {"collection": {"items": [{"id": STATION, "name": "Fixture"}]}}}
            if "setSource" in query:
                return 200, {"data": {"playback": {"setSource": playback_item()}}}
            for method in ("setStarted", "setProgress", "setEnded"):
                if f"{method}(" in query:
                    return 200, {"data": {"playback": {method: {"status": "OK"}}}}
            self.fail("unexpected operation")

        client = native.Pandora("app-fixture", request=api)
        client.session = "demo.token"
        self.assertEqual(client.stations(), [(STATION, "Fixture")])
        item = client.select(STATION)
        audio = subprocess.check_output([
            "ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=f=440:d=1.5",
            "-c:a", "libmp3lame", "-f", "mp3", "pipe:1",
        ], timeout=5)
        opener = Mock()
        opener.open.return_value = io.BytesIO(audio)

        def play(url, progress):
            native.render_audio(url, progress, opener=opener, output=("null", "-"))

        native.play_one(client, item, render=play)
        opener.open.assert_called_once_with(AUDIO, timeout=10)
        self.assertIn("setStarted(", requests[2])
        self.assertTrue(any("setProgress(" in query for query in requests[3:-1]))
        self.assertIn("setEnded(", requests[-1])
        self.assertIn("reason:NORMAL", requests[-1])
        self.assertTrue(all(AUDIO not in query for query in requests))

    def test_media_allowlist_keeps_audio_ads_and_rejects_untrusted_urls(self):
        self.assertEqual(native.read_item(playback_item("AudioAdItem")).url, AUDIO)
        for url in ("http://audio.p-cdn.us/test.mp3", "https://p-cdn.us.example.invalid/audio",
                    "https://example.invalid@pandora.com/audio", "https://pandora.com:8443/audio",
                    "file:///tmp/other.mp3"):
            with self.subTest(url=url), self.assertRaises(native.PandoraError):
                native.media_url(url)

    def test_interrupted_stream_reports_pause_only_after_playback_starts(self):
        client = Mock()
        item = native.read_item(playback_item())

        def interrupted(_url, progress):
            progress(120)
            raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt):
            native.play_one(client, item, render=interrupted)
        self.assertEqual([call.args[0] for call in client.event.call_args_list], ["started", "paused"])
