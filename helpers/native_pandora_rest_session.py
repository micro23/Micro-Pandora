"""Direct Pandora listener sessions using only the Python standard library."""

from contextlib import closing
from http.client import HTTPException, HTTPSConnection
import json
import re
from shutil import which
from ssl import SSLCertVerificationError
from uuid import uuid4

from native_pandora import MAX_JSON, PandoraError
from native_pandora_session import KeyringError, KeyringSessionStore, TOKEN


HOST = "www.pandora.com"
KEYRING_SCOPE = "https://www.pandora.com/api/v1/auth/login"
LOGIN = "/v1/auth/login"
LOGOUT = "/v1/auth/logout"
DEFAULT_STORE = object()
CLIENT = {"User-Agent": "Micro-Pandora (https://github.com/micro23/Micro-Pandora)"}
REJECTED = ("AUTH_INVALID_USERNAME_PASSWORD", "INVALID_CREDENTIALS", "INVALID_PASSWORD", "INVALID_LOGIN")
ENDPOINT = re.compile(r"/v[0-9]+/(?!auth/)[a-z0-9]+/[a-z0-9]+", re.ASCII | re.I)


class SourceUnavailable(PandoraError):
    """This API deployment does not offer playback/source."""


class RestSession:
    def __init__(self, *, session_store=DEFAULT_STORE, connection=HTTPSConnection):
        if session_store is DEFAULT_STORE:
            session_store = KeyringSessionStore(KEYRING_SCOPE) if which("secret-tool") else None
        self.session_store = session_store
        self.connection = connection
        self.session = self._device = self._csrf = None
        self.saved_session = False
        self.session_notice = ""

    def _update_cookie(self, headers):
        # The server can rotate the CSRF cookie after login. No other cookie
        # belongs in the next request, even when multiple headers are present.
        for cookie in headers.get_all("Set-Cookie", []):
            name, _, value = cookie.partition(";")[0].strip().partition("=")
            if name == "csrftoken":
                if len(value) >= 2 and value[0] == value[-1] == '"':
                    value = value[1:-1]
                self._csrf = value if TOKEN.fullmatch(value) else None

    def _exchange(self, method, path, *, data=None, headers=None):
        # HTTPSConnection verifies certificates and hostnames by default and
        # never follows redirects. No proxy, URL or host comes from a response.
        try:
            with closing(self.connection(HOST, timeout=8)) as conn:
                conn.request(method, path, body=data, headers={**CLIENT, **(headers or {})})
                with conn.getresponse() as response:
                    status = response.status
                    if 300 <= status < 400:
                        raise PandoraError("Pandora redirected the request. Try again later.")
                    if status == 429:
                        raise PandoraError("Pandora is busy. Wait a moment and try again.")
                    if method == "HEAD" and status in (405, 501):
                        return status, {}
                    if status >= 500:
                        raise PandoraError("Pandora is temporarily unavailable. Try again later.")
                    if status == 200:
                        self._update_cookie(response.headers)
                    if method in ("HEAD", "GET"):
                        # The public page is useful only for its response headers.
                        # Never download, execute or parse the page itself.
                        if status != 200:
                            raise PandoraError(f"Pandora declined the connection check (HTTP {status}).")
                        return status, {}
                    raw = response.read(MAX_JSON + 1)
        except SSLCertVerificationError:
            raise PandoraError("The secure connection to Pandora could not be verified.") from None
        except (OSError, HTTPException, ValueError):
            raise PandoraError("Could not connect to Pandora. Check the connection and try again.") from None
        if len(raw) > MAX_JSON:
            raise PandoraError("Pandora’s response exceeded the size limit.")
        if not raw:
            return status, {}
        try:
            reply = json.loads(raw.decode("utf-8"))
            # Reject unpaired surrogate escapes and non-finite values before
            # they can reach the player or its JSON bridge.
            json.dumps(reply, ensure_ascii=False, allow_nan=False).encode()
        except (ValueError, RecursionError):
            if status in (400, 401, 403):
                return status, {}
            raise PandoraError(f"Pandora returned an unreadable response (HTTP {status}).") from None
        if not isinstance(reply, dict):
            if status in (400, 401, 403):
                return status, {}
            raise PandoraError("Pandora returned an unexpected response.")
        return status, reply

    def _start_session(self):
        # Some servers omit Set-Cookie on HEAD. The fallback is limited to
        # the same public HTTPS page and never repeats a credential request.
        self._exchange("HEAD", "/")
        if not self._csrf:
            self._exchange("GET", "/", headers={"Accept": "text/html"})
        if not self._csrf:
            raise PandoraError("Pandora did not issue a sign-in cookie.")

    def check_connection(self):
        """Test only the public handshake. Do not touch a saved session."""
        if self.session is not None:
            raise PandoraError("Already signed in to Pandora.")
        self._csrf = None
        try:
            self._start_session()
        finally:
            self._csrf = None

    def _post(self, endpoint, payload, token):
        try:
            data = json.dumps(payload, allow_nan=False).encode()
        except (ValueError, TypeError, RecursionError):
            raise PandoraError("Invalid Pandora request.") from None
        if self._csrf is None:
            try:
                self._start_session()
            except PandoraError as error:
                if endpoint == LOGIN:
                    raise PandoraError(f"{error} Your password was not sent.") from None
                raise
        headers = {"Content-Type": "application/json", "Accept": "application/json", "X-CsrfToken": self._csrf,
                   "Cookie": "csrftoken=" + self._csrf, "X-AuthToken": token}
        if endpoint.startswith(("/v1/playback/", "/v1/event/", "/v1/action/")):
            headers.update({"Origin": "https://" + HOST, "Referer": "https://" + HOST + "/"})
        status, reply = self._exchange("POST", "/api" + endpoint, data=data, headers=headers)
        code, error = reply.get("errorCode"), reply.get("errorString")
        # Only present our own fixed descriptions and numeric HTTP status.
        # Never echo remote messages, URLs or challenge data into the desktop.
        if code in (1215, "1215") or error == "s2s_high_score" or reply.get("blockScript"):
            raise PandoraError("Pandora requires extra verification that Micro-Pandora cannot complete. "
                               "Changing your password won’t resolve this verification step.")
        if endpoint == "/v1/action/skip":
            if error in ("SKIP_LIMIT_REACHED", "STATION_LIMIT_REACHED", "DAILY_SKIP_LIMIT_REACHED"):
                raise PandoraError("Pandora’s skip limit has been reached. The song will keep playing.")
            if status == 403 or reply.get("success") is False or reply.get("allowed") is False:
                raise PandoraError("Pandora declined this skip. The song will keep playing.")
        if endpoint == "/v1/playback/source" and status in (404, 405, 410) and not reply:
            raise SourceUnavailable("Pandora’s station playback endpoint is unavailable.")
        if (status in (200, 204) and code is None and not error
                and not reply.get("error") and not reply.get("errors")):
            return reply
        if code == 1028 or error == "COUNTRY_CODE_INVALID":
            raise PandoraError("Pandora is unavailable in this region.")
        if endpoint == LOGIN:
            if error in REJECTED:
                raise PandoraError("Pandora declined sign-in. If your email and password work in Pandora, "
                                   "this app’s sign-in method may be unsupported.")
            if error == "LISTENER_SUSPENDED":
                raise PandoraError("Pandora reports a suspended account. Contact Pandora support.")
            if status in (401, 403):
                raise PandoraError(f"Pandora denied this app’s sign-in request (HTTP {status}). "
                                   "This can happen even with a valid account.")
            if status in (404, 405, 410):
                raise PandoraError(f"Pandora’s direct sign-in endpoint is unavailable (HTTP {status}).")
            raise PandoraError(f"Pandora could not complete direct sign-in (HTTP {status}). "
                               "The service may no longer support this request.")
        if status == 401 or code == 1001 or error in ("INVALID_AUTH_TOKEN", "AUTH_TOKEN_EXPIRED"):
            if endpoint == LOGOUT:
                return {}  # The server already considers this token invalid.
            self._forget()
            raise PandoraError("The Pandora session expired. Sign in again.")
        raise PandoraError("Pandora could not complete the request. Try again later.")

    def login(self, email, password):
        if self.session is not None:
            raise PandoraError("Sign out before changing Pandora accounts.")
        if (not isinstance(email, str) or not 0 < len(email.strip()) <= 320
                or not isinstance(password, str) or not 0 < len(password) <= 4096):
            raise PandoraError("Enter your Pandora email and password.")
        self._csrf = None
        reply = self._post(LOGIN, {"username": email.strip(), "password": password,
                                   "existingAuthToken": None, "keepLoggedIn": True}, "")
        token = reply.get("authToken")
        if not isinstance(token, str) or not TOKEN.fullmatch(token):
            raise PandoraError("Pandora did not return a valid session.")
        self.session = token
        self._device = str(uuid4())
        self.session_notice = ""
        if self.session_store:
            try:
                with self.session_store.transaction():
                    self.session_store.save(self._device, token)
                self.saved_session = True
                return
            except KeyringError:
                pass
        self.session_notice = "Signed in for this session. The desktop keyring is unavailable."

    def restore(self):
        """The bridge fetches stations immediately after restore to validate the token."""
        if not self.session_store or self.session is not None:
            return False
        try:
            with self.session_store.transaction():
                saved = self.session_store.load()
        except KeyringError:
            self.session_notice = "The desktop keyring could not read the saved Pandora session."
            return False
        if saved is None:
            return False
        self._device, self.session = saved.device, saved.token
        self.saved_session = True
        self.session_notice = ""
        return True

    def request(self, endpoint, payload):
        if not self.session:
            raise PandoraError("Sign in to Pandora first.")
        if (not isinstance(endpoint, str) or not ENDPOINT.fullmatch(endpoint)
                or not isinstance(payload, dict) or "password" in payload):
            raise PandoraError("Invalid Pandora request.")
        return self._post(endpoint, payload, self.session)

    def _forget(self):
        """Clear our saved token without deleting a newer sign-in from another player."""
        device, token, saved = self._device, self.session, self.saved_session
        self.session = self._device = self._csrf = None
        self.saved_session = False
        self.session_notice = ""
        if saved:
            try:
                with self.session_store.transaction():
                    current = self.session_store.load()
                    if current and current.device != device:
                        return True, current.token != token
                    if current:
                        self.session_store.clear(expect_saved=True)
            except KeyringError:
                self.session_notice = "The desktop keyring could not remove the saved session."
        return False, True

    def sign_out(self):
        token, csrf = self.session, self._csrf
        other_session, revoke = self._forget()
        if token and revoke:
            self._csrf = csrf
            try:
                self._post(LOGOUT, {}, token)
            except PandoraError:
                self.session_notice = (self.session_notice + " Pandora did not confirm remote sign-out.").strip()
            finally:
                self._csrf = None
        return other_session
