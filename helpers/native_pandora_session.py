"""Keep the listener session and any explicitly remembered login in the desktop keyring."""

from contextlib import contextmanager
from dataclasses import dataclass
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess
from uuid import UUID


TOKEN = re.compile(r"[A-Za-z0-9._~+/=-]{1,16384}")
# secret-tool reads at most 8192 bytes from stdin and can truncate at the cap.
MAX_KEYRING_BYTES = 8191


class KeyringError(Exception):
    """A keyring failure with no credential data in the message."""


class KeyringAccessDenied(KeyringError):
    """An interactive authorization failed. Do not retry it automatically."""


class InvalidSession(KeyringError):
    """The keyring responded but the record is unusable."""


@dataclass(frozen=True, repr=False)
class Login:
    email: str
    password: str

    def __post_init__(self):
        if (not isinstance(self.email, str) or not 0 < len(self.email.strip()) <= 320
                or not isinstance(self.password, str) or not 0 < len(self.password) <= 4096):
            raise ValueError("Invalid Pandora login.")
        # Reject unpaired surrogate escapes before sending or saving credentials.
        self.email.encode()
        self.password.encode()


@dataclass(frozen=True, repr=False)
class SavedSession:
    device: str
    token: str
    login: Login | None = None


class KeyringSessionStore:
    def __init__(self, origin, *, run=subprocess.run):
        self.attributes = ["application", "io.github.micro23.micro-pandora", "sign-in-origin", origin]
        self.run = run
        root = Path(os.environ.get("XDG_RUNTIME_DIR") or os.environ.get("XDG_STATE_HOME")
                    or Path.home() / ".local/state")
        self.path = root / "micro-pandora" / (sha256(origin.encode()).hexdigest() + ".session-lock")

    @contextmanager
    def transaction(self):
        import fcntl

        try:
            self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            descriptor = os.open(self.path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
        except OSError:
            raise KeyringError("The desktop keyring could not be accessed.") from None
        with os.fdopen(descriptor, "rb") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise KeyringError("Another Micro-Pandora process is updating the saved session.") from None
            except OSError:
                raise KeyringError("The desktop keyring could not be accessed.") from None
            yield

    def _command(self, command, *, data=b""):
        try:
            return self.run(["secret-tool", *command, *self.attributes], input=data,
                            capture_output=True, timeout=35)
        except (OSError, subprocess.SubprocessError):
            raise KeyringError("The desktop keyring could not be accessed.") from None

    def _lookup(self):
        result = self._command(["lookup"])
        if result.returncode == 1 and not result.stdout and not result.stderr:
            return None
        if result.returncode:
            raise KeyringError("The desktop keyring could not read the saved session.")
        return result.stdout

    def load(self):
        raw = self._lookup()
        if raw is None:
            return None
        try:
            if len(raw) > MAX_KEYRING_BYTES:
                raise ValueError
            value = json.loads(raw)
            # Direct sign-ins from the preview used a different JSON field.
            device = value["device"]
            token = value["token"] if "token" in value else value["refresh_token"]
            if not isinstance(device, str) or str(UUID(device)) != device:
                raise ValueError
            if not isinstance(token, str) or not TOKEN.fullmatch(token):
                raise ValueError
            login = Login(**value["login"]) if "login" in value else None
        except (KeyError, TypeError, ValueError, RecursionError):
            raise InvalidSession("The saved Pandora session could not be read. Sign in again.") from None
        return SavedSession(device, token, login)

    def save(self, device, token, *, login=None):
        # One item so replacing the account or signing out also removes its login.
        record = {"device": device, "token": token}
        if login is not None:
            record["login"] = {"email": login.email, "password": login.password}
        data = json.dumps(record, separators=(",", ":"), ensure_ascii=False).encode()
        if len(data) > MAX_KEYRING_BYTES:
            raise KeyringError("The Pandora session exceeds the desktop keyring’s input limit.")
        result = self._command(["store", "--label=Micro-Pandora session"], data=data)
        if result.returncode:
            raise KeyringError("The desktop keyring could not save the session.")

    def clear(self, *, expect_saved=False):
        if self._lookup() is None:
            if expect_saved:
                raise KeyringError("The desktop keyring could not confirm removal of the saved session.")
            return
        result = self._command(["clear"])
        if result.returncode or self._lookup() is not None:
            raise KeyringError("The desktop keyring could not remove the saved session.")
