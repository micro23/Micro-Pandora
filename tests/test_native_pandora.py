import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import native_pandora as native
from native_pandora_art import CoverRedirects, load_artwork
from native_pandora_bridge import PlaybackBridge, serve
from native_pandora_pulse import APPLICATION_NAME, pulse_volume, stream_monitor
STATION = "ST:0:123"
AUDIO = "https://audio.p-cdn.us/test.mp3?token=local-fixture"
COVER = "https://dyn-images.p-cdn.com/fixture.png?test-only=1"


def device_response():
    return {"verification_uri": "https://www.pandora.com/activate", "user_code": "TEST1234",
            "device_code": "device-fixture", "expires_in": 60, "interval": 2}


def token_response(token="demo.token", refresh="demo.refresh"):
    return {"token_type": "Bearer", "access_token": token, "refresh_token": refresh, "expires_in": 60}


def playback_item(kind="TrackItem", index=1, url=AUDIO):
    return {"id": STATION, "current": {"__typename": kind, "index": index, "audioUrl": url,
                                       "track": {"id": f"TR:{index}", "name": "Fixture track", "artist": {"name": "Fixture artist"},
                                                 "duration": 2}, "progressFrequency": 1,
                                       "interactions": ["SKIP", "THUMB"],
                                       "trackToken": f"fixture-{index}"}}


def fixture_audio(duration):
    return subprocess.check_output([
        "ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", f"sine=f=440:d={duration}",
        "-c:a", "libmp3lame", "-f", "mp3", "pipe:1",
    ], timeout=5)


class NativeArtworkTests(unittest.TestCase):
    def test_cover_is_cached_as_a_local_raster_with_palette_and_backdrop(self):
        opener = Mock()
        opener.open.return_value = (ROOT / "helpers/micro-pandora.png").open("rb")
        with tempfile.TemporaryDirectory() as cache, patch.dict(os.environ, {"XDG_RUNTIME_DIR": cache}):
            artwork = load_artwork(COVER, opener=opener)
            self.assertEqual(load_artwork(COVER, opener=opener), artwork)
            self.assertTrue(artwork["artPalette"]["foreground"].startswith("#"))
            for key in ("artUrl", "backdropUrl"):
                location = urlsplit(artwork[key])
                file = Path(unquote(location.path))
                self.assertEqual(location.scheme, "file")
                self.assertTrue(file.is_relative_to(cache) and file.is_file())
                self.assertEqual(file.stat().st_mode & 0o777, 0o600)
                self.assertNotIn("test-only", str(file))
        opener.open.assert_called_once_with(COVER, timeout=5)

    def test_invalid_oversized_and_foreign_covers_are_discarded(self):
        opener = Mock()
        opener.open.side_effect = [io.BytesIO(b"<svg/>"), io.BytesIO(b"x" * 33)]
        with tempfile.TemporaryDirectory() as cache, patch.dict(os.environ, {"XDG_RUNTIME_DIR": cache}):
            self.assertEqual(load_artwork("https://invalid.example/file.png", opener=opener), {})
            opener.open.assert_not_called()
            self.assertEqual(load_artwork(COVER, opener=opener), {})
            with patch("native_pandora_art.MAX_COVER_BYTES", 32):
                self.assertEqual(load_artwork(COVER, opener=opener), {})
            self.assertEqual(list(Path(cache).rglob("*.png")), [])
        with self.assertRaises(ValueError):
            CoverRedirects().redirect_request(None, None, 302, "", {}, "https://invalid.example/cover.png")

    def test_cover_result_from_a_previous_track_is_ignored(self):
        emit = Mock()
        bridge = PlaybackBridge(Mock(), emit)
        bridge.item = native.read_item(playback_item())
        bridge.generation = 2
        cover = {"artUrl": "file:///fixture.png", "artPalette": {"foreground": "#ffffff"}}
        bridge.audio_event("cover", 1, cover)
        emit.assert_not_called()
        bridge.audio_event("cover", 2, cover)
        self.assertEqual(emit.call_args.args[1]["artwork"], cover)
        bridge.snapshot()
        self.assertNotIn("artwork", emit.call_args.args[1])


class NativeVolumeTests(unittest.TestCase):
    def test_ffmpeg_labels_its_pulse_stream_with_the_playback_instance(self):
        control = native.AudioControl()
        opener = Mock()
        opener.open.return_value = io.BytesIO()
        with patch.object(native.subprocess, "Popen", side_effect=OSError("fixture output stopped")) as spawn:
            with self.assertRaisesRegex(OSError, "fixture output stopped"):
                native.render_audio(AUDIO, Mock(), opener=opener, control=control)
        self.assertEqual(spawn.call_args.args[0][-9:],
                         ["-f", "pulse", "-name", APPLICATION_NAME, "-stream_name", control.stream_name,
                          "-buffer_duration", "80", "default"])

    def test_only_the_matching_player_stream_receives_volume_and_unmute(self):
        own = {"index": 41, "properties": {"media.name": "fixture-stream", "application.name": APPLICATION_NAME},
               "volume": {"left": {"value": 32768}, "right": {"value": 32768}}, "mute": True}
        other = {**own, "index": 35, "properties": {"media.name": "fixture-stream", "application.name": "Other app"}}
        before = {**own, "index": 37, "properties": {**own["properties"], "media.name": "previous-stream"}}
        run = Mock(return_value=Mock(stdout=json.dumps([other, before, own]).encode()))
        self.assertEqual(pulse_volume("fixture-stream", None, run=run), 0)
        run.assert_called_once()
        run.reset_mock()
        self.assertEqual(pulse_volume("fixture-stream", 0.55, run=run), 0.55)
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ["pactl", "--format=json", "list", "sink-inputs"],
            ["pactl", "set-sink-input-volume", "41", "55%"],
            ["pactl", "set-sink-input-mute", "41", "0"],
        ])

    def test_native_monitor_uses_the_named_stream_on_its_actual_output(self):
        name = native.AudioControl().stream_name
        exact = {"index": 77, "sink": 20, "properties": {"media.name": name, "application.name": APPLICATION_NAME}}
        other = {"index": 11, "sink": 13, "properties": {"media.name": name, "application.name": "Other app"}}
        outputs = [{"index": 13, "monitor_source": "speakers.monitor"},
                   {"index": 20, "monitor_source": "headphones.monitor"}]
        run = Mock(side_effect=[Mock(stdout=json.dumps([other, exact])), Mock(stdout=json.dumps(outputs))])
        self.assertEqual(stream_monitor(name, run=run), ("headphones.monitor", 77))
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ["pactl", "--format=json", "list", "sink-inputs"], ["pactl", "--format=json", "list", "sinks"],
        ])
        run = Mock(return_value=Mock(stdout=json.dumps([other, exact, {**exact, "index": 78}])))
        self.assertIsNone(stream_monitor(name, run=run))
        run.assert_called_once()

    def test_ambiguous_or_missing_streams_are_never_adjusted(self):
        own = {"index": 41, "properties": {"media.name": "fixture-stream", "application.name": APPLICATION_NAME},
               "volume": {"mono": {"value": 32768}}}
        run = Mock(return_value=Mock(stdout=json.dumps([own, {**own, "index": 42}]).encode()))
        self.assertIsNone(pulse_volume("fixture-stream", 0.8, run=run))
        run.assert_called_once()
        run.reset_mock()
        self.assertIsNone(pulse_volume("unknown-stream", 0.8, run=run))
        run.assert_called_once()
        run.reset_mock()
        run.return_value.stdout = json.dumps([own]).encode()
        self.assertEqual(pulse_volume("fixture-stream", None, run=run), 0.5)
        run.assert_called_once()


class DevicePairingTests(unittest.TestCase):
    def test_pairing_respects_pending_and_server_poll_slowdown(self):
        request = Mock(side_effect=[
            (200, device_response()), (400, {"error": "authorization_pending"}),
            (429, {"error": "slow_down"}), (200, token_response()),
        ])
        client = native.Pandora("app-fixture", request=request, clock=lambda: 0)
        show = Mock()
        client.pair("demo.secret", show, sleep=(waits := Mock()))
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
                client = native.Pandora("app-fixture", request=request, clock=lambda: 0)
                with self.assertRaises(native.PandoraError):
                    client.pair("demo.secret", Mock(), sleep=Mock())
                request.assert_called_once()
                self.assertIsNone(client.session)

    def test_credential_requests_refuse_redirects(self):
        redirect = native.NoRedirects()
        self.assertIsNone(redirect.redirect_request(None, None, 307, "", {}, "https://example.invalid/"))
        with self.assertRaises(native.PandoraError):
            native.MediaRedirects().redirect_request(None, None, 302, "", {}, "https://example.invalid/")

    def test_access_token_renews_before_expiry_and_rotates_refresh_token(self):
        refreshed = token_response("replaced.token", "rotated.refresh")
        refreshed["authToken"] = refreshed.pop("access_token")
        request = Mock(side_effect=[
            (200, device_response()), (200, token_response()),
            (200, refreshed), (200, {"data": {"collection": {"items": []}}}),
        ])
        clock = Mock(return_value=0)
        client = native.Pandora("app-fixture", request=request, clock=clock)
        client.pair("demo.secret", Mock(), sleep=Mock())
        clock.return_value = 51
        self.assertEqual(client.stations(), [])
        self.assertEqual(client.refresh_token, "rotated.refresh")
        url, payload, fields = request.call_args_list[2].args
        self.assertEqual(url, native.TOKEN_URL)
        self.assertEqual(parse_qs(payload.decode()), {
            "grant_type": ["refresh_token"], "refresh_token": ["demo.refresh"],
        })
        self.assertTrue(fields["Authorization"].startswith("Basic "))
        self.assertEqual(request.call_args_list[3].args[2]["Authorization"], "Bearer replaced.token")

    def test_one_retry_after_unauthorized_and_no_replay_after_a_second_failure(self):
        request = Mock(side_effect=[
            (200, device_response()), (200, token_response()), (401, {}),
            (200, token_response("renewed.token", "renewed.refresh")), (401, {}),
        ])
        client = native.Pandora("app-fixture", request=request, clock=lambda: 0)
        client.pair("demo.secret", Mock(), sleep=Mock())
        with self.assertRaises(native.PandoraError):
            client.stations()
        self.assertEqual([call.args[0] for call in request.call_args_list],
                         [native.DEVICE_URL, native.TOKEN_URL, native.GRAPHQL_URL,
                          native.TOKEN_URL, native.GRAPHQL_URL])
        first, retry = request.call_args_list[2].args, request.call_args_list[4].args
        self.assertEqual(first[1], retry[1])
        self.assertEqual(first[2]["Authorization"], "Bearer demo.token")
        self.assertEqual(retry[2]["Authorization"], "Bearer renewed.token")


class NativePlaybackTests(unittest.TestCase):
    def test_selecting_the_paused_station_resumes_without_restarting_the_track(self):
        client, emit = Mock(), Mock()
        item = native.read_item(playback_item())
        client.select.return_value = item
        bridge = PlaybackBridge(client, emit)
        bridge.stations = {STATION: "Fixture radio"}
        with patch("native_pandora_bridge.Thread"):
            bridge.command("play", STATION)
            bridge.audio_event("progress", bridge.generation, 400)
            bridge.command("pause", None)
            bridge.command("play", STATION)
            bridge.command("play", STATION)
        client.select.assert_called_once_with(STATION)
        self.assertEqual([call.args for call in client.event.call_args_list], [
            ("started", item, 400), ("paused", item, 400), ("started", item, 400)])
        self.assertEqual(emit.call_args.args[1]["status"], "Playing")
        self.assertFalse(bridge.audio.paused)

    def test_stream_failure_keeps_the_station_for_manual_retry(self):
        client = Mock(session="demo.token", session_notice="", saved_session=False)
        client.stations.return_value = [(STATION, "Fixture radio")]
        client.select.side_effect = [native.read_item(playback_item()), native.read_item(playback_item(index=2))]
        output = io.StringIO()
        # Drive the real command loop in a fixed order without starting audio or network workers.
        with (patch("native_pandora_bridge.signal.signal"), patch("native_pandora_bridge.Thread"),
              patch("native_pandora_bridge.Queue") as queue):
            queue.return_value.get.side_effect = [
                ("input", 0, json.dumps({"action": "restore"})),
                ("input", 0, json.dumps({"action": "play", "value": STATION})),
                ("progress", 1, 400), ("failed", 1, 0),
                ("input", 0, json.dumps({"action": "resume"})),
                ("progress", 1, 900), ("exit", 0, None),
            ]
            serve(client, io.StringIO(), output)
        messages = [json.loads(line) for line in output.getvalue().splitlines()]
        stopped, error, retried = messages[-3:]
        self.assertEqual(error["type"], "error")
        self.assertEqual((stopped["status"], stopped["stationPath"], stopped["trackId"], stopped["artwork"]),
                         ("Stopped", STATION, "", {}))
        self.assertEqual([call.args for call in client.select.call_args_list], [(STATION,), (STATION,)])
        self.assertEqual(retried["stationPath"], STATION)
        self.assertTrue(retried["trackId"])
        self.assertEqual(retried["positionMs"], 0)

    def test_stopped_station_resumes_with_fresh_audio_and_idempotent_transport(self):
        first = native.read_item(playback_item())
        second = native.read_item(playback_item(index=2, url="https://audio.p-cdn.us/next.mp3"))
        client, emit = Mock(), Mock()
        client.select.side_effect = [first, second]
        bridge = PlaybackBridge(client, emit)
        bridge.stations = {STATION: "Fixture radio"}
        with patch("native_pandora_bridge.Thread"):
            bridge.command("play", STATION)
            generation = bridge.generation
            bridge.audio_event("progress", generation, 400)
            bridge.command("pause", None)
            bridge.command("pause", None)
            bridge.command("resume", None)
            bridge.command("resume", None)
            bridge.command("stop", None)
            bridge.command("stop", None)
            bridge.command("pause", None)
            self.assertEqual([call.args for call in client.event.call_args_list], [
                ("started", first, 400), ("paused", first, 400),
                ("started", first, 400), ("paused", first, 400)])
            snapshot = emit.call_args.args[1]
            self.assertTrue(snapshot["connected"])
            self.assertEqual((snapshot["status"], snapshot["stationPath"], snapshot["stationName"]),
                             ("Stopped", STATION, "Fixture radio"))
            self.assertEqual((snapshot["trackId"], snapshot["title"], snapshot["artwork"], snapshot["positionMs"]),
                             ("", "", {}, 0))
            bridge.command("toggle", None)
            bridge.command("resume", None)
            self.assertEqual(bridge.item, second)
            self.assertGreater(bridge.generation, generation)
            self.assertEqual([call.args for call in client.select.call_args_list], [(STATION,), (STATION,)])

    def test_stopped_station_is_forgotten_on_sign_out(self):
        client, emit = Mock(), Mock()
        bridge = PlaybackBridge(client, emit)
        client.select.return_value = native.read_item(playback_item())
        bridge.stations = {STATION: "Fixture radio"}
        with patch("native_pandora_bridge.Thread"):
            bridge.command("play", STATION)
            bridge.command("stop", None)
            bridge.command("resume", None)
            bridge.command("resume", None)
            self.assertEqual(client.select.call_count, 2)
            bridge.command("stop", None)
            bridge.command("sign-out", None)
            bridge.snapshot()
            self.assertEqual(emit.call_args.args[1]["stationPath"], "")
            client.stations.return_value = [(STATION, "Fixture radio")]
            bridge.command("restore", None)
            bridge.command("resume", None)
        self.assertEqual(client.select.call_count, 2)

    def test_inactive_stream_stops_playback_and_reports_the_service_message(self):
        for kind, description, expected in (
            ("IdleTimeoutItem", "  Are you still listening?\nChoose a station to continue.  ",
             "Are you still listening? Choose a station to continue."),
            ("SimStreamViolationItem", "", "Pandora is already playing on another device."),
        ):
            with self.subTest(kind=kind):
                current = {"__typename": kind, "errorDescription": description, "audioUrl": AUDIO}
                request = Mock(side_effect=[
                    (200, {"data": {"collection": {"items": [{"id": STATION, "name": "Fixture"}]}}}),
                    (200, {"data": {"playback": {"setSource": playback_item()}}}),
                    (200, {"data": {"playback": {"skip": {"status": "OK", "current": current}}}}),
                ])
                client = native.Pandora("app-fixture", request=request)
                client.session = "demo.token"
                commands = ({"action": "restore"}, {"action": "play", "value": STATION}, {"action": "next"})
                source = io.StringIO("".join(json.dumps(command) + "\n" for command in commands))
                output = io.StringIO()
                with (patch.object(client, "restore", return_value=True),
                      patch("native_pandora_bridge.signal.signal"),
                      patch("native_pandora_bridge.AudioControl") as control,
                      patch.object(PlaybackBridge, "_render")):
                    control.return_value.stream_name = "fixture-stream"
                    serve(client, source, output)
                control.return_value.stop.assert_called_once()
                messages = [json.loads(line) for line in output.getvalue().splitlines()]
                self.assertEqual(messages[-1], {"type": "error", "message": expected})
                self.assertEqual(messages[-2]["status"], "Stopped")
                self.assertEqual(messages[-2]["trackId"], "")
                self.assertEqual(messages[-2]["stationPath"], "")
                self.assertTrue(messages[-2]["connected"])
                queries = [json.loads(call.args[1])["query"] for call in request.call_args_list]
                self.assertEqual(len(queries), 3)
                self.assertIn(f"... on {kind} {{ errorDescription }}", queries[-1])
                self.assertNotIn(AUDIO, output.getvalue())

    def test_station_collection_uses_two_supported_pages_without_reordering(self):
        first = [{"id": f"ST:0:{i}", "name": f"Station {i}"} for i in range(50)]
        second = [{"id": "ST:0:50", "name": "Next page"}, {"id": "ST:0:0", "name": "Repeated"}]
        request = Mock(side_effect=[(200, {"data": {"collection": {"items": page}}})
                                    for page in (first, second)])
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        results = client.stations()
        self.assertEqual(len(results), 51)
        self.assertEqual(results[0], ("ST:0:0", "Station 0"))
        self.assertEqual(results[-1], ("ST:0:50", "Next page"))
        queries = [json.loads(call.args[1])["query"] for call in request.call_args_list]
        self.assertIn("limit:50,offset:0", queries[0])
        self.assertIn("limit:50,offset:50", queries[1])

    def test_search_factory_is_read_only_until_explicit_station_creation(self):
        factory = "SF:17:125"
        request = Mock(side_effect=[
            (200, {"data": {"search": {"items": [{"id": factory, "name": "Catalog fixture"}]}}}),
            (200, {"data": {"playback": {"setSource": playback_item()}}}),
        ])
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        self.assertEqual(client.search_factories("   "), [])
        request.assert_not_called()
        self.assertEqual(client.search_factories('My "radio"'), [(factory, "Catalog fixture")])
        with self.assertRaises(native.PandoraError):
            client.select(factory)
        self.assertEqual(request.call_count, 1)
        item = client.select(factory, create=True)
        self.assertEqual(item.source, STATION)
        search, create = [json.loads(call.args[1])["query"] for call in request.call_args_list]
        self.assertIn(json.dumps('My "radio"'), search)
        self.assertIn("query NativeSearch", search)
        self.assertIn(f'sourceId:"{factory}"', create)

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
        audio = fixture_audio(1.8)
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

    def test_track_feedback_preserves_playback_or_uses_pandoras_next_item(self):
        first = playback_item()
        first["current"]["feedbackValue"] = "DOWN"
        item = native.read_item(first)
        self.assertEqual(item.rating, "DOWN")
        refreshed_current = playback_item(url="https://audio.p-cdn.us/renewed.mp3")["current"]
        refreshed_current["trackToken"] = "updated-track-token"
        next_item = playback_item("AudioAdItem", index=2)["current"]
        responses = [
            (200, {"data": {"feedback": {"setFeedback": {"status": "OK", "current": refreshed_current}}}}),
            (200, {"data": {"feedback": {"removeFeedback": {"status": "OK"}}}}),
            (200, {"data": {"feedback": {"setFeedback": {"status": "OK", "current": next_item}}}}),
        ]
        request = Mock(side_effect=responses)
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        up = client.rate(item, "UP", 1899)
        self.assertEqual((up.rating, up.url, up.index), ("UP", AUDIO, item.index))
        cleared = client.rate(up, "", 1999)
        self.assertEqual(cleared.rating, "")
        following = client.rate(cleared, "DOWN", 2000)
        self.assertEqual((following.kind, following.index, following.can_rate), ("AudioAdItem", 2, False))
        up_query, clear_query, down_query = [json.loads(call.args[1])["query"] for call in request.call_args_list]
        self.assertIn('setFeedback(targetId:"TR:1",sourceContextId:"ST:0:123",trackToken:"fixture-1"', up_query)
        self.assertIn("elapsedTime:1,value:UP", up_query)
        self.assertIn('removeFeedback(targetId:"TR:1",sourceContextId:"ST:0:123",trackToken:"updated-track-token"', clear_query)
        self.assertIn("elapsedTime:2,value:DOWN", down_query)

    def test_feedback_and_skip_respect_provider_limits(self):
        request = Mock(side_effect=[
            (200, {"errors": [{"message": "Example private detail (SKIP_LIMIT_REACHED)"}]}),
            (200, {"data": {"playback": {"setProgress": {"status": "OK"}}}}),
        ])
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        with self.assertRaises(native.PandoraError):
            client.rate(native.read_item(playback_item("AudioAdItem")), "UP", 3500)
        request.assert_not_called()
        item = native.read_item(playback_item())
        with self.assertRaisesRegex(native.PandoraError, "skip limit has been reached"):
            client.rate(item, "DOWN", 3500)
        client.event("progress", item, 3500)
        self.assertIn("elapsedTime:3", json.loads(request.call_args.args[1])["query"])

    def test_interrupted_stream_reports_pause_only_after_playback_starts(self):
        client = Mock()
        item = native.read_item(playback_item())

        def interrupted(_url, progress):
            progress(120)
            raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt):
            native.play_one(client, item, render=interrupted)
        self.assertEqual([call.args[0] for call in client.event.call_args_list], ["started", "paused"])

    def test_station_uses_service_order_including_ads_and_refreshes_a_rejected_link(self):
        ad_url = "https://audio.p-cdn.us/fixture-ad.mp3"
        next_url = "https://audio.p-cdn.us/final.mp3"
        renewed_url = "https://audio.p-cdn.us/fixture-ad.mp3?token=refreshed"
        operations = []
        opened = []
        audio = fixture_audio(0.45)

        def api(_url, data, _headers):
            query = json.loads(data)["query"]
            if "NativeAudio" in query:
                operations.append("renew")
                current = playback_item("AudioAdItem", 2, renewed_url)["current"]
                self.assertRegex(query, r"current\(deviceUuid:[^)]+\)\s*\{\s*sourceId\b")
                current["sourceId"] = STATION
                return 200, {"data": {"playback": {"current": current}}}
            if "setSource" in query:
                operations.append("select")
                return 200, {"data": {"playback": {"setSource": playback_item()}}}
            for method in ("setStarted", "setProgress", "setEnded"):
                if f"{method}(" not in query:
                    continue
                operations.append(method)
                response = {"status": "OK"}
                if method == "setEnded":
                    if "index:1" in query:
                        response["current"] = playback_item("AudioAdItem", 2, ad_url)["current"]
                    elif "index:2" in query:
                        response["current"] = playback_item("TrackItem", 3, next_url)["current"]
                    else:
                        response["current"] = None
                return 200, {"data": {"playback": {method: response}}}
            self.fail("unexpected operation")

        def render(url, progress):
            opened.append(url)
            opener = Mock()
            if url == ad_url:
                opener.open.side_effect = HTTPError(url, 403, "fixture link expired", {}, io.BytesIO())
            else:
                opener.open.return_value = io.BytesIO(audio)
            native.render_audio(url, progress, opener=opener, output=("null", "-"))

        client = native.Pandora("app-fixture", request=api)
        client.session = "demo.token"
        native.play_station(client, STATION, render=render)
        self.assertEqual(opened, [AUDIO, ad_url, renewed_url, next_url])
        self.assertEqual(operations, [
            "select", "setStarted", "setEnded", "renew",
            "setStarted", "setEnded", "setStarted", "setEnded",
        ])

    def test_refreshed_url_must_match_same_track(self):
        different = playback_item("TrackItem", 2, "https://audio.p-cdn.us/other.mp3")
        different["current"]["sourceId"] = STATION
        request = Mock(return_value=(200, {"data": {"playback": {"current": different["current"]}}}))
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        item = native.read_item(playback_item())
        with self.assertRaises(native.PandoraError):
            client.renew_audio(item)

    def test_refreshed_ad_must_still_belong_to_the_selected_station(self):
        item = native.read_item(playback_item("AudioAdItem"))
        current = playback_item("AudioAdItem", item.index, "https://audio.p-cdn.us/refreshed.mp3")["current"]
        current["sourceId"] = "ST:0:different"
        request = Mock(return_value=(200, {"data": {"playback": {"current": current}}}))
        client = native.Pandora("app-fixture", request=request)
        client.session = "demo.token"
        with self.assertRaises(native.PandoraError):
            client.renew_audio(item)

    def test_expired_url_is_raised_without_starting_ffmpeg(self):
        opener = Mock()
        opener.open.side_effect = HTTPError(AUDIO, 403, "fixture", {}, io.BytesIO())
        with self.assertRaises(native.AudioUrlExpired):
            native.render_audio(AUDIO, Mock(), opener=opener)
