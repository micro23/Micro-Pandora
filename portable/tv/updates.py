"""Public TV channel, with no listener cookies, credentials or API keys."""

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
