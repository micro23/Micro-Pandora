#!/usr/bin/env python3
"""Pull stable, signed GitHub TV releases into an owner-controlled public mirror.

Run on the mirror host with the existing public directory and Android build-tools.
No GitHub credential, device address, signing key or user data is used.
"""
import argparse
import fcntl
import json
import os
from pathlib import Path
import tempfile
from urllib.request import Request, build_opener

from stage_https_mirror import TV_TAG, asset_info, check_file, release_code, stage
from updates import ASSET, REPO, TV_NAMES, NoMirrorRedirects, ReleaseRedirects, choose_mirror

API = f"https://api.github.com/repos/{REPO}/releases"
APKS = (ASSET, *TV_NAMES.values())
FILES = (*APKS, "SHA256SUMS")


def request(url):
    return Request(url, headers={"User-Agent": "Micro-Pandora-TV-Mirror"})


def metadata(path):
    limit = 8 * 1024 * 1024
    with build_opener(NoMirrorRedirects()).open(request(API + path), timeout=30) as response:
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("Oversized GitHub metadata")
    return json.loads(data)


def latest_release():
    # /latest belongs to desktop. Publication order need not match build order.
    candidates = []
    for page in range(1, 11):
        releases = metadata(f"?per_page=100&page={page}")
        if not isinstance(releases, list) or len(releases) > 100:
            raise ValueError("Invalid GitHub release list")
        for release in releases:
            if (TV_TAG.fullmatch(release["tag_name"]) and release["draft"] is False
                    and release["prerelease"] is False):
                candidates.append(release)
        if len(releases) < 100:
            break
    else:
        raise ValueError("Too many GitHub releases to establish the latest TV version")
    if not candidates:
        raise ValueError("No stable TV release found")
    return max(candidates, key=release_code)


def get_assets(assets, downloads):
    opener = build_opener(ReleaseRedirects())
    for name, asset in assets.items():
        path = downloads / name
        with opener.open(request(asset["browser_download_url"]), timeout=60) as response, path.open("xb") as out:
            while True:
                block = response.read(65536)
                if not block:
                    break
                if out.tell() + len(block) > asset["size"]:
                    raise ValueError(f"Oversized download: {name}")
                out.write(block)
        check_file(path, asset)
    expected = sorted(f"{assets[name]['digest'][7:]}  {name}" for name in APKS)
    if sorted((downloads / "SHA256SUMS").read_text().splitlines()) != expected:
        raise ValueError("TV release SHA256SUMS differs from GitHub asset digests")


def check_existing(directory, assets):
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError("Unsafe existing release directory")
    for filename in TV_NAMES.values():
        check_file(directory / filename, assets[filename])


def sync(root, tools, *, dry_run=False):
    if root.is_symlink() or not root.is_dir() or (root / "releases").is_symlink():
        raise ValueError("Expected a real public mirror directory")
    # Serialize the comparison, download and switch without publishing a lock file.
    fd = os.open(root, os.O_RDONLY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return sync_locked(root, tools, dry_run)
    finally:
        os.close(fd)


def sync_locked(root, tools, dry_run):
    release = latest_release()
    tag = release["tag_name"]
    code = release_code(release)
    assets = {name: asset_info(release, name) for name in FILES}
    destination = root / "releases" / tag
    latest = root / "latest.json"
    if latest.is_symlink() or destination.is_symlink():
        raise ValueError("Unexpected link in public mirror")
    if latest.exists():
        old = json.loads(latest.read_text())
        for abi, name in TV_NAMES.items():
            row = choose_mirror(old, 0, 24, abi)
            if not row or row[0] > code:
                raise ValueError("Refusing to replace an incompatible or newer TV feed")
            if row[0] == code and (old["tag"] != tag or row[2:] != (assets[name]["size"], assets[name]["digest"][7:])):
                raise ValueError("Refusing changed bytes for a published TV build")
        if old["versionCode"] == code:
            check_existing(destination, assets)
            if not dry_run:
                return f"{tag} already current, both APKs verified"
    elif any(root.iterdir()):
        raise ValueError("Refusing to initialize a non-empty mirror without latest.json")

    # Private sibling on the same volume. Never expose intermediate APKs, tools,
    # the universal download, or a partially written JSON file to the web server.
    with tempfile.TemporaryDirectory(dir=root.parent, prefix=".tv-stage-") as scratch:
        work = Path(scratch)
        get_assets(assets, work)
        staged = work / "public"
        stage(release, work, staged, tools, universal=True)
        current = metadata("/tags/" + tag)
        if (release_code(current) != code or current["id"] != release["id"]
                or any(asset_info(current, name)["digest"] != assets[name]["digest"] for name in FILES)):
            raise ValueError("GitHub release changed during verification")
        if dry_run:
            return f"{tag} verified, including all three signed APKs. No changes made."
        if destination.exists():
            # Retry after an interruption between the two renames.
            check_existing(destination, assets)
        else:
            destination.parent.mkdir(mode=0o700, exist_ok=True)
            (staged / "releases" / tag).rename(destination)
        if latest.exists():
            backup = work / "previous.json"
            backup.write_bytes(latest.read_bytes())
            backup.replace(root.parent / (root.name + ".previous.json"))
        (staged / "latest.json").replace(latest)
    return f"Published {tag} to the TV mirror, retaining previous downloads"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("public_root", type=Path)
    parser.add_argument("build_tools", type=Path)
    parser.add_argument("--dry-run", action="store_true", help="Verify all APKs without changing the mirror")
    args = parser.parse_args()
    print(sync(args.public_root, args.build_tools, dry_run=args.dry_run))


if __name__ == "__main__":
    main()
