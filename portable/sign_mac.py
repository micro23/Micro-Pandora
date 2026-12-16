"""Sign release bundles with the same isolated project identity on every build."""
import ctypes as ct
from pathlib import Path
import subprocess

STORE = Path.home() / "Library/Application Support/micro23/MacReleaseSigning"
IDENTITY = "32ab35e2b48d9c24d879a8478ea2bf30bbabe2c8"
REQUIREMENT = f'identifier "io.github.micro23.micro-pandora" and certificate leaf = H"{IDENTITY}"'


def sign_release(app):
    # This is a dedicated build keychain, separate from the user's login keychain.
    # Never put its unlock secret on the command line or into the application.
    keychain = STORE / "release.keychain-db"
    key = (STORE / "unlock").read_bytes()
    security = ct.CDLL("/System/Library/Frameworks/Security.framework/Security")
    cf = ct.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    ref = ct.c_void_p()
    if security.SecKeychainOpen(bytes(keychain), ct.byref(ref)):
        raise RuntimeError("Cannot open the project signing keychain")
    try:
        if security.SecKeychainUnlock(ref, len(key), key, True):
            raise RuntimeError("Cannot unlock the project signing keychain")
        try:
            subprocess.run(["/usr/bin/codesign", "--force", "--timestamp=none", "--keychain",
                            keychain, "--sign", IDENTITY, app], check=True, timeout=60)
        finally:
            security.SecKeychainLock(ref)
    finally:
        cf.CFRelease(ref)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", "-R=" + REQUIREMENT, app],
                   check=True)
    signature = subprocess.check_output(["/usr/bin/codesign", "-d", "-r-", app], text=True,
                                        stderr=subprocess.STDOUT)
    if "designated => " + REQUIREMENT not in signature.splitlines():
        raise RuntimeError("Unexpected Mac release signing requirement")
