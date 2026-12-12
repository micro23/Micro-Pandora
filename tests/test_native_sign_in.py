"""Exercise native pairing and saved sessions without contacting Pandora or the desktop keyring."""

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import parse_qs

from test_native_pandora import AUDIO, STATION, device_response, fixture_audio, native, playback_item, token_response
from native_pandora_bridge import PlaybackBridge
from native_pandora_session import KeyringError, KeyringSessionStore


ORIGIN = "https://sign-in.example.invalid"


class FixtureKeyring:
    def __init__(self):
        self.items = {}
        self.commands = []

    def run(self, argv, *, input, **options):
        command = argv[1]
        self.commands.append(argv)
        attributes = tuple(argv[3:] if command == "store" else argv[2:])
        if command == "lookup":
            stored = self.items.get(attributes)
            return subprocess.CompletedProcess(argv, 0 if stored else 1, stored or b"", b"")
        if command == "store":
            self.items[attributes] = input
        elif command == "clear":
            self.items.pop(attributes, None)
        else:
            raise AssertionError("Unexpected keyring operation.")
        return subprocess.CompletedProcess(argv, 0, b"", b"")


class SavedSignInTests(unittest.TestCase):
    def setUp(self):
        directory = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, {"XDG_RUNTIME_DIR": directory}))
        self.keyring = FixtureKeyring()
        self.store = KeyringSessionStore(ORIGIN, run=self.keyring.run)

    def pair(self):
        request = Mock(side_effect=[(200, {**device_response(), "client_id": "owned-app"}), (200, token_response())])
        client = native.Pandora(request=request, sign_in_url=ORIGIN, session_store=self.store, clock=lambda: 0)
        client.pair(None, Mock(), sleep=Mock())
        return client

    def test_restart_preserves_the_device_and_rotates_only_the_refresh_credential(self):
        original = self.pair()
        self.assertTrue(original.saved_session)
        saved = json.loads(next(iter(self.keyring.items.values())))
        self.assertEqual(saved, {"device": original.device, "refresh_token": "demo.refresh"})
        self.assertEqual(KeyringSessionStore("https://different.example.invalid", run=self.keyring.run).load(), None)
        request = Mock(return_value=(200, token_response("restarted.access", "rotated.refresh")))
        replacement = native.Pandora(request=request, sign_in_url=ORIGIN, session_store=self.store)
        self.assertTrue(replacement.restore())
        self.assertEqual(replacement.device, original.device)
        self.assertEqual(replacement.session, "restarted.access")
        self.assertEqual(self.store.load().refresh_token, "rotated.refresh")
        self.assertNotIn("demo.refresh", repr(self.keyring.commands))
        request.assert_called_once_with(ORIGIN + "/v1/refresh", b'{"refresh_token": "demo.refresh"}', native.JSON_HEADERS)

    def test_main_player_plays_after_pairing_window_closes_and_after_restart(self):
        verification_windows = []
        gateway_calls = []
        playback_calls = []
        screened_url = "https://www.pandora.com/activate?code=TEST1234"
        opener = Mock()
        audio = fixture_audio(0.4)
        opener.open.side_effect = lambda *_args, **_kwargs: io.BytesIO(audio)

        def request(url, data, headers):
            self.assertNotIn("cookie", {key.lower() for key in headers})
            if url == ORIGIN + "/v1/device":
                self.assertEqual((json.loads(data), headers), ({}, native.JSON_HEADERS))
                gateway_calls.append("device")
                return 200, {**device_response(), "client_id": "owned-app", "interval": 1,
                             "verification_uri_complete": screened_url}
            if url == native.TOKEN_URL:
                self.assertEqual([window.returncode for window in verification_windows], [0])
                self.assertEqual(parse_qs(data.decode()), {"grant_type": [native.DEVICE_GRANT],
                                 "client_id": ["owned-app"], "device_code": ["device-fixture"]})
                self.assertEqual(headers, native.FORM_HEADERS)
                gateway_calls.append("exchange")
                return 200, token_response()
            if url == ORIGIN + "/v1/refresh":
                self.assertEqual(json.loads(data), {"refresh_token": "demo.refresh"})
                self.assertEqual(headers, native.JSON_HEADERS)
                gateway_calls.append("refresh")
                return 200, token_response("resumed.access", "rotated.refresh")

            self.assertEqual(url, native.GRAPHQL_URL)
            self.assertEqual([window.returncode for window in verification_windows], [0])
            query = json.loads(data)["query"]
            if "NativeStations" in query:
                return 200, {"data": {"collection": {"items": [{"id": STATION, "name": "My station"}]}}}
            for method in ("setSource", "setStarted", "setEnded"):
                if method + "(" in query:
                    playback_calls.append((method, headers["Authorization"], query))
                    result = playback_item() if method == "setSource" else {"status": "OK"}
                    return 200, {"data": {"playback": {method: result}}}
            self.fail("Unexpected playback request")

        def render(url, progress, *, control):
            native.render_audio(url, progress, control=control, opener=opener, output=("null", "-"))

        devices = []
        for action, token in (("pair", "demo.token"), ("restore", "resumed.access")):
            states = []

            def emit(kind, payload):
                if kind == "pairing":
                    self.assertEqual(payload, {"url": device_response()["verification_uri"], "code": "TEST1234"})
                    # A separate process accepts the fixture code and closes before the player gets a token.
                    verification_windows.append(subprocess.run(
                        [sys.executable, "-c", "raise SystemExit(input() != 'TEST1234')"],
                        input=payload["code"] + "\n", text=True, check=True, timeout=3))
                elif kind == "state":
                    states.append(payload)

            store = KeyringSessionStore(ORIGIN, run=self.keyring.run)
            client = native.Pandora(sign_in_url=ORIGIN, session_store=store, request=request)
            player = PlaybackBridge(client, emit, render=render, volume=lambda *_: 1.0)
            try:
                player.command(action, None)
                self.assertTrue(states[-1]["connected"])
                self.assertTrue(states[-1]["savedSession"])
                self.assertEqual(states[-1]["stations"][0]["id"], STATION)
                devices.append(client.device)
                playback_calls.clear()
                player.command("play", STATION)
                while player.item is not None:
                    player.audio_event(*player.inbox.get(timeout=5))
                self.assertEqual([method for method, _, _ in playback_calls], ["setSource", "setStarted", "setEnded"])
                for _, bearer, query in playback_calls:
                    self.assertEqual(bearer, "Bearer " + token)
                    self.assertIn(f'deviceUuid:"{client.device}"', query)
                self.assertTrue(any(state["status"] == "Playing" and state["positionMs"] > 0 for state in states))
                self.assertEqual(states[-1]["status"], "Stopped")
            finally:
                player.close()
        self.assertEqual(devices[0], devices[1])
        self.assertEqual(gateway_calls, ["device", "exchange", "refresh"])
        self.assertEqual(opener.open.call_count, 2)
        for call in opener.open.call_args_list:
            self.assertEqual(call.args, (AUDIO,))
        self.assertEqual(self.store.load().refresh_token, "rotated.refresh")

    def test_signing_out_an_old_player_preserves_a_newly_paired_session(self):
        old_player = self.pair()
        new_player = native.Pandora(sign_in_url=ORIGIN, session_store=self.store, request=Mock(
            side_effect=[(200, {**device_response(), "client_id": "owned-app"}),
                         (200, token_response("new.access", "new.refresh"))]))
        new_player.pair(None, Mock(), sleep=Mock())
        old_player.request = Mock(return_value=(200, {}))
        events = Mock()
        PlaybackBridge(old_player, events).command("sign-out", None)
        events.assert_called_with("authFinished", {"action": "sign-out", "otherSessionSaved": True})
        old_player.request.assert_called_once_with(
            ORIGIN + "/v1/revoke", b'{"refresh_token": "demo.refresh"}', native.JSON_HEADERS)
        self.assertEqual(self.store.load().device, new_player.device)
        self.assertEqual(self.store.load().refresh_token, "new.refresh")

    def test_sign_out_erases_the_local_credential_even_if_revocation_is_unavailable(self):
        client = self.pair()
        request = Mock(return_value=(503, {}))
        client.request = request
        client.sign_out()
        request.assert_called_once_with(ORIGIN + "/v1/revoke", b'{"refresh_token": "demo.refresh"}', native.JSON_HEADERS)
        self.assertIsNone(client.session)
        self.assertIsNone(self.store.load())
        self.assertIn("did not confirm", client.session_notice)
        later = native.Pandora(request=Mock(), sign_in_url=ORIGIN, session_store=self.store)
        self.assertFalse(later.restore())
        later.request.assert_not_called()

    def test_denied_refresh_discards_a_stale_credential_but_transient_errors_retain_it(self):
        self.pair()
        request = Mock(side_effect=[(503, {}), (401, {})])
        client = native.Pandora(request=request, sign_in_url=ORIGIN, session_store=self.store)
        with self.assertRaisesRegex(native.PandoraError, "could not renew"):
            client.restore()
        self.assertEqual(self.store.load().refresh_token, "demo.refresh")
        with self.assertRaisesRegex(native.PandoraError, "declined the renewal"):
            client.restore()
        self.assertIsNone(self.store.load())

    def test_large_secret_is_rejected_before_the_keyring_tool_can_truncate_it(self):
        client = self.pair()
        before = len(self.keyring.commands)
        with self.assertRaisesRegex(KeyringError, "exceeds"):
            self.store.save(client.device, "a" * 8192)
        self.assertEqual(len(self.keyring.commands), before)
        self.assertEqual(self.store.load().refresh_token, "demo.refresh")

    def test_unavailable_keyring_makes_local_removal_unconfirmed_but_revocation_still_runs(self):
        client = self.pair()
        self.store.run = Mock(return_value=subprocess.CompletedProcess([], 1, b"", b""))
        client.request = Mock(return_value=(200, {"signed_out": True}))
        events = Mock()
        PlaybackBridge(client, events).command("sign-out", None)
        events.assert_called_with("authFinished", {"action": "sign-out", "otherSessionSaved": False})
        self.assertIsNone(client.session)
        self.assertIn("could not remove", client.session_notice)
        client.request.assert_called_once_with(ORIGIN + "/v1/revoke", b'{"refresh_token": "demo.refresh"}', native.JSON_HEADERS)
