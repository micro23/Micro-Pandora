"""A bounded, per-install cache for public artwork in the saved station library."""

import hashlib
import os
from pathlib import Path
import re
import stat
import tempfile
from threading import Lock
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, build_opener


MAX_IMAGE = 1024 * 1024
MAX_CACHE = 48 * 1024 * 1024
MAX_STATIONS = 500
NAME = re.compile(r"[0-9a-f]{64}\.station-image$")
HOST = re.compile(r"[a-z0-9.-]+\.(?:pandora\.com|p-cdn\.com|p-cdn\.us)$")


def public_url(url):
    if not isinstance(url, str) or not url or len(url) > 2048 or not url.isascii():
        return ""
    try:
        part = urlsplit(url)
        if (part.scheme == "https" and part.hostname and HOST.fullmatch(part.hostname)
                and part.username is None and part.password is None and part.port in (None, 443)):
            return url
    except ValueError:
        pass
    return ""


class StationRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        if not public_url(newurl):
            return None
        return super().redirect_request(request, fp, code, message, headers, newurl)


def is_image(data):
    return 12 <= len(data) <= MAX_IMAGE and (
        data.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF87a", b"GIF89a"))
        or (data.startswith(b"RIFF") and data[8:12] == b"WEBP")
    )


def fetch_image(url, *, opener=None):
    if not public_url(url):
        return b""
    try:
        opener = opener or build_opener(StationRedirects())
        with opener.open(url, timeout=5) as response:
            data = response.read(MAX_IMAGE + 1)
        return data if is_image(data) else b""
    except Exception:
        # Cover art failures must not affect playback or station availability.
        return b""


class StationArtCache:
    def __init__(self, directory, *, max_bytes=MAX_CACHE):
        self.directory = Path(directory).absolute()
        self.max_bytes = max_bytes
        self.allowed = {}
        self.generation = 0
        self.needs_prune = True
        self.lock = Lock()

    @staticmethod
    def _verify_directory(directory):
        info = directory.lstat()
        if not stat.S_ISDIR(info.st_mode) or (
                os.name == "posix" and (info.st_uid != os.getuid() or info.st_mode & 0o077)):
            raise OSError("Station cache directory is not private.")

    def _directory(self):
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        self._verify_directory(self.directory)

    def adopt(self, previous):
        """Move a private cache on the same volume without copying unverified files."""
        previous = Path(previous)
        with self.lock:
            try:
                if previous == self.directory or os.path.lexists(self.directory):
                    return
                self._verify_directory(previous)
                previous.rename(self.directory)
            except OSError:
                # A missing, purged or unreadable old cache is only a cache miss.
                pass

    def _prune(self):
        keep = set(self.allowed.values())
        entries = []
        for path in self.directory.iterdir():
            if not NAME.fullmatch(path.name):
                continue
            info = path.lstat()
            if path.name not in keep or not stat.S_ISREG(info.st_mode) or not 12 <= info.st_size <= MAX_IMAGE:
                if not stat.S_ISDIR(info.st_mode):
                    path.unlink()
            else:
                entries.append((info.st_mtime_ns, info.st_size, path))
        total = sum(size for _, size, _ in entries)
        for _, size, path in sorted(entries):
            if total <= self.max_bytes:
                break
            path.unlink()
            total -= size

    def set_library(self, urls):
        allowed = {}
        for candidate in urls:
            if len(allowed) >= MAX_STATIONS:
                break
            url = public_url(candidate)
            if url:
                allowed[url] = hashlib.sha256(url.encode("ascii")).hexdigest() + ".station-image"
        with self.lock:
            if self.allowed != allowed or self.generation == 0:
                self.generation += 1
                self.allowed = allowed
                self.needs_prune = True
            if self.needs_prune:
                try:
                    self._directory()
                    self._prune()
                    self.needs_prune = False
                except OSError:
                    pass
            return self.generation

    def current(self, generation):
        with self.lock:
            return generation == self.generation

    def path(self, url):
        with self.lock:
            try:
                if url not in self.allowed:
                    return None
                self._directory()
                target = self.directory / self.allowed[url]
                info = target.lstat()
                if stat.S_ISREG(info.st_mode) and 12 <= info.st_size <= MAX_IMAGE:
                    # A stale, non-image file must not block its own refill.
                    # Probe the header before publishing a local URL to QML.
                    with target.open("rb") as source:
                        if is_image(source.read(12)):
                            return target
            except OSError:
                pass
            return None

    def get(self, url, *, download=fetch_image, generation=None):
        # Capture membership before network I/O. Signing out or swapping the
        # library while a request is running cannot repopulate the old cache.
        with self.lock:
            revision = self.generation if generation is None else generation
            if revision != self.generation or url not in self.allowed:
                return b""
        cached = self.path(url)
        if cached:
            try:
                with cached.open("rb") as source:
                    data = source.read(MAX_IMAGE + 1)
                if is_image(data):
                    # A reader can still hold an open file after sign-out has
                    # pruned it. Check the library once more before serving bytes.
                    return data if self.current(revision) else b""
            except OSError:
                pass
        if not self.current(revision):
            return b""
        data = download(url)
        if not is_image(data):
            return b""
        with self.lock:
            if revision != self.generation or url not in self.allowed:
                return b""
            tmp = None
            try:
                self._directory()
                with tempfile.NamedTemporaryFile(dir=self.directory, delete=False) as handle:
                    tmp = Path(handle.name)
                    handle.write(data)
                os.replace(tmp, self.directory / self.allowed[url])
                tmp = None
                self.needs_prune = True
                self._prune()
                self.needs_prune = False
            except OSError:
                pass
            finally:
                if tmp is not None:
                    try:
                        tmp.unlink()
                    except OSError:
                        pass
        return data
