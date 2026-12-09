import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import parse_qs, urlsplit

from test_native_pandora import ROOT, device_response, native, token_response

sys.path.insert(0, str(ROOT))
from server.pandora_sign_in import MAX_REQUEST, application, configured_application, create_application
from native_pandora_session import KeyringError, KeyringSessionStore


ORIGIN = "https://sign-in.example.invalid"


def call_app(app, path, data, *, method="POST", query="", content_type="application/json", length=None):
    response = Mock()
    body = b"".join(app({
        "PATH_INFO": path, "REQUEST_METHOD": method, "QUERY_STRING": query,
        "CONTENT_TYPE": content_type, "CONTENT_LENGTH": str(len(data) if length is None else length),
        "wsgi.input": io.BytesIO(data),
    }, response))
    status, headers = response.call_args.args
    return int(status.split()[0]), json.loads(body), dict(headers)


class SignInServiceTests(unittest.TestCase):
    def test_health_checks_local_configuration_without_contacting_pandora(self):
        upstream = Mock()
        with patch.dict(os.environ, {"MICRO_PANDORA_APP_ID": "", "MICRO_PANDORA_APP_SECRET": ""}):
            configured_application.cache_clear()
            with self.assertRaises(ValueError):
                configured_application()
            status, body, _ = call_app(application, "/healthz", b"", method="GET")
            self.assertEqual((status, body), (503, {"error": "sign_in_unavailable"}))

        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        status, body, headers = call_app(app, "/healthz", b"", method="GET")
        self.assertEqual((status, body), (200, {"status": "ready"}))
        self.assertEqual(headers["Cache-Control"], "no-store")
        status, _, headers = call_app(app, "/healthz", b"{}")
        self.assertEqual((status, headers["Allow"]), (405, "GET"))
        upstream.assert_not_called()

    def test_client_pairs_and_refreshes_with_application_secret_only_at_the_service(self):
        rotated = token_response("updated.access", "updated.refresh")
        rotated["authToken"] = rotated.pop("access_token")
        complete_url = "https://www.pandora.com/activate?code=TEST1234"
        upstream = Mock(side_effect=[
            (200, {**device_response(), "verification_uri_complete": complete_url,
                   "provider_private": "fixture upstream detail"}),
            (200, rotated),
        ])
        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        direct = Mock(side_effect=[(400, {"error": "authorization_pending"}), (200, token_response()),
                                   (200, {"data": {"collection": {"items": []}}})])
        from_client = []

        def request(url, data, headers):
            from_client.append((url, data, headers))
            if url.startswith(ORIGIN + "/"):
                status, payload, response_headers = call_app(app, urlsplit(url).path, data)
                self.assertEqual(response_headers["Cache-Control"], "no-store")
                self.assertNotIn("provider_private", payload)
                return status, payload
            return direct(url, data, headers)

        clock = Mock(return_value=0)
        client = native.Pandora(request=request, clock=clock, sign_in_url=ORIGIN + "/")
        show = Mock()
        client.pair(None, show, sleep=Mock())
        show.assert_called_once_with(complete_url, "TEST1234")
        self.assertIsNone(client.refresh_auth)
        clock.return_value = 51
        self.assertEqual(client.stations(), [])
        self.assertEqual(client.refresh_token, "updated.refresh")
        self.assertEqual([url for url, _, _ in from_client],
                         [ORIGIN + "/v1/device", native.TOKEN_URL, native.TOKEN_URL,
                          ORIGIN + "/v1/refresh", native.GRAPHQL_URL])
        for request_args in direct.call_args_list[:2]:
            _, data, headers = request_args.args
            self.assertEqual(parse_qs(data.decode())["client_id"], ["owned-app"])
            self.assertNotIn("Authorization", headers)
        self.assertEqual(direct.call_args.args[2]["Authorization"], "Bearer updated.access")
        self.assertNotIn("fixture-server-secret", repr(from_client))
        self.assertNotIn("Basic ", repr(from_client))
        self.assertEqual([entry.args[0] for entry in upstream.call_args_list], [native.DEVICE_URL, native.TOKEN_URL])
        for entry in upstream.call_args_list:
            self.assertEqual(entry.args[2]["Authorization"], native.basic_auth("owned-app", "fixture-server-secret"))

    def test_untrusted_complete_link_falls_back_to_the_manual_activation_link(self):
        expected = device_response()
        for complete_url in ("http://pdora.co/activate", "https://www.pandora.com@example.invalid/activate",
                             "https://www.pandora.com.example.invalid/activate"):
            with self.subTest(url=complete_url):
                upstream = Mock(return_value=(200, {**expected, "verification_uri_complete": complete_url}))
                app = create_application("owned-app", "fixture-server-secret", request=upstream)
                status, payload, _ = call_app(app, "/v1/device", b"{}")
                self.assertEqual(status, 200)
                self.assertEqual(payload, {**expected, "client_id": "owned-app"})

    def test_untrusted_requests_cannot_select_an_upstream_host_or_grant(self):
        upstream = Mock()
        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        scenarios = [
            ("/v1/other", b"{}", {}, 404),
            ("/v1/device", b"{}", {"method": "GET"}, 405),
            ("/v1/device", b"{}", {"query": "scope=other"}, 400),
            ("/v1/device", b'{"url":"https://invalid.example/"}', {}, 400),
            ("/v1/refresh", b'{"refresh_token":"wrong token"}', {}, 400),
            ("/v1/refresh", b'{"refresh_token":"valid.token","grant_type":"device_code"}', {}, 400),
            ("/v1/device", b"{}", {"length": MAX_REQUEST + 1}, 400),
            ("/v1/device", b"[]", {}, 400),
            ("/v1/device", b"{}", {"content_type": "text/plain"}, 400),
        ]
        for path, body, options, expected in scenarios:
            with self.subTest(path=path, options=options, body=body):
                self.assertEqual(call_app(app, path, body, **options)[0], expected)
        upstream.assert_not_called()

    def test_gateway_requires_https_and_reports_renewal_denial_without_upstream_details(self):
        for url in ("http://sign-in.example.invalid", ORIGIN + "/v1/device", "https://x@y.example.invalid"):
            with self.subTest(url=url), self.assertRaises(native.PandoraError):
                native.Pandora(sign_in_url=url)
        self.assertEqual(native.Pandora(sign_in_url="https://SIGN-IN.example.invalid:443/").sign_in_url, ORIGIN)
        upstream = Mock(return_value=(403, {"message": "fixture confidential detail"}))
        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        code, body, _ = call_app(app, "/v1/refresh", b'{"refresh_token":"denied.token"}')
        self.assertEqual((code, body), (401, {"error": "renewal_declined"}))

    def test_sign_out_reaches_only_pandoras_revocation_endpoint(self):
        upstream = Mock(return_value=(200, {}))
        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        status, body, _ = call_app(app, "/v1/revoke", b'{"refresh_token":"fixture.refresh"}')
        self.assertEqual((status, body), (200, {"signed_out": True}))
        upstream.assert_called_once_with(native.REVOKE_URL, b"token=fixture.refresh", {
            **native.FORM_HEADERS, "Authorization": native.basic_auth("owned-app", "fixture-server-secret"),
        })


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
        client.sign_out()
        self.assertIsNone(client.session)
        self.assertIn("could not remove", client.session_notice)
        client.request.assert_called_once_with(ORIGIN + "/v1/revoke", b'{"refresh_token": "demo.refresh"}', native.JSON_HEADERS)
