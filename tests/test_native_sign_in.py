import io
import json
import sys
import unittest
from unittest.mock import Mock
from urllib.parse import parse_qs, urlsplit

from test_native_pandora import ROOT, device_response, native, token_response

sys.path.insert(0, str(ROOT))
from server.pandora_sign_in import MAX_REQUEST, create_application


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
    def test_client_pairs_and_refreshes_with_application_secret_only_at_the_service(self):
        rotated = token_response("updated.access", "updated.refresh")
        rotated["authToken"] = rotated.pop("access_token")
        upstream = Mock(side_effect=[
            (200, {**device_response(), "provider_private": "fixture upstream detail"}), (200, rotated),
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
        show.assert_called_once_with("https://www.pandora.com/activate", "TEST1234")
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
        upstream = Mock(return_value=(403, {"message": "fixture confidential detail"}))
        app = create_application("owned-app", "fixture-server-secret", request=upstream)
        code, body, _ = call_app(app, "/v1/refresh", b'{"refresh_token":"denied.token"}')
        self.assertEqual((code, body), (401, {"error": "renewal_declined"}))
