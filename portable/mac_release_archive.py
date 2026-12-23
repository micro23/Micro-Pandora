"""Package an already-notarized Mac app for the installed updater."""
import argparse
import hashlib
import pathlib
import plistlib
import subprocess
import tempfile
from zipfile import ZipFile


def check_layout(archive):
    # Match installed updater checks, and reject Finder resource sidecars too.
    # ditto --sequesterRsrc creates a rejected __MACOSX archive root.
    with ZipFile(archive) as bundle:
        members = bundle.infolist()
        if not members or any(pathlib.Path(member.filename).is_absolute()
                              or ".." in pathlib.Path(member.filename).parts
                              or not member.filename.startswith("Micro-Pandora.app/")
                              or any(p == "__MACOSX" or p.startswith("._")
                                     for p in pathlib.Path(member.filename).parts)
                              for member in members):
            raise ValueError("The Mac update archive has an unexpected layout.")


def verify_bundle(app, version):
    from signing_check import verify_app
    if app.is_symlink() or app.name != "Micro-Pandora.app":
        raise ValueError("Expected the exact staged Micro-Pandora.app.")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if any(info.get(name) != version for name in ("CFBundleVersion", "CFBundleShortVersionString")):
        raise ValueError("The Mac application does not match the selected release.")
    verify_app(app)
    subprocess.run(["xcrun", "stapler", "validate", app], check=True)
    subprocess.run(["/usr/sbin/spctl", "--assess", "--type", "execute", "-vv", app], check=True)


def package(app, destination, version):
    if destination.exists():
        raise FileExistsError(destination)
    verify_bundle(app, version)
    with tempfile.TemporaryDirectory(dir=destination.parent) as folder:
        scratch = pathlib.Path(folder)
        archive = scratch / destination.name
        # The staple is inside the app bundle; round-trip validate it after
        # omitting Finder/resource sidecars. Do not re-sign or resubmit.
        subprocess.run(["/usr/bin/ditto", "-c", "-k", "--norsrc", "--keepParent", app, archive], check=True)
        check_layout(archive)
        unpacked = scratch / "roundtrip"
        subprocess.run(["/usr/bin/ditto", "-x", "-k", archive, unpacked], check=True)
        verify_bundle(unpacked / app.name, version)
        archive.rename(destination)
    with destination.open("rb") as stream:
        print(hashlib.file_digest(stream, "sha256").hexdigest(), destination.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=pathlib.Path)
    parser.add_argument("archive", type=pathlib.Path)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    package(args.app.resolve(strict=True), args.archive.absolute(), args.version)
