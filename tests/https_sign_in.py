"""Exercise the native OAuth client through the container's HTTPS ingress."""

from contextlib import nullcontext
import os
import sys
from urllib.parse import parse_qs

from server.pandora_sign_in import create_application
import native_pandora as pandora
from native_pandora_session import SavedSession


APP_ID = "fixture-app"
CODE = "TEST1234"
ACTIVATION = "https://www.pandora.com/activate"
VERIFICATION = f"{ACTIVATION}?code={CODE}"
STATION = "ST:0:123"


def tokens(prefix):
    return {
        "token_type": "Bearer",
        "access_token": f"{prefix}.access",
        "refresh_token": f"{prefix}.refresh",
        "expires_in": 60,
    }


def fixture_application():
    secret = os.environ["MICRO_PANDORA_APP_SECRET"]

    def simulated_pandora(url, data, headers):
        assert headers["Authorization"] == pandora.basic_auth(APP_ID, secret)
        values = parse_qs(data.decode())
        if url == pandora.DEVICE_URL:
            assert values == {"scope": ["webapi"]}
            return 200, {"verification_uri": ACTIVATION, "verification_uri_complete": VERIFICATION,
                         "user_code": CODE, "device_code": "fixture-device", "expires_in": 60, "interval": 5}
        if url == pandora.TOKEN_URL:
            assert values == {"grant_type": ["refresh_token"], "refresh_token": ["paired.refresh"]}
            return 200, tokens("restored")
        assert url == pandora.REVOKE_URL
        assert values == {"token": ["restored.refresh"]}
        return 200, {}

    return create_application(APP_ID, secret, request=simulated_pandora)


class FixtureKeyring:
    session = None
    transaction = staticmethod(nullcontext)

    def load(self):
        return self.session

    def save(self, device, refresh_token):
        self.session = SavedSession(device, refresh_token)

    def clear(self, *, expect_saved):
        assert expect_saved and self.session is not None
        self.session = None


def verify_https_sign_in(host, certificate):
    assert "MICRO_PANDORA_APP_SECRET" not in os.environ
    os.environ["SSL_CERT_FILE"] = certificate
    os.environ["NO_PROXY"] = host
    origin = f"https://{host}"
    gateway_calls = []
    keyring = FixtureKeyring()

    def client_request(url, data, headers):
        if url.startswith(f"{origin}/"):
            assert "Authorization" not in headers
            gateway_calls.append(url.removeprefix(origin))
            return pandora.post(url, data, headers)
        if url == pandora.TOKEN_URL:
            assert "Authorization" not in headers
            assert parse_qs(data.decode()) == {"grant_type": [pandora.DEVICE_GRANT],
                                              "device_code": ["fixture-device"], "client_id": [APP_ID]}
            return 200, tokens("paired")
        assert url == pandora.GRAPHQL_URL
        assert headers["Authorization"] == "Bearer restored.access"
        return 200, {"data": {"collection": {"items": [{"id": STATION, "name": "Fixture radio"}]}}}

    def client():
        return pandora.Pandora(sign_in_url=origin, request=client_request, session_store=keyring)

    original = client()
    pairing = []
    original.pair(None, lambda url, code: pairing.append((url, code)), sleep=lambda _delay: None)
    assert pairing == [(VERIFICATION, CODE)]
    assert keyring.session == SavedSession(original.device, "paired.refresh")

    restarted = client()
    assert restarted.restore() and restarted.device == original.device
    assert keyring.session == SavedSession(original.device, "restored.refresh")
    assert restarted.stations() == [(STATION, "Fixture radio")]
    restarted.sign_out()
    assert keyring.session is None and restarted.session is None and restarted.session_notice == ""
    assert gateway_calls == ["/v1/device", "/v1/refresh", "/v1/revoke"]
    print("Native Pandora client paired, restored, listed stations, and signed out.")


if __name__ == "__main__":
    verify_https_sign_in(*sys.argv[1:])
