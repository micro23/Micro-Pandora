"""Public TV updates, with no listener cookies, credentials or API keys."""

import hashlib
import json
import os
import re
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

REPO = "micro23/Micro-Pandora"
API = f"https://api.github.com/repos/{REPO}/releases?per_page=20"
ASSET = "Micro-Pandora-FireTV.apk"
MAX_SIZE = 128 * 1024 * 1024
MIRROR = "https://micro.bounceme.net/micro-pandora-tv/v1"
TV_PACKAGE = "org.micro23.micropandora.tv32"
TV_SIGNER = "73e5f157dc7fbc0a41f2dcc42897a3bd0b3de0564c392504513dda90233a14d0"
TV_NAMES = {abi: ASSET.replace(".apk", f"-{abi}.apk")
            for abi in ("armeabi-v7a", "arm64-v8a")}


class NoMirrorRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Unexpected update redirect")


def choose_mirror(manifest, installed, sdk, abi):
    if (not isinstance(manifest, dict) or type(manifest.get("schema")) is not int
            or manifest["schema"] != 1 or manifest.get("package") != TV_PACKAGE
            or manifest.get("certificateSha256") != TV_SIGNER):
        raise ValueError("Invalid TV update manifest")
    build, minimum, tag = (manifest.get(k) for k in ("versionCode", "minSdk", "tag"))
    match = (re.fullmatch(r"tv-v([1-9][0-9]{0,2})\.([0-9]{1,2})\.([0-9]{1,2})", tag)
             if isinstance(tag, str) else None)
    if (not match or type(build) is not int or not 0 < build < 1000000000
            or build != sum(a * b for a, b in zip(map(int, match.groups()), (1000000, 10000, 100)))
            or type(minimum) is not int or not 24 <= minimum <= 100):
        raise ValueError("Invalid TV release metadata")
    variants = manifest.get("variants")
    if (not isinstance(variants, dict) or not variants or
            not variants.keys() <= TV_NAMES.keys()):
        raise ValueError("Invalid TV variants")
    for key, row in variants.items():
        if not isinstance(row, dict) or row.get("filename") != TV_NAMES[key]:
            raise ValueError("Invalid TV variant filename")
        size, digest = row.get("size"), row.get("sha256")
        if (type(size) is not int or not 0 < size <= MAX_SIZE or not isinstance(digest, str)
              or not re.fullmatch(r"[a-f0-9]{64}", digest)):
            raise ValueError("Invalid TV variant digest or length")
    if build <= installed or sdk < minimum or abi not in variants:
        return None
    row = variants[abi]
    return build, f"{MIRROR}/releases/{tag}/{row['filename']}", row["size"], row["sha256"]


def mirror_offer(installed, sdk, abi, opener):
    def fetch(url):
        return opener.open(Request(url, headers={"User-Agent": "Micro-Pandora-TV"}), timeout=20)

    with fetch(MIRROR + "/latest.json") as response:
        data = response.read(8193)
    if len(data) > 8192:
        raise ValueError("Oversized TV update manifest")
    return choose_mirror(json.loads(data), installed, sdk, abi), fetch


def download_mirror(folder, installed, sdk, abi, opener=None):
    if abi not in TV_NAMES or sdk < 24:
        return 0
    row, fetch = mirror_offer(installed, sdk, abi, opener or build_opener(NoMirrorRedirects()))
    return save_verified(folder, fetch, row) if row else 0


def refresh_mirror(folder, installed, sdk, abi, cached_build, cached_sha, opener=None):
    """Recheck the feed even when a verified APK is cached.

    Positive: fresh APK downloaded. Negative: exact cached build/digest still
    offered, no download. Zero: no compatible newer release and no cache.
    Never make an older or changed release silently replace a verified download.
    The caller independently verifies package, signer and bytes before use.
    """
    if abi not in TV_NAMES or sdk < 24:
        if cached_build:
            raise ValueError("No compatible update feed for the cached package")
        return 0
    if cached_build and (cached_build <= installed or not isinstance(cached_sha, str)
                         or not re.fullmatch(r"[a-f0-9]{64}", cached_sha)):
        raise ValueError("Invalid verified update cache metadata")
    row, fetch = mirror_offer(installed, sdk, abi, opener or build_opener(NoMirrorRedirects()))
    if cached_build:
        if row is None or row[0] < cached_build:
            raise ValueError("Update feed no longer offers the verified download")
        if row[0] == cached_build:
            if row[3] != cached_sha:
                raise ValueError("Update bytes changed for the same build")
            return -cached_build
    return save_verified(folder, fetch, row) if row else 0


class ReleaseRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urlsplit(newurl)
        if target.scheme != "https" or target.netloc not in (
            "github.com",
            "release-assets.githubusercontent.com",
            "objects.githubusercontent.com",
        ):
            raise ValueError("Unexpected download host")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def choose(releases, installed, abi=None):
    names = {ASSET}
    if abi in ("armeabi-v7a", "arm64-v8a"):
        names.add(ASSET.replace(".apk", f"-{abi}.apk"))
    selected = None
    for row in releases:
        tag = row.get("tag_name", "")
        match = re.fullmatch(r"(?:tv-)?v([1-9][0-9]{0,2})\.([0-9]{1,2})\.([0-9]{1,2})", tag)
        if not match or row.get("draft") or row.get("prerelease"):
            continue
        major, minor, patch = map(int, match.groups())
        code = major * 1000000 + minor * 10000 + patch * 100
        if code <= installed or (selected and code <= selected[0]):
            continue
        for asset in sorted(row.get("assets", []), key=lambda item: item.get("name") == ASSET):
            name = asset.get("name")
            url = f"https://github.com/{REPO}/releases/download/{tag}/{name}"
            if name not in names or asset.get("browser_download_url") != url:
                continue
            size, digest = asset.get("size"), asset.get("digest") or ""
            if (
                type(size) is int
                and 0 < size <= MAX_SIZE
                and re.fullmatch("sha256:[a-f0-9]{64}", digest)
            ):
                selected = (code, url, size, digest[7:])
                break
    return selected


def download(folder, installed, opener=None, abi=None):
    opener = opener or build_opener(ReleaseRedirects())

    def fetch(url):
        return opener.open(
            Request(url, headers={"User-Agent": "Micro-Pandora-FireTV"}), timeout=20
        )

    with fetch(API) as response:
        data = response.read(2097153)
    if len(data) > 2097152:
        raise ValueError("Oversized update manifest")
    releases = json.loads(data)
    if not isinstance(releases, list):
        raise ValueError("Invalid release list")
    row = choose(releases, installed, abi)
    if not row:
        return 0
    return save_verified(folder, fetch, row)


def save_verified(folder, fetch, row):
    code, url, size, digest = row
    folder = Path(folder)
    part = folder / "update.part"
    try:
        sha = hashlib.sha256()
        with fetch(url) as response, part.open("wb") as out:
            while True:
                block = response.read(65536)
                if not block:
                    break
                if out.tell() + len(block) > size:
                    raise ValueError("Excess update data")
                sha.update(block)
                out.write(block)
            if out.tell() != size or sha.hexdigest() != digest:
                raise ValueError("Update verification failed")
        os.replace(part, folder / "candidate.apk")
        return code
    finally:
        part.unlink(missing_ok=True)
