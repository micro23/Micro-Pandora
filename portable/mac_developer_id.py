"""Prepare or sign a disposable Micro-Pandora app; never installs or notarizes."""
import argparse
from functools import partial
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import sys

TEAM = "697WJ8XJPT"
APP_ID = "io.github.micro23.micro-pandora"
HELPER_ID = APP_ID + ".keychain"
HELPER_NAME = "Micro-Pandora Keychain"
TEAM_REQUIREMENT = (
    'anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and '
    'certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "697WJ8XJPT"'
)
APPLE_BUNDLES = (".framework", ".bundle", ".plugin", ".app", ".xpc", ".appex")
MACH_O = {
    b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xce", b"\xfe\xed\xfa\xcf",
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca", b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca",
}


def requirement(identifier):
    return f'identifier "{identifier}" and {TEAM_REQUIREMENT}'


def checked_app(app, version):
    # All callers provide a fresh scratch bundle, never an installed app.
    if (not app.is_absolute() or app.resolve() != app or app.name != "Micro-Pandora.app"
            or app.parent.is_symlink()):
        raise ValueError("Use an absolute, non-symlink path to the staged Micro-Pandora.app.")
    if any(part.lower() == "applications" for part in app.parts):
        raise ValueError("Refusing to change an installed app.")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if (not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            or info.get("CFBundleIdentifier") != APP_ID
            or info.get("CFBundleShortVersionString") != version
            or info.get("CFBundleVersion") != version
            or info.get("CFBundleExecutable") != "Micro-Pandora"):
        raise ValueError("The staged Mac app does not match the exact intended release version and bundle ID.")
    return app


def stage_record(app, version):
    return {"bundle": app.name, "id": APP_ID, "version": version, "publisherTeam": TEAM}


def finish_stage(app, version):
    tool = build_helper(checked_app(app, version))
    marker = app.parent / "micro-pandora-developer-id-stage.json"
    with marker.open("x", encoding="utf-8") as file:
        json.dump(stage_record(app, version), file)
    return tool


def build_helper(app, *, run=subprocess.run):
    if (app / "Contents/Helpers").is_symlink():
        raise ValueError("Helpers must be inside the stage.")
    tool = app / "Contents/Helpers" / HELPER_NAME
    if tool.exists() or tool.is_symlink():
        raise ValueError("A fresh stage must not contain a previous Keychain helper.")
    tool.parent.mkdir(exist_ok=True)
    run(["/usr/bin/clang", "-arch", "arm64", "-mmacosx-version-min=26.0",
         "-Os", "-fobjc-arc", "-Wno-deprecated-declarations",
         "-DPARENT_REQUIREMENT=" + json.dumps(requirement(APP_ID)),
         "-framework", "Foundation", "-framework", "Security",
         str(Path(__file__).with_name("keychain.m")), "-o", str(tool)], check=True, timeout=60)
    return tool


def sign_plan(app):
    binaries, bundles = [], []
    for directory, subdirs, names in os.walk(app, followlinks=False):
        folder = Path(directory)
        for name in (*subdirs, *names):
            node = folder / name
            if node.is_symlink() and not node.resolve().is_relative_to(app):
                raise ValueError("The staged bundle has a link pointing outside the application.")
        if folder != app and folder.suffix in APPLE_BUNDLES:
            bundles.append(folder)
        for name in names:
            path = folder / name
            if path.is_symlink():
                continue
            if not path.is_file():
                raise ValueError("The staged bundle contains an unexpected special file.")
            with path.open("rb") as handle:
                header = handle.read(8)
            magic = header[:4]
            if magic in MACH_O:
                if magic == b"\xca\xfe\xba\xbe":
                    # Java class files use this same magic, but not the
                    # current thin/fat executable slice header.
                    if len(header) != 8 or not 1 <= struct.unpack(">I", header[4:])[0] <= 32:
                        raise ValueError("Unexpected multi-architecture binary header in the release stage.")
                binaries.append(path)
    deepest_first = lambda entry: (-len(entry.parts), str(entry))
    return sorted(binaries, key=deepest_first), sorted(bundles, key=deepest_first)


def sign_app(app, version, identity, *, run=subprocess.run):
    app = checked_app(app, version)
    marker = app.parent / "micro-pandora-developer-id-stage.json"
    if (marker.is_symlink() or not marker.is_file()
            or json.loads(marker.read_text(encoding="utf-8")) != stage_record(app, version)):
        raise ValueError("A matching fresh distribution-stage record is required; do not sign an installed app.")
    if not re.fullmatch(r"[0-9A-Fa-f]{40}", identity):
        raise ValueError("Supply the exact local Developer ID Application identity fingerprint.")
    tool = app / "Contents/Helpers" / HELPER_NAME
    exe = app / "Contents/MacOS/Micro-Pandora"
    binaries, bundles = sign_plan(app)
    if tool not in binaries or exe not in binaries:
        raise ValueError("The stage does not contain its own native executable and freshly built Keychain helper.")
    cmd = ["/usr/bin/codesign"]
    sign = cmd + ["--force", "--timestamp", "--options", "runtime", "--sign", identity]
    verify = cmd + ["--verify", "--strict"]
    invoke = partial(run, check=True, timeout=120)
    # Verify identity on the helper before signing anything else. The helper
    # in turn authorizes only our genuine app parent, not a same-name process.
    invoke(sign + ["--identifier", HELPER_ID, str(tool)])
    invoke(verify + ["-R=" + requirement(HELPER_ID), str(tool)])
    for path in binaries:
        if path != tool and path != exe:
            invoke(sign + [str(path)])
    # Framework executables are signed by their enclosing bundle; the outer
    # seal must cover their final signatures and the Keychain helper.
    for path in bundles:
        invoke(sign + [str(path)])
    invoke(sign + [str(app)])
    for path in binaries:
        expected = requirement(HELPER_ID) if path == tool else (
            requirement(APP_ID) if path == exe else TEAM_REQUIREMENT)
        invoke(verify + ["-R=" + expected, str(path)])
    invoke(verify + ["--deep", "-R=" + requirement(APP_ID), str(app)])


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--identity", required=True)
    args = parser.parse_args(argv)
    if sys.platform != "darwin":
        parser.error("Sign the disposable app on the Mac holding the Developer ID private key.")
    sign_app(args.app, args.version, args.identity)


if __name__ == "__main__":
    main()
