"""WSGI sign-in endpoints for an approved Micro-Pandora application."""

from functools import lru_cache
from http import HTTPStatus
from http.client import HTTPException
import json
import os
from pathlib import Path
import sys
from urllib.parse import urlencode

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from native_pandora import (CLIENT_ID, DEVICE_URL, FORM_HEADERS, REVOKE_URL, TOKEN, TOKEN_URL,
                            PandoraError, basic_auth, pairing_details, post, token_details)


MAX_REQUEST = 17 * 1024


def reply(start_response, status, payload, extra_headers=()):
    body = json.dumps(payload, separators=(",", ":")).encode()
    start_response(f"{status} {HTTPStatus(status).phrase}", [
        ("Content-Type", "application/json; charset=utf-8"), ("Content-Length", str(len(body))),
        ("Cache-Control", "no-store"), ("Referrer-Policy", "no-referrer"), *extra_headers,
    ])
    return [body]


def read_body(environ):
    length = environ.get("CONTENT_LENGTH", "")
    if not length or len(length) > 6 or not length.isascii() or not length.isdigit():
        return None
    size = int(length)
    if not 0 < size <= MAX_REQUEST:
        return None
    content_type = environ.get("CONTENT_TYPE", "").split(";", 1)[0].strip().lower()
    if content_type != "application/json":
        return None
    try:
        raw = environ["wsgi.input"].read(size)
        body = json.loads(raw) if len(raw) == size else None
    except (OSError, ValueError, RecursionError):
        return None
    return body if isinstance(body, dict) else None


def create_application(client_id, client_secret, *, request=post):
    if (not isinstance(client_id, str) or not CLIENT_ID.fullmatch(client_id)
            or not isinstance(client_secret, str) or not 0 < len(client_secret) <= 4096):
        raise ValueError("Configure an approved Pandora application ID and secret.")
    headers = {**FORM_HEADERS, "Authorization": basic_auth(client_id, client_secret)}

    def application(environ, start_response):
        path = environ.get("PATH_INFO")
        method = environ.get("REQUEST_METHOD")
        if path == "/healthz":
            if method != "GET":
                return reply(start_response, 405, {"error": "method_not_allowed"}, (("Allow", "GET"),))
            return reply(start_response, 200, {"status": "ready"})
        if path not in ("/v1/device", "/v1/refresh", "/v1/revoke"):
            return reply(start_response, 404, {"error": "not_found"})
        if method != "POST":
            return reply(start_response, 405, {"error": "method_not_allowed"}, (("Allow", "POST"),))
        body = read_body(environ) if not environ.get("QUERY_STRING") else None
        if body is None:
            return reply(start_response, 400, {"error": "invalid_request"})

        try:
            if path == "/v1/device":
                if body:
                    return reply(start_response, 400, {"error": "invalid_request"})
                status, upstream = request(DEVICE_URL, b"scope=webapi", headers)
                if status != 200:
                    return reply(start_response, 503, {"error": "pairing_unavailable"})
                url, complete_url, code, device_code, lifetime, interval = pairing_details(upstream)
                return reply(start_response, 200, {
                    "client_id": client_id, "verification_uri": url, "user_code": code,
                    "device_code": device_code, "expires_in": lifetime, "interval": interval,
                    **({"verification_uri_complete": complete_url} if complete_url else {}),
                })

            refresh = body.get("refresh_token")
            if set(body) != {"refresh_token"} or not isinstance(refresh, str) or not TOKEN.fullmatch(refresh):
                return reply(start_response, 400, {"error": "invalid_request"})
            if path == "/v1/revoke":
                status, _ = request(REVOKE_URL, urlencode({"token": refresh}).encode(), headers)
                if status == 200:
                    return reply(start_response, 200, {"signed_out": True})
                return reply(start_response, 503, {"error": "sign_out_unavailable"})
            payload = urlencode({"grant_type": "refresh_token", "refresh_token": refresh}).encode()
            status, upstream = request(TOKEN_URL, payload, headers)
            if status in (400, 401, 403):
                return reply(start_response, 401, {"error": "renewal_declined"})
            if status != 200:
                return reply(start_response, 503, {"error": "renewal_unavailable"})
            access, renewed, lifetime = token_details(upstream, previous_refresh=refresh)
            return reply(start_response, 200, {"access_token": access, "refresh_token": renewed,
                                               "expires_in": lifetime, "token_type": "Bearer"})
        except (PandoraError, OSError, ValueError, HTTPException, RecursionError):
            return reply(start_response, 502, {"error": "pandora_unavailable"})

    return application


@lru_cache(maxsize=1)
def configured_application():
    return create_application(os.environ.get("MICRO_PANDORA_APP_ID", ""),
                              os.environ.get("MICRO_PANDORA_APP_SECRET", ""))


def application(environ, start_response):
    try:
        app = configured_application()
    except ValueError:
        return reply(start_response, 503, {"error": "sign_in_unavailable"})
    return app(environ, start_response)
