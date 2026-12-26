#!/usr/bin/env python3
"""Pull stable, signed GitHub TV releases into an owner-controlled public mirror.

Run on the mirror host with the existing public directory and Android build-tools.
No GitHub credential, device address, signing key or user data is used.
"""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import ssl
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, build_opener

from stage_https_mirror import TV_TAG, asset_info, check_file, release_code, stage
from updates import ASSET, REPO, TV_NAMES, NoMirrorRedirects, ReleaseRedirects, choose_mirror

API = f"https://api.github.com/repos/{REPO}/releases"
APKS = (ASSET, *TV_NAMES.values())
FILES = (*APKS, "SHA256SUMS")


def request(url):
    return Request(url, headers={"User-Agent": "Micro-Pandora-TV-Mirror"})


CHECK_INTERVAL = 15 * 60
MAX_AGE = 24 * 60 * 60


class Unavailable(Exception):
    """Only failures opening an upstream connection permit cached deployment."""


def fetch(opener, url, timeout):
    try:
        return opener.open(request(url), timeout=timeout)
    except HTTPError as exc:
        headers = exc.headers or {}
        limited = exc.code == 403 and (headers.get("X-RateLimit-Remaining") == "0"
                                       or "Retry-After" in headers or "rate limit" in str(exc).lower())
        if not limited and exc.code not in (408, 429, 500, 502, 503, 504):
            raise
        raise Unavailable(f"HTTP {exc.code}") from exc
    except (URLError, ConnectionError, TimeoutError) as exc:
        if isinstance(getattr(exc, "reason", exc), ssl.SSLError):
            raise
        raise Unavailable("network unavailable") from exc


def metadata(path):
    limit = 8 * 1024 * 1024
    with fetch(build_opener(NoMirrorRedirects()), API + path, 30) as response:
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("Oversized GitHub metadata")
    return json.loads(data)


def latest_release(known_tag=None):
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
        # Between full scans we need only visit pages through the last
        # confirmed TV release. Never assume the first result is newest.
        if len(releases) < 100 or any(row["tag_name"] == known_tag for row in candidates):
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
        with fetch(opener, asset["browser_download_url"], 60) as response, path.open("xb") as out:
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


def save_receipt(path, state):
    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as tmp:
        json.dump(state, tmp)
    os.replace(tmp.name, path)


def check_cached(root, receipt):
    latest = root / "latest.json"
    if (latest.is_symlink() or not latest.is_file() or latest.stat().st_size > 8192
            or latest.stat().st_mtime != receipt["checked"]):
        raise ValueError("Unverified mirror timestamp or manifest")
    raw = latest.read_bytes()
    if hashlib.sha256(raw).hexdigest() != receipt["digest"]:
        raise ValueError("TV feed differs from last verified release")
    manifest = json.loads(raw)
    assets = {}
    for abi, name in TV_NAMES.items():
        row = choose_mirror(manifest, 0, 24, abi)
        if not row or row[0] != receipt["versionCode"]:
            raise ValueError("Unexpected cached TV build")
        assets[name] = {"size": row[2], "digest": "sha256:" + row[3]}
    check_existing(root / "releases" / manifest["tag"], assets)
    return manifest["tag"]


def managed_sync(root, tools, allow_cached):
    # The receipt is private and lives outside the served directory. An APK
    # and a matching public manifest alone cannot establish recent provenance.
    path = root.parent / (root.name + ".verified.json")
    latest = root / "latest.json"
    now = int(time.time())
    if path.is_symlink() or latest.is_symlink():
        raise ValueError("Unexpected mirror or receipt link")
    state = json.loads(path.read_text()) if path.exists() else None
    known = None
    if state is not None:
        if (type(state["checked"]) is not int or not 0 < state["checked"] <= now
                or type(state["versionCode"]) is not int):
            raise ValueError("Invalid TV verification receipt")
        if not latest.is_file() or latest.stat().st_size > 8192:
            raise ValueError("Missing or oversized TV feed")
        local = json.loads(latest.read_text())["versionCode"]
        if local < state["versionCode"]:
            raise ValueError("TV feed regressed since verification")
        if local > state["versionCode"]:
            # Another publisher switched the feed. Confirm it online first.
            state["blocked"] = True
        elif state["blocked"] is False:
            tag = check_cached(root, state)
            if allow_cached and now < min(state["retry"], state["checked"] + MAX_AGE):
                return f"{tag} using verified TV feed during cooldown"
            # Scan the full history at least hourly to include out-of-order tags.
            if allow_cached and now // 3600 == state["checked"] // 3600:
                known = tag
        # A bad release, local failure, or interrupted check must not let a
        # subsequent outage re-enable the last cached offer.
        save_receipt(path, dict(state, blocked=True))
    try:
        result = sync_locked(root, tools, False, known_tag=known)
    except Unavailable as exc:
        now = int(time.time())
        if not allow_cached or not state or state["blocked"] is not False or not 0 <= now - state["checked"] <= MAX_AGE:
            raise ValueError("GitHub unavailable without a recent verified TV feed") from exc
        tag = check_cached(root, state)
        save_receipt(path, dict(state, retry=now + CHECK_INTERVAL))
        return f"GitHub unavailable ({exc}), using last verified TV feed {tag}"
    raw = latest.read_bytes()
    checked = int(time.time())
    os.utime(latest, (checked, checked))
    save_receipt(path, dict(versionCode=json.loads(raw)["versionCode"],
                            digest=hashlib.sha256(raw).hexdigest(), checked=checked,
                            retry=checked + CHECK_INTERVAL, blocked=False))
    return result


def sync(root, tools, *, dry_run=False, managed=False):
    if root.is_symlink() or not root.is_dir() or (root / "releases").is_symlink():
        raise ValueError("Expected a real public mirror directory")
    # Serialize the comparison, download and switch without publishing a lock file.
    fd = os.open(root, os.O_RDONLY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if not dry_run and (managed or (root.parent / (root.name + ".verified.json")).exists()):
            return managed_sync(root, tools, managed)
        result = sync_locked(root, tools, dry_run)
        if not dry_run:
            os.utime(root / "latest.json")
        return result
    finally:
        os.close(fd)


def sync_locked(root, tools, dry_run, known_tag=None):
    release = latest_release(known_tag)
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
    parser.add_argument("--managed", action="store_true",
                        help="Allow up to 24 hours of verified cached service during GitHub outages")
    args = parser.parse_args()
    print(sync(args.public_root, args.build_tools, dry_run=args.dry_run, managed=args.managed))


if __name__ == "__main__":
    main()
