"""Public TV updates, with no listener cookies, credentials or API keys."""

from email.utils import parsedate_to_datetime
import hashlib
from http.client import HTTPException
import json
import os
import re
import time
from urllib.error import HTTPError
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

REPO = "micro23/Micro-Pandora"
API = f"https://api.github.com/repos/{REPO}/releases?per_page=20"
ASSET = "Micro-Pandora-FireTV.apk"
MAX_SIZE = 128 * 1024 * 1024
MIRROR = "https://micro.bounceme.net/micro-pandora-tv/v1"
MIRROR_MAX_AGE = 6 * 3600
TV_PACKAGE = "org.micro23.micropandora.tv32"
TV_SIGNER = "73e5f157dc7fbc0a41f2dcc42897a3bd0b3de0564c392504513dda90233a14d0"
TV_NAMES = {abi: ASSET.replace(".apk", f"-{abi}.apk")
            for abi in ("armeabi-v7a", "arm64-v8a")}


class NoMirrorRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Unexpected update redirect")


def _tv_build(tag):
    match = (re.fullmatch(r"tv-v([1-9][0-9]{0,2})\.([0-9]{1,2})\.([0-9]{1,2})", tag)
             if isinstance(tag, str) else None)
    if not match:
        return None
    major, minor, patch = map(int, match.groups())
    return major * 1000000 + minor * 10000 + patch * 100


def choose_mirror(manifest, installed, sdk, abi):
    if (not isinstance(manifest, dict) or type(manifest.get("schema")) is not int
            or manifest["schema"] != 1 or manifest.get("package") != TV_PACKAGE
            or manifest.get("certificateSha256") != TV_SIGNER):
        raise ValueError("Invalid TV update manifest")
    build, minimum, tag = (manifest.get(k) for k in ("versionCode", "minSdk", "tag"))
    if (type(build) is not int or not 0 < build < 1000000000 or build != _tv_build(tag)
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


def _read_mirror(opener):
    def fetch(url):
        return opener.open(Request(url, headers={"User-Agent": "Micro-Pandora-TV"}), timeout=20)

    with fetch(MIRROR + "/latest.json") as response:
        data = response.read(8193)
        headers = getattr(response, "headers", {})
    if len(data) > 8192:
        raise ValueError("Oversized TV update manifest")
    return json.loads(data), headers, fetch


def mirror_offer(installed, sdk, abi, opener, published_builds=None):
    manifest, _, fetch = _read_mirror(opener)
    offer = choose_mirror(manifest, installed, sdk, abi)
    if published_builds is not None and manifest["minSdk"] <= sdk:
        published_builds.add(manifest["versionCode"])
    return offer, fetch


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
        if urlsplit(req.full_url).netloc == "api.github.com" or target.scheme != "https" or target.netloc not in (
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


# The installed client and the release tools share the constants and parsers
# above. Current clients can also verify a published TV build independently
# if the mirror is unreachable or lags a release.
def _active(stop):
    if stop is not None and stop.get():
        raise InterruptedError("Android stopped the update job")


def _fresh_mirror(headers):
    # The host refreshes Last-Modified only after it verifies the public
    # release. Missing, future or stale dates require an independent check.
    try:
        modified = parsedate_to_datetime(headers["Last-Modified"])
        served = parsedate_to_datetime(headers["Date"])
        age = int(headers.get("Age", "0"))
        if not modified.tzinfo or not served.tzinfo or age < 0:
            return False
        elapsed = (served - modified).total_seconds()
        wall_age = time.time() - modified.timestamp()
        return (0 <= elapsed and elapsed + age <= MIRROR_MAX_AGE
                and -300 <= wall_age <= MIRROR_MAX_AGE)
    except (KeyError, TypeError, ValueError, OverflowError, OSError):
        return False


def _github_check(folder, installed, abi, opener, stop, published_builds):
    # A GitHub API limit does not apply to either independent asset host.
    # Keep the server's retry deadline across activity and process restarts.
    retry = folder / "tv-github-retry"
    now = int(time.time())
    try:
        until = int(retry.read_text())
        if now < until <= now + 7200:
            raise BlockingIOError("GitHub API rate limited")
        retry.unlink(missing_ok=True)
    except (FileNotFoundError, ValueError):
        pass
    try:
        return _github_offer(installed, abi, opener, stop, published_builds)
    except HTTPError as error:
        if error.code in (403, 429):
            headers = error.headers or {}
            seconds = headers.get("Retry-After", "")
            reset = headers.get("X-RateLimit-Reset", "")
            delay = int(seconds) if re.fullmatch(r"[0-9]{1,10}", seconds) else 60
            if headers.get("X-RateLimit-Remaining") == "0" and re.fullmatch(r"[0-9]{1,10}", reset):
                delay = max(delay, int(reset) - now)
            retry.write_text(str(now + min(7200, max(60, delay))))
        raise


def _github_offer(installed, abi, opener, stop, published_builds):
    # Tags also include desktop releases. Walk past pages without a stable
    # TV build. A complete absence is an error, not evidence of being current.
    best = None
    seen = set()
    for page in range(1, 7):
        _active(stop)
        url = API if page == 1 else f"{API}&page={page}"
        with opener.open(Request(url, headers={"User-Agent": "Micro-Pandora-TV",
                                              "Accept": "application/vnd.github+json"}),
                         timeout=15) as response:
            data = response.read(2097153)
        if len(data) > 2097152:
            raise ValueError("Oversized release list")
        rows = json.loads(data)
        if not isinstance(rows, list):
            raise ValueError("Invalid release list")
        for row in rows:
            if (not isinstance(row, dict) or row.get("draft") is not False
                    or row.get("prerelease") is not False
                    or not isinstance(row.get("assets"), list)):
                continue
            build = _tv_build(row.get("tag_name"))
            if build is None:
                continue
            published_builds.add(build)
            # A universal APK has different bytes from either mirror slot.
            # Require the exact variant to keep the cache interchangeable.
            assets = [a for a in row.get("assets", []) if isinstance(a, dict)
                      and a.get("name") == TV_NAMES[abi]
                      and a.get("state") == "uploaded" and isinstance(a.get("digest"), str)]
            chosen = choose([dict(row, assets=assets)], 0, abi)
            if chosen:
                seen.add(chosen[0])
                if not best or chosen[0] > best[0]:
                    best = chosen
        # The list is not sorted by semantic version. Include neighboring
        # TV releases if a page boundary falls just after the first one.
        if len(rows) < 20 or len(seen) >= 2:
            break
    if not best:
        raise ValueError("No published TV package found")
    return best if best[0] > installed else None


def _save_release(folder, row, fetchers, stop):
    """Resume only the byte range for this checksum. Never expose a partial APK."""
    code, _, size, digest = row
    part = folder / ("update-" + digest + ".part")
    if part.exists() and part.stat().st_size > size:
        part.unlink()
    for fetch in fetchers:
        _active(stop)
        offset = part.stat().st_size if part.exists() else 0
        try:
            if offset < size:
                with fetch(offset) as response:
                    status = getattr(response, "status", 200)
                    if status == 206:
                        expected = f"bytes {offset}-{size-1}/{size}"
                        if not offset or response.headers.get("Content-Range") != expected:
                            part.unlink(missing_ok=True)
                            raise ValueError("Unexpected update range")
                    elif status == 200:
                        # Mirrors and proxies can ignore a Range request.
                        offset = 0
                    else:
                        raise OSError("Update download unavailable")
                    with part.open("ab" if offset else "wb") as out:
                        while True:
                            _active(stop)
                            block = response.read(65536)
                            if not block:
                                break
                            if out.tell() + len(block) > size:
                                part.unlink(missing_ok=True)
                                raise ValueError("Excess update data")
                            out.write(block)
                        if out.tell() != size:
                            raise OSError("Interrupted update download")
                        out.flush()
                        os.fsync(out.fileno())
            _active(stop)
            sha = hashlib.sha256()
            with part.open("rb") as stream:
                for block in iter(lambda: stream.read(65536), b""):
                    _active(stop)
                    sha.update(block)
            if part.stat().st_size != size or sha.hexdigest() != digest:
                part.unlink(missing_ok=True)
                raise ValueError("Update verification failed")
            os.replace(part, folder / "candidate.apk")
            return code
        except (OSError, HTTPException) as error:
            _active(stop)
            if isinstance(error, HTTPError) and error.code == 416:
                part.unlink(missing_ok=True)
            if fetch is fetchers[-1]:
                raise


def refresh_release(folder, installed, sdk, abi, cached_build, cached_sha, cached_size, stop=None,
                    mirror=None, github=None, *, explicit=False):
    """Return a verified newer package, the confirmed negative cache code, or zero."""
    if abi not in TV_NAMES or sdk < 24:
        raise ValueError("Unsupported TV platform")
    if (type(cached_build) is not int or type(cached_size) is not int
            or (not cached_build and (cached_sha != "" or cached_size != 0))
            or (cached_build and (cached_build <= installed or not 0 < cached_size <= MAX_SIZE
                                  or not isinstance(cached_sha, str)
                                  or not re.fullmatch(r"[a-f0-9]{64}", cached_sha)))):
        raise ValueError("Invalid update cache metadata")
    _active(stop)
    mirror = mirror or build_opener(NoMirrorRedirects())
    github = github or build_opener(ReleaseRedirects())
    folder = Path(folder)
    rows = []
    published_builds = set()
    check_github = True
    try:
        manifest, headers, _ = _read_mirror(mirror)
        offered = choose_mirror(manifest, installed, sdk, abi)
        build = manifest["versionCode"]
        if manifest["minSdk"] <= sdk:
            published_builds.add(build)
        if build >= installed:
            rows.append((offered, mirror))
        check_github = (explicit or build < max(installed, cached_build)
                        or abi not in manifest["variants"] or manifest["minSdk"] > sdk
                        or not _fresh_mirror(headers))
    except (OSError, HTTPException, json.JSONDecodeError, UnicodeError):
        _active(stop)
    if check_github:
        try:
            published = _github_check(folder, installed, abi, github, stop, published_builds)
            rows.append((published, github))
        except (OSError, HTTPException, ValueError):
            _active(stop)
            if not rows:
                raise
    _active(stop)
    best = max((row for row, _ in rows if row), key=lambda row: row[0], default=None)
    # A release may be visible before this ABI finishes uploading. Let either
    # source supply it; never treat an older asset as evidence of being current.
    if max(published_builds, default=0) > (best[0] if best else installed):
        raise ValueError("Newest TV build has no verified package for this ABI")
    if cached_build and (not best or best[0] < cached_build):
        raise ValueError("No current source confirms the cached build")
    for item in folder.glob("update-*.part"):
        if re.fullmatch(r"update-[a-f0-9]{64}\.part", item.name) and (
                not best or item.name != "update-" + best[3] + ".part" or best[0] == cached_build):
            item.unlink(missing_ok=True)
    if not best:
        return 0
    sources = []
    for row, opener in rows:
        if not row or row[0] != best[0]:
            continue
        if row[2:] != best[2:]:
            raise ValueError("Published builds disagree on package bytes")
        sources.append((row[1], opener))
    if cached_build == best[0]:
        if cached_size != best[2] or cached_sha != best[3]:
            raise ValueError("Update bytes changed for the same build")
        return -cached_build
    # A single trusted manifest already pins the exact tag, ABI, size and
    # digest. Try the other fixed asset origin even if its metadata endpoint
    # was rate limited. Never substitute a different build or universal APK.
    if len(sources) == 1:
        tag = best[1].rsplit("/", 2)[-2]
        if _tv_build(tag) != best[0]:
            raise ValueError("Unexpected TV tag")
        name = TV_NAMES[abi]
        if sources[0][1] is mirror:
            sources.append((f"https://github.com/{REPO}/releases/download/{tag}/{name}", github))
        else:
            sources.append((f"{MIRROR}/releases/{tag}/{name}", mirror))

    def fetcher(url, source):
        def fetch(offset):
            headers = {"User-Agent": "Micro-Pandora-TV", "Accept-Encoding": "identity"}
            if offset:
                headers["Range"] = f"bytes={offset}-"
            return source.open(Request(url, headers=headers), timeout=20)
        return fetch

    return _save_release(folder, best, [fetcher(*source) for source in sources], stop)
