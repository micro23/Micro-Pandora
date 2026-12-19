"""Direct sign-in, restart, and sign-out with an isolated desktop keyring."""

import json
import os
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

from test_rest_session import EMAIL, PASSWORD, TOKEN, head, login, response
from native_pandora import ConnectionUnavailable, PandoraError
from native_pandora_bridge import PlaybackBridge
from native_pandora_rest import DirectPandora
from native_pandora_rest_session import KEYRING_SCOPE
from native_pandora_session import KeyringAccessDenied, KeyringError, KeyringSessionStore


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

    def login(self, remember=False):
        client = self.client(login())
        client.login(EMAIL, PASSWORD, keep_signed_in=remember)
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
        client = self.client(response({}, 503), response({}, 401), head(), response({}, 401))
        self.assertTrue(client.restore())
        with self.assertRaisesRegex(PandoraError, "unavailable"):
            client.stations()
        self.assertEqual(self.store.load().token, TOKEN)
        with self.assertRaisesRegex(PandoraError, "expired"):
            client.stations()
        self.assertIsNone(self.store.load())

    def test_opt_in_renews_expired_token_after_restart_and_sign_out_forgets_everything(self):
        initial = self.client(login(), response({"stations": []}))
        events = Mock()
        PlaybackBridge(initial, events).command("login", {
            "email": EMAIL, "password": PASSWORD, "keepSignedIn": True})
        self.assertTrue(events.call_args.args[1]["keepSignedIn"])
        saved = self.store.load()
        self.assertEqual((saved.login.email, saved.login.password), (EMAIL, PASSWORD))
        library = {"stations": [{"stationId": "1", "name": "Fixture"}]}
        client = self.client(response({}, 401), head(), response({}, 401), head(),
                             response({"authToken": "renewed"}), response(library))
        bridge = PlaybackBridge(client, events)
        bridge.command("restore", None)
        self.assertEqual(bridge.stations, {"ST:1": "Fixture"})
        self.assertEqual(client.session, "renewed")
        self.assertEqual(client._device, saved.device)
        self.assertEqual(self.store.load().token, "renewed")
        calls = client.connection.return_value.request.call_args_list
        self.assertEqual([c.args[1] for c in calls], [
            "/", "/api/v1/station/getStations", "/", "/api/v1/station/getStations",
            "/", "/api/v1/auth/login", "/api/v1/station/getStations"])
        self.assertEqual(json.loads(calls[-2].kwargs["body"])["password"], PASSWORD)
        self.assertEqual(calls[-1].kwargs["headers"]["X-AuthToken"], "renewed")
        for secret in (EMAIL, PASSWORD):
            self.assertNotIn(secret, repr(calls[:-2] + calls[-1:]))
            self.assertNotIn(secret, repr(vars(client)))
            self.assertNotIn(secret, repr(saved.login))
        restarted = self.client(response(library), response({}))
        PlaybackBridge(restarted, events).command("restore", None)
        self.assertTrue(restarted.keep_signed_in)
        self.assertEqual(restarted.session, "renewed")
        restarted.sign_out()
        self.assertFalse(restarted.keep_signed_in)
        self.assertFalse(self.keyring.items)
        self.assertFalse(self.client().restore())
        for secret in (EMAIL, PASSWORD, TOKEN, "renewed"):
            self.assertNotIn(secret, repr(self.keyring.commands))
            self.assertNotIn(secret, repr(events.call_args_list))

    def test_only_explicit_opt_in_remembers_login(self):
        self.login(True)
        for flag in (False, "true", 1, None):
            client = self.login(flag)
            self.assertFalse(client.keep_signed_in)
            self.assertIsNone(self.store.load().login)
            self.assertNotIn(PASSWORD, repr(self.keyring.items))

    def test_newer_login_is_never_used_or_overwritten_on_expiry(self):
        previous = self.login(True)
        newer = self.login(True)
        previous.connection.return_value.getresponse.side_effect = [response({"errorCode": 1001}, 401)]
        with self.assertRaisesRegex(PandoraError, "expired"):
            previous.stations()
        self.assertEqual(self.store.load().device, newer._device)
        self.assertEqual(previous.connection.return_value.request.call_count, 3)

    def test_sign_out_during_renewal_wins(self):
        initial = self.login(True)
        session = self.client()
        self.assertTrue(session.restore())
        def answers():
            yield head()
            yield response({"errorString": "AUTH_TOKEN_EXPIRED"}, 401)
            yield head()
            initial.connection.return_value.getresponse.side_effect = [response({})]
            initial.sign_out()
            yield response({"authToken": "renewed"})
        session.connection.return_value.getresponse.side_effect = answers()
        with self.assertRaisesRegex(PandoraError, "expired"):
            session.stations()
        self.assertIsNone(session.session)
        self.assertFalse(self.keyring.items)

    def test_bad_password_is_forgotten_and_never_retried(self):
        self.login(True)
        client = self.client(response({"errorCode": "1001"}, 400), head(),
                             response({"errorString": "INVALID_CREDENTIALS", "message": PASSWORD}, 401))
        self.assertTrue(client.restore())
        with self.assertRaisesRegex(PandoraError, "declined") as failure:
            client.stations()
        self.assertNotIn(PASSWORD, str(failure.exception))
        self.assertIsNone(client.session)
        self.assertIsNone(self.store.load())
        self.assertFalse(client.restore())
        self.assertEqual(client.connection.return_value.request.call_count, 4)

    def test_verification_and_temporary_failure_preserve_opt_in_without_login_loop(self):
        self.login(True)
        for failed in (response({}, 503), response({}, 429), response({"errorCode": 1215}, 401),
                       response({"authToken": "bad\nheader"})):
            expired = {"errorString": "INVALID_AUTH_TOKEN"}
            client = self.client(response(expired, 401), head(), failed, response(expired, 401))
            self.assertTrue(client.restore())
            with self.assertRaises(PandoraError):
                client.stations()
            with self.assertRaisesRegex(PandoraError, "Wait a minute"):
                client.stations()
            self.assertEqual(self.store.load().token, TOKEN)
            self.assertTrue(client.keep_signed_in)
            self.assertEqual(client.connection.return_value.request.call_count, 5)

    def test_malformed_saved_login_is_rejected_locally(self):
        self.login(True)
        key = next(iter(self.keyring.items))
        record = json.loads(self.keyring.items[key])
        for malformed in ({"email": EMAIL}, {"email": EMAIL, "password": 123}, [], None):
            self.keyring.items[key] = json.dumps({**record, "login": malformed}).encode()
            client = self.client()
            self.assertFalse(client.restore())
            client.connection.assert_not_called()

    def test_renewal_does_not_repeat_user_actions(self):
        for endpoint in ("/v1/action/skip", "/v1/action/thumbUp", "/v1/station/createStation"):
            self.login(True)
            client = self.client(response({"errorCode": 1001}, 401), head(), response({"authToken": "renewed"}))
            self.assertTrue(client.restore())
            with self.assertRaisesRegex(PandoraError, "Try that action again"):
                client.request(endpoint, {})
            self.assertEqual(client.session, "renewed")
            paths = [c.args[1] for c in client.connection.return_value.request.call_args_list]
            self.assertEqual(paths.count("/api" + endpoint), 1)

    def test_second_rejection_after_renewal_does_not_cause_a_loop(self):
        self.login(True)
        client = self.client(response({"errorCode": 1001}, 401), head(), response({"authToken": "renewed"}),
                             response({"errorCode": 1001}, 401))
        self.assertTrue(client.restore())
        with self.assertRaisesRegex(PandoraError, "could not confirm"):
            client.stations()
        self.assertEqual(self.store.load().token, "renewed")
        self.assertEqual(client.connection.return_value.request.call_count, 5)

    def test_sign_out_and_connection_check_never_trigger_renewal(self):
        client = self.login(True)
        client.connection.return_value.getresponse.side_effect = [response({"errorCode": 1001}, 401), head()]
        client.sign_out()
        client.check_connection()
        self.assertFalse(self.keyring.items)
        self.assertEqual([call.args[1] for call in client.connection.return_value.request.call_args_list],
                         ["/", "/api/v1/auth/login", "/api/v1/auth/logout", "/"])

    def test_large_secret_is_rejected_before_the_keyring_tool_can_truncate_it(self):
        self.login()
        device = self.store.load().device
        before = len(self.keyring.commands)
        with self.assertRaisesRegex(KeyringError, "exceeds"):
            self.store.save(device, "a" * 8192)
        self.assertEqual(len(self.keyring.commands), before)
        self.assertEqual(self.store.load().token, TOKEN)

    def test_restore_marks_keyring_error_retryable_until_keyring_unlocks(self):
        self.login(True)
        events = []
        client = self.client(response({"stations": [{"stationId": "1", "name": "Fixture"}]}))
        bridge = PlaybackBridge(client, lambda kind, data: events.append((kind, data)))
        with patch("native_pandora_rest_session.sleep"), \
             patch("native_pandora_rest_session.monotonic", side_effect=[0, 10]), \
             patch.object(self.store, "load", side_effect=KeyringError("locked")):
            bridge.command("restore", None)
        self.assertIsNone(client.session)
        self.assertTrue(client.restore_retryable)
        self.assertTrue(events[-2][1]["restoreRetryable"])
        self.assertFalse(events[-2][1]["connected"])
        bridge.command("restore", None)
        self.assertEqual(client.session, TOKEN)
        self.assertFalse(client.restore_retryable)
        self.assertFalse(events[-2][1]["restoreRetryable"])
        self.assertEqual(bridge.stations, {"ST:1": "Fixture"})

    def test_remembered_sign_in_retries_a_busy_store_without_repeat_auth(self):
        client = self.client(login())
        save = self.store.save
        saved_calls = []

        def transient_save(*args, **kwargs):
            saved_calls.append(None)
            if len(saved_calls) == 1:
                raise KeyringError("busy")
            save(*args, **kwargs)

        with patch("native_pandora_rest_session.sleep") as sleep, \
             patch.object(self.store, "save", side_effect=transient_save):
            client.login(EMAIL, PASSWORD, keep_signed_in=True)
        sleep.assert_called_once_with(0.5)
        self.assertEqual(len(saved_calls), 2)
        self.assertTrue(client.saved_session)
        self.assertTrue(client.keep_signed_in)
        self.assertEqual(client.connection.return_value.request.call_count, 2)
        restored = self.client()
        self.assertTrue(restored.restore())
        self.assertTrue(restored.keep_signed_in)

    def test_store_denial_does_not_repeat_authorization(self):
        client = self.client(login())
        with patch("native_pandora_rest_session.sleep") as sleep, \
             patch.object(self.store, "save", side_effect=KeyringAccessDenied()) as saved:
            client.login(EMAIL, PASSWORD, keep_signed_in=True)
        sleep.assert_not_called()
        saved.assert_called_once()
        self.assertTrue(client.session)
        self.assertFalse(client.saved_session)
        self.assertFalse(client.keep_signed_in)

    def test_expired_session_holds_during_lock_and_renews_after_unlock(self):
        self.login(True)
        expired = {"errorString": "AUTH_TOKEN_EXPIRED"}
        client = self.client(response(expired, 401), response(expired, 401), response(expired, 401),
                             head(), response({"authToken": "renewed"}),
                             response({"stations": [{"stationId": "1", "name": "Recovered"}]}))
        self.assertTrue(client.restore())
        with patch("native_pandora_rest_session.monotonic", return_value=100) as clock:
            with patch.object(self.store, "load", side_effect=KeyringError("temporarily locked")) as locked:
                with self.assertRaisesRegex(ConnectionUnavailable, "secure storage"):
                    client.stations()
                with self.assertRaises(ConnectionUnavailable):
                    client.stations()
                locked.assert_called_once()
            self.assertEqual(client.session, TOKEN)
            self.assertTrue(client.keep_signed_in)
            self.assertEqual(self.store.load().token, TOKEN)
            clock.return_value = 106
            self.assertEqual(dict(client.stations()), {"ST:1": "Recovered"})
        self.assertEqual(client.session, "renewed")
        self.assertEqual(self.store.load().token, "renewed")
        calls = [c.args[1] for c in client.connection.return_value.request.call_args_list]
        self.assertEqual(calls.count("/api/v1/auth/login"), 1)

    def test_restore_survives_offline_network_and_recovers_stations(self):
        self.login(True)
        events = []
        client = self.client(OSError("offline"), response({"errorString": "AUTH_TOKEN_EXPIRED"}, 401),
                             head(), response({"authToken": "renewed"}),
                             response({"stations": [{"stationId": "1", "name": "Online"}]}))
        bridge = PlaybackBridge(client, lambda kind, data: events.append((kind, data)))
        bridge.command("restore", None)
        self.assertEqual(client.session, TOKEN)
        self.assertEqual(bridge.stations, {})
        self.assertTrue(events[-2][1]["connected"])
        self.assertTrue(events[-2][1]["stationsPending"])
        self.assertIsNotNone(self.store.load())
        bridge.command("refresh-stations", None)
        self.assertEqual(client.session, "renewed")
        self.assertEqual(bridge.stations, {"ST:1": "Online"})
        self.assertFalse(events[-1][1]["stationsPending"])

    def test_concurrent_device_renewal_adopts_newer_token_instead_of_logging_out(self):
        self.login(True)
        client = self.client(response({"errorString": "AUTH_TOKEN_EXPIRED"}, 401),
                             head(), response({"authToken": "mine"}),
                             response({"stations": [{"stationId": "1", "name": "Kept"}]}))
        self.assertTrue(client.restore())
        original_load = self.store.load
        saved = original_load()
        loads = [saved, type(saved)(saved.device, "from-other-process", saved.login)]
        with patch.object(self.store, "load", side_effect=loads), \
             patch.object(self.store, "save") as save_mock:
            result = client.stations()
        self.assertEqual(result, [("ST:1", "Kept")])
        self.assertEqual(client.session, "from-other-process")
        save_mock.assert_not_called()
        self.assertEqual(client.connection.return_value.request.call_args.kwargs["headers"]["X-AuthToken"],
                         "from-other-process")
