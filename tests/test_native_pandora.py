import io
import json
from http.client import HTTPException
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from threading import Event
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import native_pandora as native
from native_pandora_art import CoverRedirects, load_artwork
from native_pandora_bridge import PlaybackBridge, serve
from native_pandora_pulse import APPLICATION_NAME, output_quality, pulse_volume, stream_monitor
STATION = "ST:0:123"
AUDIO = "https://audio.p-cdn.us/test.mp3?token=local-fixture"
COVER = "https://dyn-images.p-cdn.com/fixture.png?test-only=1"


def playback_item(kind="TrackItem", index=1, url=AUDIO):
    return native.Item(source=STATION, index=index, url=url, name="Fixture track", kind=kind,
                       track_token=f"fixture-{index}", artist="Fixture artist", length_ms=2000,
                       can_skip=kind == "TrackItem", can_rate=kind == "TrackItem")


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
        bridge.item = playback_item()
        bridge.generation = 2
        cover = {"artUrl": "file:///fixture.png", "artPalette": {"foreground": "#ffffff"}}
        bridge.audio_event("cover", 1, cover)
        emit.assert_not_called()
        bridge.audio_event("cover", 2, cover)
        self.assertEqual(emit.call_args.args[1]["artwork"], cover)
        bridge.snapshot()
        self.assertNotIn("artwork", emit.call_args.args[1])


class BufferingTests(unittest.TestCase):
    def test_clean_eof_before_advertised_length_is_not_a_finished_song(self):
        # HTTPResponse.read1 can return empty bytes after a connection loss.
        # FFmpeg can decode the prefix and exit successfully in that case.
        for length in (None, 8, 16):
            with self.subTest(length=length):
                source = io.BytesIO(b"fragment")
                source.length = length
                blocks = native.buffered_audio(source)
                self.assertEqual(next(blocks), b"fragment")
                with self.assertRaises(HTTPException if length == 16 else StopIteration):
                    next(blocks)

    def test_read_ahead_is_bounded_and_survives_a_blocked_consumer(self):
        full = Event()
        chunks = [bytes([i]) * native.CHUNK_SIZE for i in range(48)]
        class Stream:
            count = 0
            def read(self, size):
                raise AssertionError("Use available bytes without waiting for a full block")
            def read1(self, size):
                if self.count == len(chunks):
                    return b""
                self.count += 1
                if self.count == native.READ_AHEAD_CHUNKS:
                    full.set()
                return chunks[self.count - 1]
        source = Stream()
        blocks = native.buffered_audio(source)
        first = next(blocks)
        self.assertTrue(full.wait(1))
        self.assertLessEqual(source.count, native.READ_AHEAD_CHUNKS + 2)
        self.assertEqual([first, *blocks], chunks)

    def test_download_error_follows_buffered_bytes_instead_of_advancing(self):
        source = Mock()
        source.read1.side_effect = [b"song", TimeoutError("fixture")]
        blocks = native.buffered_audio(source)
        self.assertEqual(next(blocks), b"song")
        with self.assertRaises(TimeoutError):
            next(blocks)


class NativeVolumeTests(unittest.TestCase):
    def test_reports_live_mute_and_wrong_output_without_changing_them(self):
        name = native.AudioControl().stream_name
        stream = {"index": 9, "sink": 4, "mute": True, "corked": False,
                  "properties": {"application.name": APPLICATION_NAME, "media.name": name}}
        sink = {"index": 4, "description": "Headphones", "name": "bluez_output.test",
                "state": "SUSPENDED", "volume": {"left": {"value": 0}, "right": {"value": 0}}}
        run = Mock(side_effect=[Mock(stdout=json.dumps([stream])), Mock(stdout=json.dumps([sink])),
                                Mock(stdout=b"alsa_output.test\n")])
        label = output_quality(name, run=run)
        self.assertIn("Headphones", label)
        self.assertIn("Micro-Pandora is muted", label)
        self.assertIn("desktop output is muted", label)
        self.assertIn("suspended", label)
        self.assertIn("different output", label)
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ["pactl", "--format=json", "list", "sink-inputs"],
            ["pactl", "--format=json", "list", "sinks"], ["pactl", "get-default-sink"]])

    def test_output_check_preserves_the_device_when_default_query_fails(self):
        name = native.AudioControl().stream_name
        stream = {"index": 10, "sink": 4, "mute": False,
                  "properties": {"application.name": APPLICATION_NAME, "media.name": name}}
        sink = {"index": 4, "name": "auto_null", "description": "Dummy Output"}
        run = Mock(side_effect=[Mock(stdout=json.dumps([stream])), Mock(stdout=json.dumps([sink])), OSError])
        self.assertIn("No audio device", output_quality(name, run=run))

    def test_output_quality_uses_the_playing_sink_only(self):
        name = native.AudioControl().stream_name
        stream = {"index": 41, "sink": 9, "properties": {"application.name": APPLICATION_NAME, "media.name": name}}
        sinks = [{"index": 2, "sample_specification": "float32le 2ch 96000Hz"},
                 {"index": 9, "sample_specification": "s16le 2ch 48000Hz",
                  "properties": {"api.bluez5.codec": "sbc_xq"}}]
        run = Mock(side_effect=[Mock(stdout=json.dumps([stream])), Mock(stdout=json.dumps(sinks))])
        self.assertEqual(output_quality(name, run=run), "SBC-XQ · 48 kHz")
        self.assertEqual(output_quality("wrong stream", run=run), "")
        self.assertEqual(output_quality(name, run=Mock(side_effect=OSError)), "")

    def test_ffmpeg_labels_its_pulse_stream_with_the_playback_instance(self):
        control = native.AudioControl()
        opener = Mock()
        opener.open.return_value = io.BytesIO()
        with patch.object(native.subprocess, "Popen", side_effect=OSError("fixture output stopped")) as spawn:
            with self.assertRaisesRegex(OSError, "fixture output stopped"):
                native.render_audio(AUDIO, Mock(), opener=opener, control=control)
        self.assertNotIn("-re", spawn.call_args.args[0])
        self.assertEqual(control.output_delay_ms, 360)
        self.assertEqual(spawn.call_args.args[0][-9:],
                         ["-f", "pulse", "-name", APPLICATION_NAME, "-stream_name", control.stream_name,
                          "-buffer_duration", "300", "default"])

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


class NativePlaybackTests(unittest.TestCase):
    def test_measures_decoder_gaps_only_during_unpaused_playback(self):
        emit = Mock()
        bridge = PlaybackBridge(Mock(), emit)
        with patch("native_pandora_bridge.Thread"):
            bridge._start(playback_item())
            audio = bridge.audio
            audio.mark_progress(2)
            audio.mark_progress(2.12)
            audio.set_paused(True)
            audio.mark_progress(4)
            audio.set_paused(False)
            audio.mark_progress(12)
            self.assertEqual(audio.longest_gap_ms, 0)
            audio.mark_progress(15.7)
            audio.mark_progress(16.7)
            bridge.snapshot()
            self.assertEqual(emit.call_args.args[1]["decoderGapMs"], 3700)
            bridge._start(playback_item(index=2))
            self.assertEqual(emit.call_args.args[1]["decoderGapMs"], 0)

    def test_file_bitrate_estimate_resets_with_each_track(self):
        emit = Mock()
        bridge = PlaybackBridge(Mock(), emit)
        with patch("native_pandora_bridge.Thread"):
            bridge._start(playback_item())
            bridge.audio.source_bytes = 48000
            bridge.snapshot()
            self.assertEqual(emit.call_args.args[1]["sourceKbps"], 192)
            self.assertTrue(emit.call_args.args[1]["sourceKbpsEstimated"])
            bridge._start(playback_item(index=2))
            self.assertEqual(emit.call_args.args[1]["sourceKbps"], 0)
            self.assertFalse(emit.call_args.args[1]["sourceKbpsEstimated"])

    def test_selecting_the_paused_station_resumes_without_restarting_the_track(self):
        client, emit = Mock(), Mock()
        item = playback_item()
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

    def test_desktop_skip_denial_preserves_stream_and_stale_repeats_are_ignored(self):
        client = Mock(session="demo.token", session_notice="", saved_session=False)
        client.stations.return_value = [(STATION, "Fixture radio")]
        client.select.return_value = playback_item()
        client.event.side_effect = [None, native.PandoraError("Pandora declined this skip."), playback_item(index=2)]
        output, desktop = io.StringIO(), Mock()
        with (patch("native_pandora_bridge.signal.signal"), patch("native_pandora_bridge.Thread"),
              patch.dict(sys.modules, {"native_pandora_mpris": desktop}),
              patch("native_pandora_bridge.Queue") as queue):
            queue.return_value.get.side_effect = [
                ("input", 0, json.dumps({"action": "restore"})),
                ("input", 0, json.dumps({"action": "play", "value": STATION})),
                ("progress", 1, 400),
                ("media", 0, ("next", "native-1")),
                ("media", 0, ("next", "native-1")),
                ("media", 0, ("next", "native-1")),
                ("exit", 0, None),
            ]
            serve(client, io.StringIO(), output, media_keys=True)
        messages = [json.loads(line) for line in output.getvalue().splitlines()]
        error = next(i for i, msg in enumerate(messages) if msg["type"] == "error")
        self.assertEqual(messages[error]["message"], "Pandora declined this skip.")
        self.assertEqual(messages[error - 1]["status"], "Playing")
        self.assertEqual(messages[error - 1]["trackId"], "native-1")
        self.assertEqual([call.args[0] for call in client.event.call_args_list], ["started", "skip", "skip"])
        self.assertEqual(desktop.MediaKeys.return_value.update.call_args.args[0]["trackId"], "native-2")
        desktop.MediaKeys.return_value.close.assert_called_once()

    def test_stream_failure_keeps_the_station_for_manual_retry(self):
        client = Mock(session="demo.token", session_notice="", saved_session=False)
        client.stations.return_value = [(STATION, "Fixture radio")]
        client.select.side_effect = [playback_item(), playback_item(index=2)]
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
        first = playback_item()
        second = playback_item(index=2, url="https://audio.p-cdn.us/next.mp3")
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
        client.select.return_value = playback_item()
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

    def test_media_allowlist_keeps_audio_ads_and_rejects_untrusted_urls(self):
        self.assertEqual(playback_item("AudioAdItem").url, AUDIO)
        for url in ("http://audio.p-cdn.us/test.mp3", "https://p-cdn.us.example.invalid/audio",
                    "https://example.invalid@pandora.com/audio", "https://pandora.com:8443/audio",
                    "file:///tmp/other.mp3"):
            with self.subTest(url=url), self.assertRaises(native.PandoraError):
                native.media_url(url)

    def test_expired_url_is_raised_without_starting_ffmpeg(self):
        opener = Mock()
        opener.open.side_effect = HTTPError(AUDIO, 403, "fixture", {}, io.BytesIO())
        with self.assertRaises(native.AudioUrlExpired):
            native.render_audio(AUDIO, Mock(), opener=opener)

    def test_only_temporary_audio_open_errors_are_retryable(self):
        from ssl import SSLCertVerificationError
        from urllib.error import URLError
        opener = Mock()
        for failure, retry in ((TimeoutError(), True), (HTTPException(), True),
                               (HTTPError(AUDIO, 503, "busy", {}, io.BytesIO()), True),
                               (HTTPError(AUDIO, 429, "slow down", {}, io.BytesIO()), False),
                               (URLError(SSLCertVerificationError()), False)):
            with self.subTest(failure=type(failure).__name__), patch("native_pandora.subprocess.Popen") as player:
                opener.open.side_effect = failure
                with self.assertRaises(native.PandoraError) as error:
                    native.render_audio(AUDIO, Mock(), opener=opener)
                self.assertEqual(isinstance(error.exception, native.ConnectionUnavailable), retry)
                self.assertNotIn(AUDIO, str(error.exception))
                player.assert_not_called()

    def test_expired_audio_waits_for_a_listener_action(self):
        client, emit = Mock(), Mock()
        bridge = PlaybackBridge(client, emit)
        with patch("native_pandora_bridge.Thread"):
            bridge._start(playback_item())
            with self.assertRaisesRegex(native.PandoraError, "Press Play"):
                bridge.audio_event("expired", bridge.generation, 0)
        client.select.assert_not_called()
        client.event.assert_not_called()

    def test_stale_rating_does_not_affect_next_track(self):
        client, emit = Mock(), Mock()
        bridge = PlaybackBridge(client, emit)
        with patch("native_pandora_bridge.Thread"):
            bridge._start(playback_item())
            first = bridge.track_key
            bridge._start(playback_item(index=2))
            bridge.audio_event("progress", bridge.generation, 400)
            bridge.command("rate", {"track": first, "rating": "UP"})
        client.rate.assert_not_called()
