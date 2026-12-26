#!/usr/bin/env python3
"""Refresh the desktop feed timestamp only after checking signature, GitHub and disk."""
import argparse
from contextlib import ExitStack
import hashlib
from http.client import HTTPException
import os
from pathlib import Path
import re
import runpy
import stat
import time
from urllib.error import HTTPError
from urllib.request import Request, build_opener

HELPER = Path(__file__).resolve().parents[1] / "helpers/release-update"


def snapshot(info):
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def confirm_web_release(updater, signed):
    """Check the public release link and its signed checksum without REST quota."""
    prefix = "https://github.com/micro23/Micro-Pandora/releases"
    request = Request(prefix + "/latest", method="HEAD", headers={"User-Agent": "Micro-Pandora"})
    try:
        with build_opener(updater["FixedOrigin"]()).open(request, timeout=12):
            raise ValueError("Missing GitHub release redirect")
    except HTTPError as exc:
        with exc:
            if (exc.code != 302 or exc.headers.get("Location") != prefix + "/tag/" + signed["tag_name"]):
                raise ValueError("Latest tag does not match the signed mirror") from None
    sums = updater["release_asset"](signed, "SHA256SUMS", 4096)
    if not sums:
        raise ValueError("Missing signed checksum metadata")
    request = Request(sums["browser_download_url"], headers={"User-Agent": "Micro-Pandora"})
    with build_opener(updater["ReleaseRedirect"]()).open(request, timeout=20) as response:
        body = response.read(4097)
    if len(body) != sums["size"] or "sha256:" + hashlib.sha256(body).hexdigest() != sums["digest"]:
        raise ValueError("Public release checksum differs from mirror")


def refresh(root, *, web=False):
    updater = runpy.run_path(str(HELPER))
    files = {}
    with ExitStack() as stack:
        def opened(path):
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            stack.callback(os.close, fd)
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError("Expected a regular release file")
            files[path] = snapshot(info)
            return fd

        if root.is_symlink():
            raise ValueError("Expected a real mirror directory")
        latest = root / "latest.json"
        feed = opened(latest)
        limit = updater["MAX_MIRROR_METADATA"]
        raw = os.read(feed, limit + 1)
        if len(raw) > limit:
            raise ValueError("Oversized desktop feed")
        signed = updater["verified_mirror"](raw)
        if web:
            confirm_web_release(updater, signed)
            public = signed
        else:
            public = updater["get_metadata"]("/releases/latest")
        tag = signed["tag_name"]
        if (not updater["stable_desktop"](signed) or not updater["stable_desktop"](public)
                or tag != public["tag_name"] or signed["target_commitish"] != public["target_commitish"]
                or len(signed["assets"]) != 9 or len(public["assets"]) != 9):
            raise ValueError("Latest desktop release differs from the signed feed")

        directory = root / "releases" / tag
        if directory.parent.is_symlink() or directory.is_symlink():
            raise ValueError("Unexpected release directory link")
        seen = set()
        for item in [*signed["assets"], signed["bundle"]]:
            name = item["name"]
            if name in seen or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", name):
                raise ValueError("Invalid or duplicate filename")
            seen.add(name)
            if item is not signed["bundle"]:
                asset = updater["release_asset"](public, name)
                if not asset or any(item[key] != asset[key] for key in ("size", "state", "digest", "browser_download_url")):
                    raise ValueError("GitHub release asset changed")
            fd = opened(directory / name)
            if type(item["size"]) is not int or not 0 < item["size"] == os.fstat(fd).st_size:
                raise ValueError("Incorrect local file size")
            digest = hashlib.sha256()
            while block := os.read(fd, 1024 * 1024):
                digest.update(block)
            if "sha256:" + digest.hexdigest() != item["digest"]:
                raise ValueError("Local file digest changed")

        # A publisher may atomically replace latest.json during the checks.
        # Never touch a replacement through its path, even after the last stat.
        if any(snapshot(path.lstat()) != before for path, before in files.items()):
            raise ValueError("Desktop mirror changed during verification")
        os.utime(feed, ns=(os.fstat(feed).st_atime_ns, time.time_ns()))
        return tag


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("public_root", type=Path)
    parser.add_argument("--api", action="store_true", help="Compare all GitHub REST fields instead of the published tag and checksums")
    args = parser.parse_args()
    try:
        tag = refresh(args.public_root, web=not args.api)
    except (OSError, HTTPException, KeyError, TypeError, ValueError) as exc:
        raise SystemExit(f"Desktop freshness check failed ({type(exc).__name__})") from None
    print(f"Verified signed desktop release {tag}, all nine assets and local bundle")


if __name__ == "__main__":
    main()
