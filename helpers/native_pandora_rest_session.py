"""Direct Pandora listener sessions using only the Python standard library."""

from contextlib import closing
from hashlib import sha256
from http.client import HTTPException, HTTPSConnection
import json
import re
from shutil import which
from ssl import SSLCertVerificationError
from time import monotonic, sleep
from uuid import uuid4

from native_pandora import MAX_JSON, ConnectionUnavailable, PandoraError
from native_pandora_session import InvalidSession, KeyringAccessDenied, KeyringError, KeyringSessionStore, Login, TOKEN


HOST = "www.pandora.com"
KEYRING_SCOPE = "https://www.pandora.com/api/v1/auth/login"
LOGIN = "/v1/auth/login"
LOGOUT = "/v1/auth/logout"
STATIONS = "/v1/station/getStations"
# Never submit a skip, rating or station creation twice. Only resume reads
# and playback when Pandora has rejected the original request for authentication.
RESUMABLE = (STATIONS, "/v1/search/fullSearch", "/v1/playback/current", "/v1/playback/source",
             "/v1/playlist/getFragment", "/v1/event/started", "/v1/event/ended",
             "/v1/station/trackStarted", "/v1/station/playbackResumed")
DEFAULT_STORE = object()
CLIENT = {"User-Agent": "Micro-Pandora (https://github.com/micro23/Micro-Pandora)"}
REJECTED = ("AUTH_INVALID_USERNAME_PASSWORD", "INVALID_CREDENTIALS", "INVALID_PASSWORD", "INVALID_LOGIN")
ENDPOINT = re.compile(r"/v[0-9]+/(?!auth/)[a-z0-9]+/[a-z0-9]+", re.ASCII | re.I)


class SourceUnavailable(PandoraError):
    """This API deployment does not offer playback/source."""


class FormatUnavailable(PandoraError):
    """The server rejected the requested station encoding."""


class SessionExpired(PandoraError):
    """Pandora explicitly rejected the listener token."""


class Unauthorized(PandoraError):
    """A bare 401 may be specific to one request or an old CSRF cookie."""


class LoginRejected(PandoraError):
    """Pandora rejected the login details. Don't submit them again."""


class RestSession:
    @staticmethod
    def _library_owner(login):
        # Keep radio aliases across sign-ins without storing the login.
        return sha256(("radio-user:" + login.email.strip().casefold()).encode()).hexdigest() if login else None

    def __init__(self, *, session_store=DEFAULT_STORE, connection=HTTPSConnection):
        if session_store is DEFAULT_STORE:
            session_store = KeyringSessionStore(KEYRING_SCOPE) if which("secret-tool") else None
        self.session_store = session_store
        self.connection = connection
        self.session = self._device = self._csrf = None
        self.library_owner = None
        self._startup_read = None
        self.saved_session = False
        self.keep_signed_in = False
        self.restore_retryable = False
        self._next_renewal = 0
        self._renewal_interrupted = False
        self.high_quality_available = None
        self.high_quality_enabled = None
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
                    if status >= 500 or status == 408:
                        raise ConnectionUnavailable("Pandora is temporarily unavailable. Try again later.")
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
        except (OSError, HTTPException):
            raise ConnectionUnavailable("Could not connect to Pandora. Check the connection and try again.") from None
        except ValueError:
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
                    # A connection loss here is still retryable during renewal.
                    # Keep terminal handshake errors (including TLS) terminal.
                    failure = ConnectionUnavailable if isinstance(error, ConnectionUnavailable) else PandoraError
                    raise failure(f"{error} Your password was not sent.") from None
                raise
        headers = {"Content-Type": "application/json", "Accept": "application/json", "X-CsrfToken": self._csrf,
                   "Cookie": "csrftoken=" + self._csrf,
                   "Origin": "https://" + HOST, "Referer": "https://" + HOST + "/"}
        # Sign-in (including renewal) obtains a token and never presents one.
        if endpoint != LOGIN:
            headers["X-AuthToken"] = token
        status, reply = self._exchange("POST", "/api" + endpoint, data=data, headers=headers)
        code, error = reply.get("errorCode"), reply.get("errorString")
        # Only present our own fixed descriptions and numeric HTTP status.
        # Never echo remote messages, URLs or challenge data into the desktop.
        if code in (1215, "1215") or error == "s2s_high_score" or reply.get("blockScript"):
            raise PandoraError("Pandora requires extra verification that Micro-Pandora cannot complete. "
                               "Changing your password won’t resolve this verification step.")
        if endpoint != LOGIN and (code in (1001, "1001") or error in ("INVALID_AUTH_TOKEN", "AUTH_TOKEN_EXPIRED")):
            if endpoint == LOGOUT:
                return {}  # The server already considers this token invalid.
            raise SessionExpired("The Pandora session expired. Sign in again.")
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
                raise LoginRejected("Pandora declined sign-in. If your email and password work in Pandora, "
                                    "this app’s sign-in method may be unsupported.")
            if error == "LISTENER_SUSPENDED":
                raise LoginRejected("Pandora reports a suspended account. Contact Pandora support.")
            if status in (401, 403):
                raise PandoraError(f"Pandora denied this app’s sign-in request (HTTP {status}). "
                                   "This can happen even with a valid account.")
            if status in (404, 405, 410):
                raise PandoraError(f"Pandora’s direct sign-in endpoint is unavailable (HTTP {status}).")
            raise PandoraError(f"Pandora could not complete direct sign-in (HTTP {status}). "
                               "The service may no longer support this request.")
        if status == 401:
            if endpoint == LOGOUT:
                return {}
            raise Unauthorized("Pandora could not verify this request. Try again.")
        if (payload.get("audioFormat") == "mp3-hifi" and status in (400, 422)
                and (not reply or error in ("INVALID_AUDIO_FORMAT", "UNSUPPORTED_AUDIO_FORMAT",
                                            "INVALID_ARGUMENT", "INVALID_PARAMETER"))):
            raise FormatUnavailable("Pandora did not accept the high quality format.")
        raise PandoraError("Pandora could not complete the request. Try again later.")

    def _authenticate(self, login):
        self._csrf = None
        reply = self._post(LOGIN, {"username": login.email.strip(), "password": login.password,
                                   "existingAuthToken": None, "keepLoggedIn": True}, "")
        token = reply.get("authToken")
        if reply.get("success") is False or not isinstance(token, str) or not TOKEN.fullmatch(token):
            raise PandoraError("Pandora did not return a valid session.")
        config = reply.get("config")
        flags = config.get("flags") if isinstance(config, dict) else None
        enabled = reply.get("highQualityStreamingEnabled")
        self.high_quality_enabled = enabled if isinstance(enabled, bool) else None
        self.high_quality_available = (("highQualityStreamingAvailable" in flags or enabled is True)
                                       if isinstance(flags, list)
                                       else (True if enabled is True else None))
        return token

    def login(self, email, password, keep_signed_in=False):
        if self.session is not None:
            raise PandoraError("Sign out before changing Pandora accounts.")
        try:
            login = Login(email, password)
        except ValueError:
            raise PandoraError("Enter your Pandora email and password.") from None
        self._startup_read = None
        self.session = self._authenticate(login)
        self._device = str(uuid4())
        self.library_owner = self._library_owner(login)
        self.session_notice = ""
        self.restore_retryable = False
        self._next_renewal = 0
        if self.session_store:
            remember = keep_signed_in is True
            started = monotonic()
            for delay in ((0.5, 0) if remember else (0,)):
                try:
                    with self.session_store.transaction():
                        self.session_store.save(self._device, self.session, login=login if remember else None)
                    self.saved_session = True
                    self.keep_signed_in = remember
                    return
                except KeyringAccessDenied:
                    # Do not repeat or bypass an operating-system authorization prompt.
                    break
                except KeyringError:
                    # An unlocked keyring or another player releasing its lock can
                    # make a quick retry succeed. Never send the password again.
                    if not delay or monotonic() - started > 3:
                        break
                    sleep(delay)
        self.session_notice = "Signed in for this session. Secure storage could not save your sign-in."

    def _read_startup_session(self):
        with self.session_store.transaction():
            saved = self.session_store.load()
        # Drop any remembered login immediately, just as on a normal restore.
        return (saved.device, saved.token, self._library_owner(saved.login)) if saved else None

    def prefetch_restore(self):
        """Overlap one secure store lookup with desktop window construction."""
        if not self.session_store or self.session is not None or self._startup_read is not None:
            return
        from concurrent.futures import Future
        from threading import Thread

        pending = self._startup_read = Future()

        def read():
            try:
                pending.set_result(self._read_startup_session())
            except Exception as exc:
                pending.set_exception(exc)

        Thread(target=read, daemon=True).start()

    def restore(self):
        """Only this operation may activate the saved session."""
        if not self.session_store or self.session is not None:
            return False
        self.restore_retryable = False
        # On desktop startup the keyring service or a previous player may
        # still be starting or releasing the lock. Don't repeat slow prompts.
        started = monotonic()
        for delay in (0.5, 2, 0):
            try:
                pending, self._startup_read = self._startup_read, None
                saved = pending.result() if pending is not None else self._read_startup_session()
                break
            except KeyringAccessDenied:
                self.session_notice = ("Choose Unlock saved sign-in to reconnect to your Mac Keychain."
                                       if getattr(self.session_store, "needs_authorization", False) is True
                                       else "Keychain access was not granted. Sign in again or reopen the app to retry.")
                return False
            except InvalidSession:
                self.session_notice = "The saved Pandora session could not be read. Sign in again."
                return False
            except KeyringError:
                if not delay or monotonic() - started > 3:
                    self.restore_retryable = True
                    self.session_notice = "The desktop keyring could not read the saved Pandora session."
                    return False
                sleep(delay)
        if saved is None:
            return False
        self._device, self.session, self.library_owner = saved
        self.keep_signed_in = self.library_owner is not None
        self.saved_session = True
        self.restore_retryable = False
        self.session_notice = ""
        return True

    def _renew(self):
        """Read credentials only on demand. Keep the device and current station intact."""
        if not self.keep_signed_in:
            return False
        if monotonic() < self._next_renewal:
            if self._renewal_interrupted:
                raise ConnectionUnavailable("Pandora could not renew your session. Wait a minute and try again.")
            raise PandoraError("Pandora could not renew your session. Wait a minute and try again.")
        try:
            with self.session_store.transaction():
                saved = self.session_store.load()
            if not saved or saved.device != self._device or not saved.login:
                return False
            if saved.token != self.session:
                # Another instance already renewed this device.
                self.session = saved.token
                return True
            self._next_renewal = monotonic() + 60
            self._renewal_interrupted = False
            try:
                token = self._authenticate(saved.login)
            except ConnectionUnavailable:
                # Keep the login cooldown even while playback retries.
                self._renewal_interrupted = True
                raise
            with self.session_store.transaction():
                # Sign-out or a new account may have won while HTTPS was in flight.
                # If another process renewed this same device, adopt its token.
                current = self.session_store.load()
                if current is None or current.device != self._device or current.login != saved.login:
                    return False
                if current.token != saved.token:
                    self.session = current.token
                    return True
                self.session_store.save(self._device, token, login=saved.login)
            self.session = token
            return True
        except LoginRejected:
            self._forget()
            raise
        except InvalidSession:
            raise PandoraError("The saved Pandora sign-in could not be read. Sign in again.") from None
        except KeyringAccessDenied:
            raise PandoraError("Unlock secure storage and retry to renew your Pandora session.") from None
        except KeyringError:
            # Credential storage can temporarily be locked or unavailable. Keep
            # the existing session and let the normal recovery path wait and retry.
            # In particular, don't treat a locked iPhone as a password rejection.
            self._renewal_interrupted = True
            self._next_renewal = max(self._next_renewal, monotonic() + 5)
            raise ConnectionUnavailable("Unlock this device or its secure storage to reconnect to Pandora.") from None

    def request(self, endpoint, payload):
        if not self.session:
            raise PandoraError("Sign in to Pandora first.")
        if (not isinstance(endpoint, str) or not ENDPOINT.fullmatch(endpoint)
                or not isinstance(payload, dict) or "password" in payload):
            raise PandoraError("Invalid Pandora request.")
        try:
            return self._post(endpoint, payload, self.session)
        except Unauthorized:
            # Check the saved token with a fresh cookie and a read-only call.
            # Never use a skip, rating or station creation as a probe.
            self._csrf = None
            try:
                probe = self._post(STATIONS, payload if endpoint == STATIONS else {"pageSize": 1}, self.session)
            except (SessionExpired, Unauthorized):
                pass
            else:
                if endpoint == STATIONS:
                    return probe
                return self._resume_request(endpoint, payload)
        except SessionExpired:
            pass
        if not self._renew():
            self._forget()
            raise SessionExpired("The Pandora session expired. Sign in again.")
        return self._resume_request(endpoint, payload)

    def _resume_request(self, endpoint, payload):
        if endpoint not in RESUMABLE:
            raise PandoraError("Reconnected to Pandora. Try that action again.")
        # Use _post directly to bound recovery to one attempt.
        try:
            return self._post(endpoint, payload, self.session)
        except (SessionExpired, Unauthorized):
            raise PandoraError("Pandora could not confirm the session. Wait a minute and try again.") from None

    def _forget(self):
        """Clear our saved token without deleting a newer sign-in from another player."""
        device, token, saved = self._device, self.session, self.saved_session
        self.session = self._device = self._csrf = None
        self.library_owner = None
        self.high_quality_available = self.high_quality_enabled = None
        self._startup_read = None
        self.saved_session = False
        self.keep_signed_in = False
        self.restore_retryable = False
        self._next_renewal = 0
        self.session_notice = ""
        if saved:
            try:
                with self.session_store.transaction():
                    current = self.session_store.load()
                    if current and (current.device != device or current.token != token):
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
