"""Offline fixtures for direct Pandora sign-in. No real keyring or network."""

from contextlib import nullcontext
from email.message import Message
import io
import json
from pathlib import Path
from ssl import SSLCertVerificationError
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from native_pandora import MAX_JSON, ConnectionUnavailable, PandoraError
from native_pandora_rest_session import KEYRING_SCOPE, RestSession
from native_pandora_session import KeyringAccessDenied, KeyringError, KeyringSessionStore, Login, SavedSession


STATIONS = "/v1/station/getStations"
EMAIL, PASSWORD = "listener@example.invalid", "test-only password"
TOKEN = "example.session="


def response(body=b"", status=200, *cookies):
    reply = io.BytesIO(body if isinstance(body, bytes) else json.dumps(body).encode())
    reply.status = status
    reply.headers = Message()
    for cookie in cookies:
        reply.headers.add_header("Set-Cookie", cookie)
    return reply


def head():
    return response(b"", 200, "other=ignored", "csrftoken=example.csrf; Secure; Path=/")


def login():
    return response({"authToken": TOKEN, "username": EMAIL, "listenerToken": "ignore"})


class RestSessionTests(unittest.TestCase):
    def setUp(self):
        self.connection = Mock()
        self.http = self.connection.return_value
        self.store = Mock()
        self.store.transaction.side_effect = nullcontext
        self.client = RestSession(connection=self.connection, session_store=self.store)

    def reply(self, *responses):
        self.http.getresponse.side_effect = responses

    def test_early_desktop_read_is_consumed_once_and_waits_for_restore(self):
        from threading import Event
        began, proceed = Event(), Event()

        def lookup():
            began.set()
            self.assertTrue(proceed.wait(5))
            return SavedSession("device", TOKEN)

        self.store.load.side_effect = lookup
        self.client.prefetch_restore()
        self.client.prefetch_restore()
        self.assertTrue(began.wait(3))
        self.assertIsNone(self.client.session)
        proceed.set()
        self.assertTrue(self.client.restore())
        self.assertEqual(self.client.session, TOKEN)
        self.store.load.assert_called_once_with()
        self.connection.assert_not_called()

    def test_denied_prefetch_is_not_repeated(self):
        self.store.load.side_effect = KeyringAccessDenied()
        self.client.prefetch_restore()
        self.assertFalse(self.client.restore())
        self.store.load.assert_called_once_with()
        self.assertFalse(self.client.restore_retryable)

    def test_only_explicit_login_sends_password_and_only_token_is_saved(self):
        self.reply(head(), login(), response({"stations": []}))
        self.client.login(EMAIL, PASSWORD)
        self.assertEqual(self.client.request(STATIONS, {"pageSize": 100}), {"stations": []})
        for call in self.connection.call_args_list:
            self.assertEqual(call.args, ("www.pandora.com",))
            self.assertEqual(call.kwargs, {"timeout": 8})
        start, auth, fetch = self.http.request.call_args_list
        self.assertEqual(start.args, ("HEAD", "/"))
        self.assertIsNone(start.kwargs["body"])
        self.assertEqual(set(start.kwargs["headers"]), {"User-Agent"})
        self.assertEqual(auth.args, ("POST", "/api/v1/auth/login"))
        self.assertEqual(json.loads(auth.kwargs["body"]), {
            "existingAuthToken": None, "keepLoggedIn": True, "username": EMAIL, "password": PASSWORD})
        self.assertEqual(fetch.args, ("POST", "/api" + STATIONS))
        self.assertEqual(json.loads(fetch.kwargs["body"]), {"pageSize": 100})
        self.assertNotIn("X-AuthToken", auth.kwargs["headers"])
        self.assertEqual(fetch.kwargs["headers"]["X-AuthToken"], TOKEN)
        for call in (auth, fetch):
            headers = call.kwargs["headers"]
            self.assertEqual(headers["Origin"], "https://www.pandora.com")
            self.assertEqual(headers["X-CsrfToken"], "example.csrf")
            self.assertEqual(headers["Cookie"], "csrftoken=example.csrf")
        self.assertNotIn(PASSWORD, repr(vars(self.client)))
        self.store.save.assert_called_once()
        device, token = self.store.save.call_args.args
        self.assertEqual(token, TOKEN)
        self.assertNotIn(EMAIL, device)
        self.assertTrue(self.client.saved_session)

    def test_no_keyring_or_failed_keyring_still_plays_for_this_session(self):
        with patch("native_pandora_rest_session.which", return_value=None):
            memory = RestSession(connection=self.connection)
        self.store.load.side_effect = self.store.save.side_effect = KeyringError("secret")
        self.enterContext(patch("native_pandora_rest_session.sleep"))
        for client in (memory, self.client):
            self.assertFalse(client.restore())
            self.reply(head(), login(), response({"stations": []}))
            client.login(EMAIL, PASSWORD, keep_signed_in=True)
            self.assertFalse(client.saved_session)
            self.assertFalse(client.keep_signed_in)
            self.assertNotIn(PASSWORD, repr(vars(client)))
            self.assertIn("this session", client.session_notice)
            self.assertEqual(client.request(STATIONS, {}), {"stations": []})

    def test_keychain_denial_never_repeats_an_interactive_request(self):
        self.store.load.side_effect = KeyringAccessDenied()
        with patch("native_pandora_rest_session.sleep") as sleep:
            self.assertFalse(self.client.restore())
            sleep.assert_not_called()
        self.store.load.assert_called_once()
        self.assertFalse(self.client.restore_retryable)
        self.assertIn("Keychain", self.client.session_notice)
        self.http.request.assert_not_called()

    def test_delayed_keyring_retries_only_fast_failures(self):
        with patch("native_pandora_rest_session.sleep") as sleep:
            self.store.load.side_effect = [KeyringError("busy"), SavedSession("device", TOKEN)]
            self.assertTrue(self.client.restore())
            sleep.assert_called_once_with(0.5)
            self.assertEqual(self.client.session, TOKEN)
            self.http.request.assert_not_called()
            sleep.reset_mock()
            other = RestSession(connection=self.connection, session_store=self.store)
            self.store.load.side_effect = KeyringError("locked")
            with patch("native_pandora_rest_session.monotonic", side_effect=[0, 10]):
                self.assertFalse(other.restore())
            sleep.assert_not_called()
            self.assertIn("keyring", other.session_notice)

    def test_restore_has_separate_scope_and_gets_fresh_cookie_without_password(self):
        with patch("native_pandora_rest_session.which", return_value="/usr/bin/secret-tool"):
            default = RestSession(connection=self.connection)
        self.assertIn(KEYRING_SCOPE, default.session_store.attributes)
        self.assertNotEqual(KEYRING_SCOPE, "https://www.pandora.com")
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.assertTrue(self.client.restore())
        self.http.request.assert_not_called()
        self.reply(head(), response({"stations": []}))
        self.client.request(STATIONS, {})
        self.assertEqual(self.http.request.call_args.kwargs["headers"]["X-AuthToken"], TOKEN)
        self.assertNotIn(EMAIL, str(self.http.request.call_args_list))
        self.assertNotIn(PASSWORD, str(self.http.request.call_args_list))

    def test_malformed_keyring_record_never_reaches_pandora(self):
        run = Mock()
        store = KeyringSessionStore(KEYRING_SCOPE, run=run)
        client = RestSession(connection=self.connection, session_store=store)
        with tempfile.TemporaryDirectory() as directory:
            store.path = Path(directory) / "lock"
            for raw in (b"not-json", b"[]", b"\xff", b"x" * 8192,
                        json.dumps({"device": "00000000-0000-0000-0000-000000000000",
                                    "refresh_token": TOKEN + "\r\nbad"}).encode()):
                run.return_value = Mock(returncode=0, stdout=raw)
                self.assertFalse(client.restore())
                self.assertIsNone(client.session)
                self.assertNotIn(TOKEN, client.session_notice)
        self.connection.assert_not_called()

    def test_login_uses_rotated_cookie_on_next_request(self):
        self.reply(head(), response({"authToken": TOKEN}, 200, 'csrftoken="new.token"; Secure',
                                    "unrelated=sensitive"), response({}))
        self.client.login(EMAIL, PASSWORD)
        self.client.request(STATIONS, {})
        headers = self.http.request.call_args.kwargs["headers"]
        self.assertEqual(headers["X-CsrfToken"], "new.token")
        self.assertEqual(headers["Cookie"], "csrftoken=new.token")

    def test_rejected_login_never_saves_a_token(self):
        self.reply(head(), response({"success": False, "authToken": TOKEN}))
        with self.assertRaises(PandoraError):
            self.client.login(EMAIL, PASSWORD, keep_signed_in=True)
        self.assertIsNone(self.client.session)
        self.store.save.assert_not_called()

    def test_account_errors_are_distinct_from_api_failures(self):
        for status, error, rejected in ((400, "INVALID_REQUEST", False), (403, "FORBIDDEN", False),
                                        (401, "", False), (400, "INVALID_CREDENTIALS", True),
                                        (401, "AUTH_INVALID_USERNAME_PASSWORD", True)):
            self.reply(head(), response({"errorString": error, "message": PASSWORD}, status))
            with self.assertRaises(PandoraError) as raised:
                self.client.login(EMAIL, PASSWORD)
            self.assertEqual("email and password" in str(raised.exception), rejected)
            self.assertNotIn(PASSWORD, str(raised.exception))

    def test_bad_responses_redirects_and_tls_failures_preserve_saved_session(self):
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.assertTrue(self.client.restore())
        self.reply(head(), SSLCertVerificationError("secret"), response({}, 307),
                   response({"errorCode": 1001}, 503), response({}, 429),
                   response({"errorCode": 0}, 403), response({"name": "\ud800"}),
                   response({"value": float("nan")}), response({"stations": []}))
        for _ in range(7):
            with self.assertRaises(PandoraError) as raised:
                self.client.request(STATIONS, {})
            self.assertNotIn("secret", str(raised.exception))
            self.assertTrue(self.client.saved_session)
        self.assertEqual(self.client.request(STATIONS, {}), {"stations": []})
        self.store.clear.assert_not_called()

    def test_expiry_clears_only_current_token_and_connectivity_errors_keep_it(self):
        for expired in ([response(b"not JSON", 401), head(), response({}, 401)],
                        [response({"errorCode": 1001}, 400)]):
            self.store.load.return_value = SavedSession("device", TOKEN)
            self.assertTrue(self.client.restore())
            self.reply(head(), OSError("secret"), *expired)
            with self.assertRaisesRegex(PandoraError, "connect"):
                self.client.request(STATIONS, {})
            self.assertTrue(self.client.saved_session)
            with self.assertRaisesRegex(PandoraError, "expired"):
                self.client.request(STATIONS, {})
            self.store.clear.assert_called_once_with(expect_saved=True)
            self.store.clear.reset_mock()
            self.assertIsNone(self.client.session)
            self.assertFalse(self.client.saved_session)

    def test_ambiguous_401_rechecks_with_new_cookie_and_preserves_token_on_outage(self):
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.assertTrue(self.client.restore())
        self.reply(head(), response({}, 401), response(b"", 200, "csrftoken=fresh"), response({"stations": []}),
                   response({}, 401), OSError("secret"))
        self.assertEqual(self.client.request(STATIONS, {}), {"stations": []})
        headers = self.http.request.call_args.kwargs["headers"]
        self.assertEqual(headers["Cookie"], "csrftoken=fresh")
        self.assertEqual(headers["X-AuthToken"], TOKEN)
        with self.assertRaisesRegex(PandoraError, "connect"):
            self.client.request(STATIONS, {})
        self.store.clear.assert_not_called()
        self.assertTrue(self.client.saved_session)
        self.assertNotIn("/auth/login", repr(self.http.request.call_args_list))

    def test_sign_out_includes_remote_logout_but_protects_newer_session(self):
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.client.restore()
        self.reply(head(), response())
        self.assertFalse(self.client.sign_out())
        self.assertEqual(self.http.request.call_args.args, ("POST", "/api/v1/auth/logout"))
        self.store.clear.assert_called_once_with(expect_saved=True)
        self.assertIsNone(self.client.session)
        self.client.restore()
        self.store.load.return_value = SavedSession("newer-device", TOKEN)
        self.assertTrue(self.client.sign_out())
        self.store.clear.assert_called_once()
        self.assertEqual(self.http.request.call_count, 2)
        self.assertIsNone(self.client.session)

    def test_sign_out_forgets_session_even_if_keyring_and_network_fail(self):
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.client.restore()
        self.store.clear.side_effect = KeyringError("secret")
        self.reply(head(), OSError("secret"))
        self.assertFalse(self.client.sign_out())
        self.assertIsNone(self.client.session)
        self.assertFalse(self.client.saved_session)
        self.assertIn("keyring", self.client.session_notice)
        self.assertIn("remote sign-out", self.client.session_notice)
        self.assertNotIn("secret", self.client.session_notice)

    def test_redirects_fail_closed_and_invalid_responses_reveal_no_credentials(self):
        for bad in (response({}, 302), response({"authToken": "bad\nheader"}),
                    response({"message": PASSWORD}, 400), response(b"x" * (MAX_JSON + 1)),
                    response(b"unreadable"), response([]), OSError(PASSWORD)):
            self.reply(head(), bad)
            with self.assertRaises(PandoraError) as raised:
                self.client.login(EMAIL, PASSWORD)
            self.assertNotIn(PASSWORD, str(raised.exception))
            self.assertEqual(self.http.request.call_count, 2)
            self.http.request.reset_mock()
            self.assertIsNone(self.client.session)
        self.store.save.assert_not_called()

    def test_connection_check_never_logs_in_or_touches_keyring(self):
        self.reply(head(), response(status=403))
        self.client.check_connection()
        self.assertIsNone(self.client.session)
        self.assertIsNone(self.client._csrf)
        with self.assertRaisesRegex(PandoraError, "HTTP 403"):
            self.client.check_connection()
        for call in self.http.request.call_args_list:
            self.assertEqual(call.args, ("HEAD", "/"))
            self.assertIsNone(call.kwargs["body"])
            self.assertEqual(set(call.kwargs["headers"]), {"User-Agent"})
        self.assertFalse(self.store.mock_calls)

    def test_public_get_when_head_is_unsupported_or_omits_cookie(self):
        for status in (200, 405, 501):
            client = RestSession(connection=self.connection, session_store=None)
            self.reply(response(status=status), head(), login())
            client.login(EMAIL, PASSWORD)
            calls = self.http.request.call_args_list
            self.assertEqual([call.args for call in calls],
                             [("HEAD", "/"), ("GET", "/"), ("POST", "/api/v1/auth/login")])
            for call in calls[:2]:
                self.assertIsNone(call.kwargs["body"])
                self.assertFalse({"Cookie", "X-AuthToken", "Authorization"} & call.kwargs["headers"].keys())
            self.assertEqual(calls[2].kwargs["headers"]["X-CsrfToken"], "example.csrf")
            self.assertEqual(client.session, TOKEN)
            self.http.request.reset_mock()

    def test_interrupted_renewal_handshake_preserves_login_and_retry_cooldown(self):
        saved = SavedSession("device", TOKEN, Login(EMAIL, PASSWORD))
        self.store.load.return_value = saved
        self.assertTrue(self.client.restore())
        expired = {"errorString": "AUTH_TOKEN_EXPIRED"}
        self.reply(head(), response(expired, 401), TimeoutError("offline"))
        with patch("native_pandora_rest_session.monotonic", return_value=100):
            with self.assertRaisesRegex(ConnectionUnavailable, "password was not sent"):
                self.client.request(STATIONS, {})
            with self.assertRaisesRegex(ConnectionUnavailable, "Wait a minute"):
                self.client._renew()
        self.assertEqual(self.client.session, TOKEN)
        self.store.save.assert_not_called()
        self.store.clear.assert_not_called()
        self.assertEqual([c.args for c in self.http.request.call_args_list],
                         [("HEAD", "/"), ("POST", "/api" + STATIONS), ("HEAD", "/")])

        self.reply(head(), response(expired, 401), head(), response({"authToken": "renewed"}),
                   response({"stations": []}))
        with patch("native_pandora_rest_session.monotonic", return_value=161):
            self.assertEqual(self.client.request(STATIONS, {}), {"stations": []})
        self.assertEqual(self.client.session, "renewed")
        self.store.save.assert_called_once_with("device", "renewed", login=saved.login)

    def test_no_credentials_sent_when_cookie_is_missing_or_invalid(self):
        for replies in [(response(b"", 302),), (response(b"", 403),), (response(), response()),
                        (response(), response(b"", 200, "csrftoken=x\r\nbad")),
                        (response(), response(b"", 302)), (OSError("private"),)]:
            self.reply(*replies)
            with self.assertRaisesRegex(PandoraError, "password was not sent"):
                self.client.login(EMAIL, PASSWORD)
            self.assertEqual(len(replies), self.http.request.call_count)
            for call in self.http.request.call_args_list:
                self.assertIn(call.args, (("HEAD", "/"), ("GET", "/")))
                self.assertIsNone(call.kwargs["body"])
                self.assertNotIn(PASSWORD, str(call))
            self.http.request.reset_mock()

    def test_verification_is_not_reported_as_bad_password_or_retried(self):
        for status, detail in [(403, {"errorCode": 1215}), (401, {"errorString": "s2s_high_score"}),
                               (200, {"blockScript": "https://example.invalid/" + PASSWORD})]:
            self.reply(head(), response({**detail, "message": PASSWORD}, status))
            with self.assertRaisesRegex(PandoraError, "extra verification") as failure:
                self.client.login(EMAIL, PASSWORD)
            self.assertNotIn(PASSWORD, str(failure.exception))
            self.assertEqual(self.http.request.call_count, 2)
            self.http.request.reset_mock()
            self.assertIsNone(self.client.session)
        self.store.save.assert_not_called()

    def test_ambiguous_denial_has_safe_status_without_blame_or_retries(self):
        for status in (400, 401, 403, 404, 410):
            self.reply(head(), response(PASSWORD.encode(), status))
            with self.assertRaisesRegex(PandoraError, f"HTTP {status}") as failure:
                self.client.login(EMAIL, PASSWORD)
            self.assertNotIn("password", str(failure.exception))
            self.assertEqual(self.http.request.call_count, 2)
            self.http.request.reset_mock()
        self.store.save.assert_not_called()

    def test_rejects_external_paths_and_login_through_generic_request(self):
        self.store.load.return_value = SavedSession("device", TOKEN)
        self.client.restore()
        for endpoint in ("https://example.invalid/", "//example.invalid", "/v1/auth/login",
                         "/v1/AUTH/login", "/v1/../login", "/v1/station/getStations?email=person"):
            with self.assertRaises(PandoraError):
                self.client.request(endpoint, {})
        with self.assertRaises(PandoraError):
            self.client.request(STATIONS, {"password": PASSWORD})
        self.http.request.assert_not_called()
