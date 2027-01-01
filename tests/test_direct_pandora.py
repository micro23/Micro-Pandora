"""Exercise the native player from listener sign-in to decoded audio without a network."""

from dataclasses import replace
import io
import json
from pathlib import Path
import subprocess
import sys
from threading import Event
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
from native_pandora import PandoraError, render_audio
from native_pandora_bridge import PlaybackBridge, serve
from native_pandora_rest import DirectPandora, SourceUnavailable, _playback_item, _track, _receipt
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
         "albumArt": [{"size": 90, "url": "https://cont-1.p-cdn.com/small.jpg"},
                      {"size": 640, "url": "https://cont-1.p-cdn.com/large.jpg"}]}
AD = {"trackType": "AudioAd", "allowSkip": True, "allowFeedback": True,
      "audioURL": "https://audio.pandora.com/ad", "trackLength": 10}


# The compatibility tests explicitly model a deployment without playback/source.
NO_SOURCE = object()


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
        responses = [response(b"", 404) if value is NO_SOURCE else response(value) for value in replies]
        self.http.getresponse.side_effect = [head(), login(), response(LIBRARY), *responses]
        bridge = PlaybackBridge(self.client, self.emit, artwork=lambda _: {"artUrl": "file:///fixture.png"}, volume=lambda *_: 0.5, **options)
        self.addCleanup(bridge.close)
        bridge.command("login", {"email": EMAIL, "password": PASSWORD})
        return bridge

    def test_login_station_audio_and_logout_through_bridge(self):
        sample = fixture_audio(0.3)
        opener = Mock()
        opener.open.return_value = io.BytesIO(sample)

        def play(url, progress, *, control):
            render_audio(url, progress, control=control, opener=opener, output=("null", "-"))

        bridge = self.player(NO_SOURCE, {"tracks": [TRACK, AD]}, {}, {}, render=play)
        self.assertEqual(bridge.stations, {"ST:123": "Test radio"})
        bridge.command("play", "ST:123")
        while not bridge.started:
            bridge.audio_event(*bridge.inbox.get(timeout=8))
        opener.open.assert_called_once_with(TRACK["audioURL"], timeout=10)
        self.assertTrue(any(data.get("status") == "Playing" and data["positionMs"] > 0 for _, data in self.events))
        self.assertEqual(bridge.item.cover_url, "https://cont-1.p-cdn.com/large.jpg")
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
                          "/api/v1/station/getStations", "/api/v1/playback/source", "/api/v1/playlist/getFragment",
                          "/api/v1/station/trackStarted", "/api/v1/auth/logout"])
        fragment = json.loads(requests[4].kwargs["body"])
        self.assertEqual(fragment["audioFormat"], "mp3-hifi")
        self.assertTrue(fragment["isStationStart"])
        self.assertEqual(fragment["stationId"], "123")

    def test_plan_without_high_quality_keeps_standard_stream_and_ads(self):
        self.http.getresponse.side_effect = [
            head(), response({"authToken": TOKEN, "config": {"flags": ["other"]},
                              "highQualityStreamingEnabled": False}), response(LIBRARY),
            response(b"", 404), response({"tracks": [{**AD, "audioUrlMap": {
                "highQuality": {"audioUrl": TRACK["audioURL"]}}}]})]
        self.client.login(EMAIL, PASSWORD)
        self.client.stations()
        item = self.client.select("ST:123")
        self.assertEqual(item.url, AD["audioURL"])
        self.assertNotIn("audioFormat", json.loads(self.http.request.call_args_list[3].kwargs["body"]))
        self.assertEqual(json.loads(self.http.request.call_args.kwargs["body"])["audioFormat"], "aacplus")
        self.assertFalse(item.can_skip)

    def test_legacy_playlist_declines_mismatched_envelope_and_later_item(self):
        self.player(NO_SOURCE, {"stationId": "456", "tracks": [TRACK]},
                    NO_SOURCE, {"stationId": 123, "tracks": [TRACK, {**AD, "sourceId": "ST:0:456"}]})
        with self.assertRaisesRegex(PandoraError, "different station"):
            self.client.select("ST:123")
        self.assertEqual(self.client.index, 0)
        item = self.client.select("ST:123")
        self.assertEqual(item.source, "ST:123")
        with self.assertRaisesRegex(PandoraError, "different station"):
            self.client.event("ended", item, 12000)
        self.assertEqual(self.client.index, item.index)
        self.assertEqual(self.client.current["trackToken"], item.track_token)

    def test_station_catalog_does_not_overwrite_conflicting_backend_ids(self):
        previous = {"stationId": "123", "pandoraId": "ST:0:123", "name": "Eminem Radio"}
        changed = {**previous, "stationId": "456", "name": "Country Radio"}
        with patch.object(self.client, "request", return_value={"stations": [previous]}):
            self.assertEqual(self.client.stations(), [("ST:0:123", "Eminem Radio")])
        with patch.object(self.client, "request", return_value={"stations": [previous, changed]}):
            with self.assertRaisesRegex(PandoraError, "conflicting station identities"):
                self.client.stations()
        self.assertEqual(self.client.station_ids["ST:0:123"], "123")

    def test_legacy_numeric_alias_matches_catalog_without_guessing_typed_source_ids(self):
        with patch.object(self.client, "request", return_value={"stations": [
            {"stationId": "456", "pandoraId": "ST:123", "name": "Conflicting Radio"}]}):
            with self.assertRaisesRegex(PandoraError, "conflicting station identities"):
                self.client.stations()
        with patch.object(self.client, "request", return_value={"stations": [
            {"stationId": "456", "pandoraId": "ST:shared:123", "name": "Shared Radio"}]}):
            self.assertEqual(self.client.stations(), [("ST:shared:123", "Shared Radio")])
        self.assertEqual(self.client.station_ids["ST:shared:123"], "456")

    def test_queue_keeps_ads_and_honors_track_permissions_and_receipts(self):
        self.player(NO_SOURCE, {"tracks": [TRACK, AD]}, {"tracks": [{**TRACK, "allowSkip": False}]})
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

    def test_fragment_dislike_sends_negative_feedback_before_advancing(self):
        self.player(NO_SOURCE, {"tracks": [TRACK, AD]}, {"allowed": False}, {"feedbackId": "44"})
        item = self.client.select("ST:123")
        with self.assertRaisesRegex(PandoraError, "declined"):
            self.client.rate(item, "DOWN", 500)
        self.receipt.assert_not_called()
        self.assertEqual(self.client.rate(item, "DOWN", 500).kind, "AudioAdItem")
        call = self.http.request.call_args
        self.assertEqual(call.args[1], "/api/v1/station/addFeedback")
        self.assertEqual(json.loads(call.kwargs["body"]), {"trackToken": TRACK["trackToken"], "isPositive": False})
        self.receipt.assert_called_once_with(TRACK["audioSkipUrl"])

    def test_fragment_snooze_preserves_the_next_ad_and_uses_the_skip_receipt(self):
        song = {**TRACK, "allowTiredOfTrack": True}
        self.player(NO_SOURCE, {"tracks": [song, AD]}, {})
        item = self.client.select("ST:123")
        result = self.client.snooze(item, 1250)
        request = self.http.request.call_args
        self.assertEqual(request.args[1], "/api/v3/station/addTiredSong")
        self.assertEqual(json.loads(request.kwargs["body"]), {"trackToken": {"value": song["trackToken"]}})
        following = self.client.after_snooze(item, 1250, result)
        self.assertEqual(following.kind, "AudioAdItem")
        self.receipt.assert_called_once_with(song["audioSkipUrl"])

    def test_skip_flags_have_priority_over_signed_url_and_rewards(self):
        song = {k: v for k, v in TRACK.items() if k not in ("allowSkip", "audioSkipUrl")}
        def can_skip(**fields):
            return _track("ST:123", 1, {**song, **fields}).can_skip
        for fields in ({"allowSkip": True}, {"allowSkip": 1}, {"allowSkip": "true"}, {"canSkip": True},
                       {"allowSkipTrackWithoutLimit": True}, {"audioSkipURL": TRACK["audioSkipUrl"]}):
            self.assertTrue(can_skip(**fields))
        for denial in (False, 0, "false", None, "no"):
            self.assertFalse(can_skip(allowSkip=denial, audioSkipUrl=TRACK["audioSkipUrl"],
                                      allowSkipTrackWithoutLimit=True))
        self.assertFalse(can_skip(rights=["allowSkipAfterLimit"]))
        self.assertFalse(can_skip(audioSkipUrl="https://example.invalid/skip"))
        self.assertFalse(can_skip(allowSkip=True, isAd=1))
        self.assertFalse(can_skip(allowSkip=True, canSkip=False))

    def test_only_confirmed_skip_advances_and_stale_clicks_cannot_skip_twice(self):
        first = {k: v for k, v in TRACK.items() if k not in ("allowSkip", "audioSkipUrl")}
        first["audioSkipURL"] = TRACK["audioSkipUrl"]
        second = {**TRACK, "songTitle": "Second", "trackToken": "second"}
        bridge = self.player(NO_SOURCE, {"tracks": [first, second, AD]}, render=lambda *args, **kwargs: None)
        bridge.command("play", "ST:123")
        key = bridge.track_key
        self.assertTrue(self.events[-1][1]["canGoNext"])
        self.receipt.side_effect = PandoraError("Denied")
        with self.assertRaisesRegex(PandoraError, "Denied"):
            bridge.command("next", key)
        self.assertEqual(bridge.track_key, key)
        self.assertEqual(bridge.item.name, "Example")
        self.receipt.side_effect = None
        bridge.command("next", key)
        bridge.command("next", key)
        self.assertEqual(bridge.item.name, "Second")
        self.assertEqual(self.receipt.call_count, 2)
        self.receipt.assert_called_with(TRACK["audioSkipUrl"])
        bridge.command("next", bridge.track_key)
        self.assertFalse(self.events[-1][1]["canGoNext"])
        self.assertTrue(self.events[-1][1]["isAd"])
        self.assertIn("Ads", self.events[-1][1]["skipReason"])

    def test_skip_receipt_accepts_success_and_never_discloses_the_signed_url(self):
        with patch("native_pandora_rest.build_opener") as factory:
            opener = factory.return_value
            for status in (200, 202, 204):
                reply = io.BytesIO()
                reply.status = status
                opener.open.return_value = reply
                _receipt(TRACK["audioSkipUrl"])
                self.assertTrue(reply.closed)
            opener.open.side_effect = HTTPError(TRACK["audioSkipUrl"], 403, "private", {}, io.BytesIO())
            with self.assertRaisesRegex(PandoraError, "403") as error:
                _receipt(TRACK["audioSkipUrl"])
            self.assertNotIn("opaque", str(error.exception))
            self.assertNotIn("private", str(error.exception))

    def test_refresh_stations_updates_library_without_restarting_audio(self):
        new = {"stationId": "456", "name": "New Radio"}
        bridge = self.player(NO_SOURCE, {"tracks": [TRACK]}, {"stations": [STATION, new]},
                             render=lambda *args, **kwargs: None)
        bridge.command("play", "ST:123")
        key, audio = bridge.track_key, bridge.audio
        bridge.command("refresh-stations", None)
        self.assertEqual(bridge.track_key, key)
        self.assertIs(bridge.audio, audio)
        self.assertEqual([x["name"] for x in self.events[-1][1]["stations"]], ["Test radio", "New Radio"])

    def test_cover_uses_display_resolution_or_best_supported_size(self):
        unsupported = [None, {"size": "640", "url": "https://cont-1.p-cdn.com/unknown.jpg"},
                       {"size": 640, "url": "https://mediaserver-cont-ch1-1-v4v6.pandora.com/album.jpg"},
                       {"size": 640, "url": "https://cont-1.p-cdn.com.example.invalid/album.jpg"},
                       {"size": 640, "url": "http://cont-1.p-cdn.com/album.jpg"}]
        fallback = "https://cont-1.p-cdn.us/large.jpg"
        mixed = unsupported + [{"size": 130, "url": "https://cont-1.p-cdn.com/small.jpg"},
                               {"size": 640, "url": "https://cont-1.p-cdn.com/medium.jpg"},
                               {"size": 2048, "url": "https://cont-1.p-cdn.com/oversize.jpg"},
                               {"size": 1080, "url": fallback}]
        self.player(NO_SOURCE, {"tracks": [{**TRACK, "albumArt": mixed}]},
                    NO_SOURCE, {"tracks": [{**TRACK, "albumArt": unsupported}]})
        with patch("native_pandora_art.build_opener") as opener:
            self.assertEqual(self.client.select("ST:123").cover_url, fallback)
            self.assertEqual(self.client.select("ST:123").cover_url, "")
            opener.assert_not_called()

    def test_album_recovery_without_playback_art_or_after_failed_download(self):
        artist, album = "Styles P", "A Gangster And A Gentleman"
        good = "https://cont-1.p-cdn.com/album.jpg"
        bad = "https://cont-1.p-cdn.com/wrong.jpg"
        row = {"type": "album", "artistName": artist, "name": "A Gangster & a Gentleman",
               "art": [{"size": 500, "url": good}]}
        for source in ("", "https://cont-1.p-cdn.com/expired.jpg"):
            self.client.session = TOKEN
            self.client.request = Mock(return_value={"items": [
                dict(row, artistName="Someone Else", art=bad),
                dict(row, name=album + " Live", art=bad),
                dict(row, art="https://other.example/album.jpg"), row]})
            item = _playback_item("ST:123", 1, {"type": "Track", "index": 0, "duration": 225,
                "name": "Good Times", "artistName": artist, "albumName": album,
                "audioUrl": TRACK["audioURL"], "artUrl": source})
            artwork = Mock(side_effect=lambda url: {"artUrl": "file:///album.png"} if url == good else {})
            bridge = PlaybackBridge(self.client, self.emit, render=lambda *a, **k: None, artwork=artwork)
            self.addCleanup(bridge.shutdown)
            bridge._start(item)
            while True:
                kind, generation, data = bridge.inbox.get(timeout=2)
                if kind == "cover":
                    break
            self.assertEqual(generation, bridge.generation)
            self.assertEqual([c.args[0] for c in artwork.call_args_list], ([source] if source else []) + [good])
            self.client.request.assert_called_once_with("/v1/search/fullSearch", {"query": artist + " " + album})
            bridge.shutdown()

    def test_first_song_prefers_sized_cover_over_unsized_art_and_retries_same_song(self):
        small = "https://cont-1.p-cdn.com/thumb.jpg"
        middle = "https://cont-1.p-cdn.com/backup.jpg"
        best = "https://cont-1.p-cdn.com/display.jpg"
        row = {"type": "Track", "index": 0, "duration": 30, "audioUrl": TRACK["audioURL"],
               "artUrl": small,
               "albumArt": [{"size": 1600, "url": "https://other.example/forged.jpg"},
                            {"size": 640, "url": middle}, {"size": 960, "url": best},
                            {"size": 800, "url": best}]}
        item = _playback_item("ST:123", 1, row)
        self.assertEqual((item.cover_url, item.cover_fallbacks), (best, (middle, small)))

        artwork = Mock(side_effect=[OSError("missing cover"), {"artUrl": "file:///album.png"}])
        bridge = PlaybackBridge(self.client, self.emit, render=lambda *a, **k: None, artwork=artwork)
        self.addCleanup(bridge.shutdown)
        bridge._start(item)
        while True:
            kind, generation, data = bridge.inbox.get(timeout=2)
            if kind == "cover":
                break
        self.assertEqual((generation, data), (bridge.generation, {"artUrl": "file:///album.png"}))
        self.assertEqual([c.args[0] for c in artwork.call_args_list], [best, middle])

    def test_old_song_cover_failure_does_not_retry_after_new_selection(self):
        ready, finished = Event(), Event()
        older_source = "https://cont-1.p-cdn.com/first-song.jpg"
        old_alternate = "https://cont-1.p-cdn.com/old-backup.jpg"
        newer_source = "https://cont-1.p-cdn.com/second-song.jpg"

        def get_art(url):
            if url == older_source:
                ready.set()
                finished.wait(2)
                return {}
            self.assertEqual(url, newer_source)
            return {"artUrl": "file:///new-song.png"}

        artwork = Mock(side_effect=get_art)
        bridge = PlaybackBridge(self.client, self.emit, render=lambda *a, **k: None, artwork=artwork)
        self.addCleanup(bridge.shutdown)
        item = _track("ST:123", 1, TRACK)
        bridge._start(replace(item, cover_url=older_source, cover_fallbacks=(old_alternate,)))
        try:
            self.assertTrue(ready.wait(2))
            bridge._start(replace(item, cover_url=newer_source, cover_fallbacks=()))
        finally:
            finished.set()
        while True:
            kind, generation, data = bridge.inbox.get(timeout=2)
            if kind == "cover":
                break
        self.assertEqual((generation, data), (bridge.generation, {"artUrl": "file:///new-song.png"}))
        self.assertEqual([c.args[0] for c in artwork.call_args_list], [older_source, newer_source])

    def test_pause_resume_and_feedback(self):
        self.player(NO_SOURCE, {"tracks": [TRACK, AD]}, {}, {}, {}, {"feedbackId": "456"}, {})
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

    def test_saved_thumb_survives_replay_on_fresh_client_same_station_only(self):
        station = "ST:123"
        other = "ST:456"
        ratings = {}
        writes = []

        def client_for(platform, modern):
            client = DirectPandora(session_store=None, receipt=Mock())
            client.station_ids = {station: "123", other: "456"}
            client._device = platform
            current = None

            def item(number):
                token = f"{platform}-track-{number}"
                rating = ratings.get(number, 0)
                if modern:
                    return {"item": {"type": "Track", "index": 17, "sourceId": f"ST:0:{number}",
                                     "pandoraId": "TR:4", "trackToken": token, "songName": TRACK["songTitle"],
                                     "audioUrl": TRACK["audioURL"], "interactions": ["THUMB"],
                                     "feedbackValue": "UP" if rating == 1 else ""}}
                return {"tracks": [{**TRACK, "trackToken": token, "rating": rating}]}

            def request(endpoint, payload):
                nonlocal current
                if endpoint == "/v1/playback/source":
                    if not modern:
                        raise SourceUnavailable()
                    current = payload["sourceId"].rsplit(":", 1)[-1]
                    return item(current)
                if endpoint == "/v1/playlist/getFragment":
                    current = payload["stationId"]
                    return item(current)
                if endpoint == "/v1/playback/current":
                    return item(current)
                if endpoint == "/v1/action/thumbUp":
                    self.assertEqual(payload["trackToken"], f"{platform}-track-{current}")
                    self.assertEqual(payload["sourceId"], f"ST:0:{current}")
                    self.assertEqual(payload["pandoraId"], "TR:4")
                elif endpoint == "/v1/station/addFeedback":
                    self.assertEqual(payload, {"trackToken": f"{platform}-track-{current}", "isPositive": True})
                else:
                    self.fail(f"Unexpected endpoint {endpoint}")
                ratings[current] = 1
                writes.append(endpoint)
                return {"feedbackId": "1234"} if not modern else {}

            client.request = Mock(side_effect=request)
            return client

        for writer_is_modern in (False, True):
            ratings.clear()
            writes.clear()
            writer = client_for("writer", modern=writer_is_modern)
            playing = writer.select(station)
            self.assertEqual(writer.rate(playing, "UP", 1250).rating, "UP")
            reader = client_for("other-device", modern=not writer_is_modern)
            replay = reader.select(station)
            self.assertNotEqual(playing.track_token, replay.track_token)
            self.assertEqual(replay.rating, "UP")
            self.assertEqual(reader.select(other).rating, "")
            self.assertEqual(writes, ["/v1/action/thumbUp" if writer_is_modern else "/v1/station/addFeedback"])

    def test_consume_explicit_rating_without_boolean_or_ad_false_positives(self):
        for value, expected in ((1, "UP"), (-1, "DOWN"), (0, ""), ("UP", "UP"), ("DOWN", "DOWN"),
                                (True, ""), (False, ""), ("unrecognized", "")):
            self.assertEqual(_track("ST:123", 1, {**TRACK, "rating": value}).rating, expected)
            self.assertEqual(_playback_item("ST:123", 1, {"type": "Track", "index": 0,
                              "audioUrl": TRACK["audioURL"], "rating": value}).rating, expected)
        self.assertEqual(_track("ST:123", 1, {**TRACK, "rating": 0, "feedbackValue": "UP"}).rating, "")
        self.assertEqual(_playback_item("ST:123", 1, {"type": "Track", "index": 0,
                         "audioUrl": TRACK["audioURL"], "rating": 1, "feedbackValue": "DOWN"}).rating, "DOWN")
        self.assertEqual(_track("ST:123", 1, {**AD, "rating": 1}).rating, "")

    def test_live_catalog_save_once_without_playing(self):
        self.player({"items": [
            {"type": "artist", "musicId": "R54849", "name": "Fleetwood Mac"},
            {"type": "track", "musicId": "S22306", "name": "Dreams", "artistName": "Fleetwood Mac"},
        ]}, {"stationId": "456", "name": "Fleetwood Mac Radio"})
        client = self.client
        previous = client.current
        results = client.search_factories(" Fleetwood Mac ")
        self.assertEqual(json.loads(self.http.request.call_args.kwargs["body"]), {"query": "Fleetwood Mac"})
        self.assertEqual([key for key, _ in results], ["SF:mcR54849", "SF:mcS22306"])
        self.assertEqual(client.create_station("SF:mcR54849"), ("ST:456", "Fleetwood Mac Radio"))
        self.assertIs(client.current, previous)
        with self.assertRaises(PandoraError):
            client.create_station("SF:mcR54849")

    def test_only_create_from_current_search(self):
        self.player({"artists": [{"musicId": "R1234", "name": "Example"}]},
                    {"name": "Example Radio", "stationId": "456"}, NO_SOURCE, {"tracks": [TRACK]})
        client = self.client
        self.assertEqual(client.search_factories("Example"), [("SF:mcR1234", "Example")])
        with self.assertRaises(PandoraError):
            client.select("SF:other", create=True)
        self.assertEqual(client.select("SF:mcR1234", create=True).source, "ST:456")

    def test_invalid_audio_or_unsupported_items_never_advance_silently(self):
        for bad in (None, {"trackType": "Unknown"}, {**TRACK, "audioURL": "file:///tmp/track.mp3"},
                    {**TRACK, "audioURL": "https://pandora.com.example.invalid/"}):
            self.client.station_ids["ST:123"] = "123"
            with patch.object(self.client, "request", side_effect=[SourceUnavailable(), {"tracks": [bad, TRACK]}]):
                with self.assertRaises(PandoraError):
                    self.client.select("ST:123")
            self.assertFalse(self.client.current)
        self.receipt.assert_not_called()

    def test_reject_untrusted_receipt_and_unknown_station(self):
        self.player(NO_SOURCE, {"tracks": [{**TRACK, "audioReceiptURL": "https://example.invalid/"}]})
        with self.assertRaises(PandoraError):
            self.client.select("ST:100")
        item = self.client.select("ST:123")
        with self.assertRaises(PandoraError):
            self.client.event("ended", item, 1)
        self.receipt.assert_not_called()

    def test_invalid_login_over_pipe_and_unexpected_options_are_rejected(self):
        data = json.dumps({"action": "login", "value": {"email": None, "password": PASSWORD}})
        output = io.StringIO()
        with patch("native_pandora_bridge.signal.signal"):
            serve(self.client, io.StringIO(data + "\n"), output)
        self.assertNotIn(PASSWORD, output.getvalue())
        self.assertIn('"type": "error"', output.getvalue())
        self.connection.assert_not_called()
        result = subprocess.run([str(ROOT / "helpers/native-pandora"), "--direct", "--bridge", "--unexpected"], input=b"", capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 2)

    def test_long_station_and_track_credits_survive_both_playback_formats_and_search(self):
        name = "The Orchestra and " * 36 + "the Chorus"
        artist = "Soloist, " * 74 + "and Guest"
        album = "The Complete Collection " * 24 + "Volume VII"
        with patch.object(self.client, "request", return_value={"stations": [dict(STATION, name=name)]}):
            self.assertEqual(self.client.stations(), [("ST:123", name)])
        for item in (
            _track("ST:123", 1, dict(TRACK, songTitle=name, artistName=artist, albumTitle=album)),
            _playback_item("ST:123", 1, dict(TRACK, type="Track", index=1, songName=name,
                                             artistName=artist, albumName=album)),
        ):
            self.assertEqual((item.name, item.artist, item.album), (name, artist, album))
        rows = [dict(type="song", name=name, artistName=artist, musicId="S23")]
        with patch.object(self.client, "request", return_value={"items": rows}):
            self.assertEqual(self.client.search_factories("Chorus"), [("SF:mcS23", name + " — " + artist)])

    def test_paginated_stations_preserve_order_and_filter_invalid_entries(self):
        rows = [{"stationId": str(i), "name": f"Radio {i}"} for i in range(51)]
        with patch.object(self.client, "request", side_effect=[
                {"stations": rows[:50], "totalStations": 52},
                {"stations": [None, rows[50]], "totalStations": 52}]) as request:
            self.assertEqual(self.client.stations(), [(f"ST:{i}", f"Radio {i}") for i in range(51)])
            self.assertEqual([call.args[1]["startIndex"] for call in request.call_args_list], [0, 50])
