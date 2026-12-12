"""Direct sign-in, restart, and sign-out with an isolated desktop keyring."""

import json
import os
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

from test_rest_session import EMAIL, PASSWORD, TOKEN, head, login, response
from native_pandora import PandoraError
from native_pandora_bridge import PlaybackBridge
from native_pandora_rest import DirectPandora
from native_pandora_rest_session import KEYRING_SCOPE
from native_pandora_session import KeyringError, KeyringSessionStore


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
        self.store = KeyringSessionStore(KEYRING_SCOPE, run=self.keyring.run)

    def client(self, *replies):
        connection = Mock()
        connection.return_value.getresponse.side_effect = [head(), *replies]
        return DirectPandora(session_store=self.store, connection=connection)

    def login(self):
        client = self.client(login())
        client.login(EMAIL, PASSWORD)
        return client

    def test_restart_keeps_the_listener_session_without_storing_credentials(self):
        self.login()
        saved = json.loads(next(iter(self.keyring.items.values())))
        self.assertEqual(set(saved), {"device", "token"})
        self.assertEqual(saved["token"], TOKEN)
        self.assertNotIn(TOKEN, repr(self.keyring.commands))
        for secret in (EMAIL, PASSWORD):
            self.assertNotIn(secret, repr(self.keyring.items))
        restored = self.client(response({"stations": [{"stationId": "1", "name": "Fixture"}]}))
        events = Mock()
        bridge = PlaybackBridge(restored, events)
        bridge.command("restore", None)
        self.assertTrue(restored.saved_session)
        self.assertEqual(bridge.stations, {"ST:1": "Fixture"})
        self.assertEqual(restored.session, TOKEN)
        self.assertEqual(restored.connection.return_value.request.call_args.args[1],
                         "/api/v1/station/getStations")
        self.assertNotIn(TOKEN, repr(events.call_args_list))

    def test_reads_preview_listener_session(self):
        self.login()
        key = next(iter(self.keyring.items))
        record = json.loads(self.keyring.items[key])
        record["refresh_token"] = record.pop("token")
        self.keyring.items[key] = json.dumps(record).encode()
        self.assertEqual(self.store.load().token, TOKEN)

    def test_old_player_sign_out_preserves_new_sign_in(self):
        previous = self.login()
        newer = self.client(response({"authToken": "new.session"}))
        newer.login(EMAIL, PASSWORD)
        previous.connection.return_value.getresponse.side_effect = [response({})]
        events = Mock()
        PlaybackBridge(previous, events).command("sign-out", None)
        events.assert_called_with("authFinished", {"action": "sign-out", "otherSessionSaved": True})
        self.assertEqual(self.store.load().token, "new.session")
        self.assertEqual(previous.connection.return_value.request.call_args.args[1], "/api/v1/auth/logout")

    def test_sign_out_clears_local_session_when_remote_logout_is_unavailable(self):
        client = self.login()
        client.connection.return_value.getresponse.side_effect = [response({}, 503)]
        client.sign_out()
        self.assertIsNone(client.session)
        self.assertIsNone(self.store.load())
        self.assertIn("did not confirm", client.session_notice)
        self.assertFalse(self.client().restore())

    def test_invalid_token_is_removed_but_transient_errors_preserve_it(self):
        self.login()
        client = self.client(response({}, 503), response({}, 401))
        self.assertTrue(client.restore())
        with self.assertRaisesRegex(PandoraError, "unavailable"):
            client.stations()
        self.assertEqual(self.store.load().token, TOKEN)
        with self.assertRaisesRegex(PandoraError, "expired"):
            client.stations()
        self.assertIsNone(self.store.load())

    def test_large_secret_is_rejected_before_the_keyring_tool_can_truncate_it(self):
        self.login()
        device = self.store.load().device
        before = len(self.keyring.commands)
        with self.assertRaisesRegex(KeyringError, "exceeds"):
            self.store.save(device, "a" * 8192)
        self.assertEqual(len(self.keyring.commands), before)
        self.assertEqual(self.store.load().token, TOKEN)
