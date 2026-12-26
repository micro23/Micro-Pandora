"""Gate desktop Latest on the exact assets and checksum files used by installed clients."""
import argparse
import hashlib
import json
from pathlib import Path
import re

RELEASES = "https://github.com/micro23/Micro-Pandora/releases"
MAC = "Micro-Pandora-macOS-arm64.zip"
LINUX = "Micro-Pandora-Linux-x64.tar.gz"
OMARCHY = "Micro-Pandora-Omarchy.tar.gz"
WINDOWS = ("Micro-Pandora-Windows-x64.exe", "Micro-Pandora-Windows-x64.zip")


def version(tag):
    match = re.fullmatch(r"v(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})", tag)
    if not match:
        raise ValueError("Expected a stable desktop tag")
    return tuple(map(int, match.groups()))


def check(release, tag, sha, checksums, *, previous=None):
    draft = previous is not None
    if (release["tag_name"] != tag or release["target_commitish"] != sha
            or release["draft"] is not draft or release["prerelease"] is not False):
        raise ValueError("Wrong release, target, draft or prerelease status")
    current = version(tag)
    if draft and current <= version(previous):
        raise ValueError("A desktop release must advance Latest")

    source = f"Micro-Pandora-{tag[1:]}-source.zip"
    files = {
        "SHA256SUMS": (source, MAC, LINUX, OMARCHY, *WINDOWS),
        "SHA256SUMS-macOS": (MAC,),
        "SHA256SUMS-Linux-Omarchy": (LINUX, OMARCHY),
    }
    digests = {}
    for name in (*files, *files["SHA256SUMS"]):
        matches = [a for a in release["assets"] if a["name"] == name]
        if len(matches) != 1:
            raise ValueError(f"Missing or duplicate release asset: {name}")
        asset = matches[0]
        if (asset["state"] != "uploaded" or type(asset["size"]) is not int
                or not 0 < asset["size"] <= (4096 if name in files else 1024**3)
                or not re.fullmatch("sha256:[0-9a-f]{64}", asset.get("digest") or "")
                or (not draft and asset["browser_download_url"] != f"{RELEASES}/download/{tag}/{name}")):
            raise ValueError(f"Invalid release asset: {name}")
        digests[name] = asset["digest"][7:]

    for name, members in files.items():
        data = (checksums / name).read_bytes()
        if (hashlib.sha256(data).hexdigest() != digests[name]
                or sorted(data.decode("ascii").splitlines()) != sorted(f"{digests[n]}  {n}" for n in members)):
            raise ValueError(f"{name} differs from uploaded asset digests")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("metadata", type=Path, help="Release REST API response")
    parser.add_argument("checksums", type=Path)
    parser.add_argument("sha", help="Commit of the verified desktop tag")
    parser.add_argument("--previous", help="Current Latest tag when validating a draft")
    args = parser.parse_args()
    manifest = Path(__file__).resolve().parents[1] / "manifest.json"
    tag = "v" + json.loads(manifest.read_text())["version"]
    check(json.loads(args.metadata.read_text()), tag, args.sha, args.checksums, previous=args.previous)
    print(f"{tag} desktop updater assets and SHA-256 checksums verified")


if __name__ == "__main__":
    main()
