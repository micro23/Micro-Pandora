"""Check local release identities without exporting private keys or creating replacements."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

from mac_developer_id import APP_ID, HELPER_ID, HELPER_NAME, TEAM, requirement

# Public certificate on the universal v1.4.16 APK. The development key has the
# same subject name, so comparing the subject or alias is insufficient.
TV_SHA256 = "73e5f157dc7fbc0a41f2dcc42897a3bd0b3de0564c392504513dda90233a14d0"


def output(*args):
    return subprocess.check_output(args, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                   timeout=45)


def mac_identity():
    identities = output("/usr/bin/security", "find-identity", "-v", "-p", "codesigning").decode()
    return any('"Developer ID Application:' in row and f'({TEAM})"' in row
               for row in identities.splitlines())


def tv_identity():
    default = Path(__file__).resolve().parent / "tv/build"
    store = Path(os.environ.get("TV_KEYSTORE", default / "local.jks"))
    password = Path(os.environ.get("TV_PASSWORD_FILE", default / "local.pass"))
    if not store.is_file() or not password.is_file():
        return False
    keytool = Path(os.environ["JAVA_HOME"]) / "bin/keytool" if os.getenv("JAVA_HOME") else "keytool"
    cert = output(keytool, "-exportcert", "-alias", "microtv", "-keystore", store,
                  "-storepass:file", password)
    return hashlib.sha256(cert).hexdigest() == TV_SHA256


def verify_apk(apk):
    tools = os.getenv("BUILD_TOOLS")
    signer = Path(tools) / "apksigner" if tools else shutil.which("apksigner")
    if not signer:
        raise FileNotFoundError("Set BUILD_TOOLS to the Android build-tools directory")
    report = output(signer, "verify", "--print-certs", apk).decode()
    return [line.split(": ", 1)[1] for line in report.splitlines()
            if line.startswith("Signer #") and " certificate SHA-256 digest: " in line] == [TV_SHA256]


def verify_app(app):
    output("/usr/bin/codesign", "--verify", "--deep", "--strict", "-R=" + requirement(APP_ID), app)
    output("/usr/bin/codesign", "--verify", "--strict", "-R=" + requirement(HELPER_ID),
           app / "Contents/Helpers" / HELPER_NAME)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="Check a signed .app instead of local identities")
    parser.add_argument("--apk", type=Path, action="append", help="Check a signed APK (repeatable)")
    args = parser.parse_args()
    checks = []
    if args.app:
        checks.append((args.app.name, verify_app, [args.app]))
    for apk in args.apk or []:
        checks.append((apk.name, verify_apk, [apk]))
    if not checks:
        checks = [("Mac signing identity", mac_identity, []), ("TV signing certificate", tv_identity, [])]
    passed = True
    for name, check, params in checks:
        try:
            ok = check(*params)
        except (OSError, subprocess.SubprocessError):
            ok = False
        print(name, "matches" if ok else "missing, inaccessible or mismatched")
        passed &= ok
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
