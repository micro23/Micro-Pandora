"""Store a single serialized listener session in Keychain or Windows DPAPI."""
from contextlib import contextmanager
import ctypes as ct
from pathlib import Path
import shutil
import subprocess
import sys

from PySide6.QtCore import QLockFile, QSaveFile, QIODevice

from native_pandora_session import KeyringAccessDenied, KeyringError, KeyringSessionStore


class SessionStore(KeyringSessionStore):
    def __init__(self, directory):
        self.directory = directory

    @contextmanager
    def transaction(self):
        lock = QLockFile(str(self.directory / "session.lock"))
        if not lock.tryLock(1000):
            raise KeyringError("Another player is updating the session.")
        try:
            yield
        finally:
            lock.unlock()

    def _command(self, command, *, data=b""):
        from subprocess import CompletedProcess

        try:
            value = self.record(command[0], data)
        except (OSError, ValueError, AttributeError, ct.ArgumentError):
            raise KeyringError("Could not access secure system storage.") from None
        missing = command[0] == "lookup" and value is None
        return CompletedProcess(command, int(missing), value or b"", b"")


class WindowsStore(SessionStore):
    class Blob(ct.Structure):
        _fields_ = [("length", ct.c_uint32), ("data", ct.c_void_p)]

    def record(self, action, data):
        path = self.directory / "session.dpapi"
        if action == "clear":
            path.unlink(missing_ok=True)
            return
        decrypt = action == "lookup"
        if decrypt:
            if not path.exists():
                return None
            data = path.read_bytes()
        buffer = ct.create_string_buffer(data)
        source = self.Blob(len(data), ct.addressof(buffer))
        result = self.Blob()
        api = ct.windll.crypt32
        transform = api.CryptUnprotectData if decrypt else api.CryptProtectData
        if not transform(ct.byref(source), None, None, None, None, 1, ct.byref(result)):
            raise OSError
        try:
            value = ct.string_at(result.data, result.length)
        finally:
            ct.windll.kernel32.LocalFree(ct.c_void_p(result.data))
        if decrypt:
            return value
        file = QSaveFile(str(path))
        if not file.open(QIODevice.WriteOnly) or file.write(value) != len(value) or not file.commit():
            raise OSError


class MacStore(SessionStore):
    # Developer ID renewal keeps this exact helper identity/team stable. Legacy
    # self-signed helpers and Apple Development builds must never receive data.
    helper = Path(sys.executable).resolve().parents[1] / "Helpers" / "Micro-Pandora Keychain"
    requirement = ('identifier "io.github.micro23.micro-pandora.keychain" and anchor apple generic and '
                   'certificate 1[field.1.2.840.113635.100.6.2.6] exists and '
                   'certificate leaf[field.1.2.840.113635.100.6.1.13] exists and '
                   'certificate leaf[subject.OU] = "697WJ8XJPT"')
    needs_authorization = False
    authorize_next = False
    first_access = True

    def record(self, action, data):
        # Only a startup restore may request macOS consent automatically.
        # A manual sign-in writes first, so later renewal and sign-out stay silent.
        startup = self.first_access and action == "lookup"
        self.first_access = False
        if action == "lookup" and self.authorize_next and self.needs_authorization:
            action = "authorize"
        self.authorize_next = False
        try:
            verification = subprocess.run(
                ["/usr/bin/codesign", "--verify", "--strict", "-R=" + self.requirement, self.helper],
                capture_output=True, timeout=10)
            if verification.returncode:
                raise OSError("Invalid Keychain helper")
            result = subprocess.run([self.helper, action], input=data, capture_output=True,
                                    timeout=90 if action == "authorize" else 10)
            if startup and action == "lookup" and result.returncode == 2:
                action = "authorize"
                result = subprocess.run([self.helper, action], input=b"", capture_output=True, timeout=90)
        except subprocess.TimeoutExpired:
            if action == "authorize":
                self.needs_authorization = True
                raise KeyringAccessDenied("Keychain access timed out.") from None
            raise OSError("Keychain timed out") from None
        if result.returncode == 2:
            self.needs_authorization = True
            raise KeyringAccessDenied("Keychain access unavailable.")
        if result.returncode == 1 and action in ("lookup", "authorize"):
            self.needs_authorization = False
            return None
        if result.returncode:
            raise OSError("Keychain operation failed")
        self.needs_authorization = False
        return result.stdout


class AppleStore(SessionStore):
    service = b"io.github.micro23.micro-pandora"
    account = b"pandora-direct"

    def record(self, action, data):
        ptr = ct.c_void_p
        cf = ct.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        sec = ct.CDLL("/System/Library/Frameworks/Security.framework/Security")

        def constant(key):
            return ptr.in_dll(sec, key)

        owned = []

        def make(function, *args):
            function.restype = ptr
            value = ptr(function(*args))
            if not value:
                raise OSError
            owned.append(value)
            return value

        def string(value):
            return make(cf.CFStringCreateWithCString, None, value, 0x08000100)

        def dictionary(entries):
            keys = (ptr * len(entries))(*(constant(k) for k in entries))
            values = (ptr * len(entries))(*entries.values())
            return make(cf.CFDictionaryCreate, None, keys, values, ct.c_long(len(entries)), None, None)

        try:
            attrs = {"kSecClass": constant("kSecClassGenericPassword"),
                     "kSecAttrService": string(self.service), "kSecAttrAccount": string(self.account)}
            query = dictionary(attrs)
            if action == "lookup":
                attrs["kSecReturnData"] = ptr.in_dll(cf, "kCFBooleanTrue")
                result = ptr()
                status = sec.SecItemCopyMatching(dictionary(attrs), ct.byref(result))
                if status == -25300:
                    return None
                # macOS user cancellation, failed authorization or locked Keychain.
                # The generic transient-error path would keep asking in the background.
                if sys.platform == "darwin" and status in (-128, -25293, -25308, -25315):
                    raise KeyringAccessDenied("Keychain access unavailable.")
                if status or not result:
                    raise OSError
                owned.append(result)
                cf.CFDataGetBytePtr.restype = ptr
                cf.CFDataGetLength.restype = ct.c_long
                return ct.string_at(cf.CFDataGetBytePtr(result), cf.CFDataGetLength(result))
            if action == "clear":
                status = sec.SecItemDelete(query)
            else:
                change = {"kSecValueData": make(cf.CFDataCreate, None, data, ct.c_long(len(data)))}
                status = sec.SecItemUpdate(query, dictionary(change))
                if status == -25300:
                    status = sec.SecItemAdd(dictionary({**attrs, **change}), None)
            if status:
                raise OSError
        finally:
            for value in reversed(owned):
                cf.CFRelease(value)


def vault(directory: Path):
    if sys.platform == "win32":
        return WindowsStore(directory)
    if sys.platform == "darwin" and getattr(sys, "frozen", False):
        return MacStore(directory)
    if sys.platform in ("darwin", "ios"):
        return AppleStore(directory)
    if sys.platform == "linux" and shutil.which("secret-tool"):
        return KeyringSessionStore("standalone-linux")
    return None
