"""Keep the Pandora listener token in the desktop keyring."""

from contextlib import contextmanager
from dataclasses import dataclass
import fcntl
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


@dataclass(frozen=True, repr=False)
class SavedSession:
    device: str
    token: str


class KeyringSessionStore:
    def __init__(self, origin, *, run=subprocess.run):
        self.attributes = ["application", "io.github.micro23.micro-pandora", "sign-in-origin", origin]
        self.run = run
        root = Path(os.environ.get("XDG_RUNTIME_DIR") or os.environ.get("XDG_STATE_HOME")
                    or Path.home() / ".local/state")
        self.path = root / "micro-pandora" / (sha256(origin.encode()).hexdigest() + ".session-lock")

    @contextmanager
    def transaction(self):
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
        except (KeyError, TypeError, ValueError, RecursionError):
            raise KeyringError("The saved Pandora session could not be read. Sign in again.") from None
        return SavedSession(device, token)

    def save(self, device, token):
        data = json.dumps({"device": device, "token": token}, separators=(",", ":")).encode()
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
