"""A bounded, per-install cache for public artwork in the saved station library."""

import hashlib
import os
from pathlib import Path
import re
import stat
import tempfile
from threading import Event, Lock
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


# Keep the identity of the artwork, including size, crop and version. CDN
# credentials and edge selection can change between otherwise identical lists.
_SIGNING = frozenset(("signature", "expires", "key-pair-id", "policy", "token",
                      "x-amz-signature", "x-amz-expires", "x-amz-credential",
                      "x-amz-date", "x-amz-security-token", "x-amz-signedheaders"))
_SHARD = re.compile(r"(?:cont-[0-9]+\.p-cdn\.(?:com|us)|mediaserver-cont-[a-z0-9-]+\.pandora\.com)$")


def cache_key(url):
    """Opaque identity for saved art only. Never use this to authorize a URL."""
    if not public_url(url):
        return ""
    part = urlsplit(url)
    host = part.hostname
    path = part.path
    query = part.query
    if path.startswith("/images/public/") and ".." not in path:
        if _SHARD.fullmatch(host):
            host = "cont-1.p-cdn.com"
        query = "&".join(q for q in query.split("&") if q.partition("=")[0].lower() not in _SIGNING)
    canonical = f"https://{host}{path}" + ("?" + query if query else "")
    return hashlib.sha256(canonical.encode("ascii")).hexdigest()


class StationRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        if not public_url(newurl):
            return None
        return super().redirect_request(request, fp, code, message, headers, newurl)


def _complete_image(header, tail, size):
    # Reject interrupted transfers without decoding up to 500 images at launch.
    if not 12 <= size <= MAX_IMAGE:
        return False
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        return size >= 45 and b"IEND\xaeB\x60\x82" in tail
    if header.startswith(b"\xff\xd8\xff"):
        return b"\xff\xd9" in tail
    if header.startswith((b"GIF87a", b"GIF89a")):
        return tail.rstrip(b"\x00\r\n ").endswith(b";")
    return (header.startswith(b"RIFF") and header[8:12] == b"WEBP"
            and 20 <= int.from_bytes(header[4:8], "little") + 8 <= size)


def is_image(data):
    return _complete_image(data[:12], data[-64:], len(data))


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


class _PendingCover:
    """One active transfer per cover, even when several CDN URLs refer to it."""

    def __init__(self, url):
        self.url = url
        self.alternate = None
        self.done = Event()


class StationArtCache:
    def __init__(self, directory, *, max_bytes=MAX_CACHE):
        self.directory = Path(directory).absolute()
        self.max_bytes = max_bytes
        self.allowed = {}
        self.generation = 0
        self.needs_prune = True
        self.lock = Lock()
        self.inflight = {}
        self.sizes = {}
        self.probed = {}
        self.last_lookup = (0, 0)

    @staticmethod
    def _verify_directory(directory):
        info = directory.lstat()
        if not stat.S_ISDIR(info.st_mode) or (
                os.name == "posix" and (info.st_uid != os.getuid() or info.st_mode & 0o077)):
            raise OSError("Station cache directory is not private.")

    def _directory(self):
        try:
            self._verify_directory(self.directory)
        except FileNotFoundError:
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
        # A preview already checked these headers. Keep those checks through
        # confirmation and edits. _path still verifies each file's version.
        self.probed = {name: version for name, version in self.probed.items() if name in keep}
        self.sizes.clear()
        # Reuse files saved by the exact-URL cache on the first upgrade.
        legacy = {hashlib.sha256(url.encode("ascii")).hexdigest() + ".station-image": name
                  for url, name in self.allowed.items()}
        for path in self.directory.iterdir():
            if not NAME.fullmatch(path.name):
                continue
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode) or not 12 <= info.st_size <= MAX_IMAGE:
                if not stat.S_ISDIR(info.st_mode):
                    path.unlink()
                continue
            if path.name not in keep:
                name = legacy.get(path.name)
                if not name or os.path.lexists(self.directory / name):
                    path.unlink()
                    continue
                path = path.replace(self.directory / name)
            self.sizes[path.name] = (info.st_mtime_ns, info.st_size)
        self._trim()

    def _trim(self):
        total = sum(size for _, size in self.sizes.values())
        if total > self.max_bytes:
            for name, (_, size) in sorted(self.sizes.items(), key=lambda item: item[1][0]):
                (self.directory / name).unlink(missing_ok=True)
                self.probed.pop(name, None)
                del self.sizes[name]
                total -= size
                if total <= self.max_bytes:
                    break

    def set_library(self, urls, *, partial=False):
        # A revision replaces the mapping, so this snapshot stays immutable.
        previous = self.allowed
        allowed = {}
        for url in urls:
            if len(allowed) >= MAX_STATIONS:
                break
            if isinstance(url, str) and url in previous:
                allowed[url] = previous[url]
            elif key := cache_key(url):
                allowed[url] = key + ".station-image"
        with self.lock:
            if self.allowed != allowed or self.generation == 0:
                # Ignore purely cosmetic URL churn for disk cleanup while
                # still invalidating outstanding requests for the old URLs.
                if not allowed or set(self.allowed.values()) != set(allowed.values()):
                    self.needs_prune = True
                self.generation += 1
                self.allowed = allowed
                self.last_lookup = (0, 0)
                # An old HTTP request may take seconds to unwind. Free its
                # waiting tiles now so they can service the new viewport.
                for transfer in self.inflight.values():
                    transfer.done.set()
            # A preview may omit later pages. Keep those covers until the
            # authoritative list arrives, even if it matches this preview.
            if partial:
                self.needs_prune = True
            elif self.needs_prune:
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

    @staticmethod
    def _file_version(info):
        # An in-place restore can preserve size and mtime. POSIX ctime
        # still changes, while a replacement normally changes the inode.
        return info.st_mtime_ns, info.st_ctime_ns, info.st_size, info.st_ino

    def _path(self, name):
        try:
            target = self.directory / name
            info = target.lstat()
            if stat.S_ISREG(info.st_mode) and 12 <= info.st_size <= MAX_IMAGE:
                # Recheck deletion/replacement, but don't reopen every unchanged
                # image every time the user refreshes or reattaches the library.
                version = self._file_version(info)
                if self.probed.get(name) != version:
                    with target.open("rb") as source:
                        header = source.read(12)
                        source.seek(max(0, info.st_size - 64))
                        if not _complete_image(header, source.read(64), info.st_size):
                            self.probed.pop(name, None)
                            return None
                    self.probed[name] = version
                return target
        except OSError:
            pass
        self.probed.pop(name, None)
        return None

    def paths(self):
        """Probe the whole active set with one directory check, including warm starts."""
        with self.lock:
            try:
                self._directory()
                paths = {url: path.as_uri() for url, name in self.allowed.items()
                         if (path := self._path(name)) is not None}
            except OSError:
                paths = {}
            self.last_lookup = (len(paths), len(self.allowed))
            return paths

    def statistics(self):
        """Return active file counts, validated bytes and the last lookup, without disk I/O."""
        # This can run on the UI thread. A cache sweep should never delay it.
        if not self.lock.acquire(blocking=False):
            return None
        try:
            names = set(self.allowed.values()).intersection(self.probed)
            total = sum(self.probed[name][2] for name in names)
            return len(names), total, *self.last_lookup
        finally:
            self.lock.release()

    def path(self, url):
        with self.lock:
            try:
                if url in self.allowed:
                    self._directory()
                    return self._path(self.allowed[url])
            except OSError:
                pass
            return None

    def invalidate(self, url):
        """A decoder can reject a file with a recognizable header."""
        with self.lock:
            name = self.allowed.get(url)
            if name:
                try:
                    self._directory()
                    (self.directory / name).unlink(missing_ok=True)
                    self.sizes.pop(name, None)
                    self.probed.pop(name, None)
                except OSError:
                    self.needs_prune = True

    def read(self, url, *, generation=None):
        """Return a disk hit only. Never wait for downloads or trigger a fetch."""
        with self.lock:
            revision = self.generation if generation is None else generation
            if revision != self.generation or url not in self.allowed:
                return b""
            target = self.directory / self.allowed[url]
        try:
            self._verify_directory(self.directory)
            info = target.lstat()
            if stat.S_ISREG(info.st_mode) and 12 <= info.st_size <= MAX_IMAGE:
                with target.open("rb") as source:
                    data = source.read(MAX_IMAGE + 1)
                # An open reader can outlive sign-out and the corresponding prune.
                if is_image(data) and self.current(revision):
                    return data
        except OSError:
            pass
        return b""

    def get(self, url, *, download=fetch_image, generation=None):
        with self.lock:
            revision = self.generation if generation is None else generation
            if revision != self.generation or url not in self.allowed:
                return b""
            # Concurrent tiles may share the same image through different CDN
            # URLs. Only the first worker goes to the network on a cold miss.
            name = self.allowed[url]
            key = revision, name
            transfer = self.inflight.get(key)
            owner = transfer is None
            if owner:
                transfer = self.inflight[key] = _PendingCover(url)
            elif url != transfer.url:
                transfer.alternate = url
        if not owner:
            transfer.done.wait()
            return self.read(url, generation=revision)
        try:
            cached = self.read(url, generation=revision)
            if cached or not self.current(revision):
                return cached
            data = download(url)
            if not is_image(data):
                # A concurrent tile can have a refreshed link for the same
                # public cover. Try at most one such link in this revision.
                with self.lock:
                    alternate = transfer.alternate if revision == self.generation else None
                if not alternate:
                    return b""
                data = download(alternate)
                if not is_image(data):
                    return b""
            with self.lock:
                if revision != self.generation:
                    return b""
                self._store(name, data)
                return data
        finally:
            with self.lock:
                self.inflight.pop(key).done.set()

    def _store(self, name, data):
        tmp = None
        try:
            self._directory()
            with tempfile.NamedTemporaryFile(dir=self.directory, delete=False) as handle:
                tmp = Path(handle.name)
                handle.write(data)
            target = self.directory / name
            os.replace(tmp, target)
            tmp = None
            # Update one entry. Scanning the directory after each download turns
            # the first run for a large library into thousands of system calls.
            info = target.lstat()
            self.sizes[name] = info.st_mtime_ns, info.st_size
            self.probed[name] = self._file_version(info)
            self._trim()
        except OSError:
            self.needs_prune = True
        finally:
            if tmp is not None:
                try:
                    tmp.unlink()
                except OSError:
                    pass
