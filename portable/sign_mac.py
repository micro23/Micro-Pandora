"""Sign release bundles with the same isolated project identity on every build."""
import ctypes as ct
import json
import os
import shutil
import os
import shutil
from pathlib import Path
import subprocess

STORE = Path(os.environ["MICROPANDORA_SIGNING_DIR"]) if os.environ.get("MICROPANDORA_SIGNING_DIR") else Path.home() / "Library/Application Support/micro23/MacReleaseSigning"
IDENTITY = "32ab35e2b48d9c24d879a8478ea2bf30bbabe2c8"
REQUIREMENT = f'identifier "io.github.micro23.micro-pandora" and certificate leaf = H"{IDENTITY}"'


HELPER_ID = "io.github.micro23.micro-pandora.keychain"
HELPER = "Micro-Pandora Keychain"
HELPER_HASH = "840f2150aaaed06ba2dcbae0a0bf78cbfb156fd7"
HELPER_REQUIREMENT = f'identifier "{HELPER_ID}" and certificate leaf = H"{IDENTITY}" and cdhash H"{HELPER_HASH}"'


def verify_helper(tool):
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "-R=" + HELPER_REQUIREMENT,
                    tool], check=True, timeout=15)


def build_helper(destination):
    # No app version, build path or timestamp in the code directory.
    subprocess.run(["/usr/bin/clang", "-arch", "arm64", "-mmacosx-version-min=26.0",
                    "-Os", "-Wno-deprecated-declarations", "-fobjc-arc",
                    "-DPARENT_REQUIREMENT=" + json.dumps(REQUIREMENT),
                    "-framework", "Foundation", "-framework", "Security",
                    str(Path(__file__).with_name("keychain.m")), "-o", destination], check=True)


def sign_release(app, *, helper=False):
    preserved = os.environ.get("MICROPANDORA_SIGNED_HELPER") if helper else None
    if helper:
        tool = app / "Contents" / "Helpers" / HELPER
        tool.parent.mkdir(exist_ok=True)
        if preserved:
            verify_helper(preserved)
            shutil.copy2(preserved, tool)
        else:
            build_helper(tool)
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
            if helper and not preserved:
                subprocess.run(["/usr/bin/codesign", "--force", "--timestamp=none", "--keychain",
                                keychain, "--options", "runtime", "--identifier", HELPER_ID,
                                "--sign", IDENTITY, tool], check=True, timeout=60)
            if helper:
                verify_helper(tool)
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
