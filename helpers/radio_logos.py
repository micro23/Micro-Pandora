"""On-demand, private disk cache for public radio station artwork."""
from collections import OrderedDict
from contextlib import closing, suppress
from hashlib import sha256
from http.client import HTTPException, HTTPSConnection
from io import BytesIO
from ipaddress import ip_address
import os
import json
from functools import lru_cache
from pathlib import Path
import socket
import ssl
import stat
import struct
from threading import Event, RLock
from time import monotonic
from urllib.parse import urljoin, urlsplit

from cover_art import cache_image, cover_decoder
from live_radio import allowed_logo, allowed_logo_redirect
from station_art_cache import MAX_IMAGE, NAME


MAX_BYTES = 24 * 1024 * 1024
MAX_FILES = 256
DEADLINE = 8
RETRY_AFTER = 90


def _timeout(deadline):
    remaining = deadline - monotonic()
    if remaining <= 0:
        raise TimeoutError
    return min(4, remaining)


class _LogoConnection(HTTPSConnection):
    """Connect to the checked IP directly while retaining the HTTPS hostname."""

    def __init__(self, host, deadline):
        self.deadline = deadline
        self.tls = ssl.create_default_context()
        super().__init__(host, 443, timeout=_timeout(deadline), context=self.tls)

    def connect(self):
        for family, kind, proto, _, address in socket.getaddrinfo(self.host, 443, type=socket.SOCK_STREAM):
            ip = ip_address(address[0])
            if not ip.is_global or ip.is_multicast or ip.is_reserved:
                continue
            with socket.socket(family, kind, proto) as raw:
                raw.settimeout(_timeout(self.deadline))
                try:
                    raw.connect(address)
                except OSError:
                    continue
                raw.settimeout(_timeout(self.deadline))
                self.sock = self.tls.wrap_socket(raw, server_hostname=self.host)
                return
        raise OSError("No public address for this station logo.")


def _download(url):
    # Direct HTTPS only. No proxy settings, cookies, session or authentication.
    deadline = monotonic() + DEADLINE
    origin = url
    for hop in range(4):
        if not allowed_logo(url) and not (hop == 1 and allowed_logo_redirect(origin, url)):
            return b""
        parts = urlsplit(url)
        request = parts.path or "/"
        if parts.query:
            # Only an approved, same-host CDN redirect can carry a query.
            # Never persist the transient address or copy it to another hop.
            request += "?" + parts.query
        elif parts.hostname == "i.iheart.com" and request.startswith("/v3/catalog/live/"):
            request += "?ops=ratio%281%2C1%29%2Cscale%28498%2C0%29&cacheable=true"
        with closing(_LogoConnection(parts.hostname, deadline)) as connection:
            connection.request("GET", request, headers={
                "Accept": "image/png, image/jpeg, image/webp", "Connection": "close"})
            with connection.getresponse() as response:
                if response.status in (301, 302, 303, 307, 308):
                    location = response.getheader("Location")
                    if not location:
                        return b""
                    url = urljoin(url, location)
                    continue
                if response.status != 200 or (response.length is not None and response.length > MAX_IMAGE):
                    return b""
                data = bytearray()
                while len(data) <= MAX_IMAGE:
                    _timeout(deadline)
                    part = response.read1(min(65536, MAX_IMAGE + 1 - len(data)))
                    if not part:
                        return b"" if response.length else bytes(data)
                    data.extend(part)
                return b""
    return b""


def _valid_image(source):
    # Reject unbounded decode dimensions before a platform renderer sees
    # the bytes. On a cold cache hit read headers only, skipping EXIF blocks.
    signature = source.read(12)
    decoder = cover_decoder(signature)
    if decoder == "PNG:-[0]":
        if signature[8:] != b"\0\0\0\r" or source.read(4) != b"IHDR":
            return False
        width, height = struct.unpack(">II", source.read(8))
        source.seek(-12, os.SEEK_END)
        if source.read(12) != b"\0\0\0\0IEND\xaeB\x60\x82":
            return False
    elif decoder == "WEBP:-[0]":
        chunk = source.read(18)
        if len(chunk) < 18 or source.seek(0, os.SEEK_END) != int.from_bytes(signature[4:8], "little") + 8:
            return False
        if chunk.startswith(b"VP8X") and not chunk[8] & 2:  # Reject animation.
            width = 1 + int.from_bytes(chunk[12:15], "little")
            height = 1 + int.from_bytes(chunk[15:18], "little")
        elif chunk.startswith(b"VP8L") and chunk[8] == 0x2f:
            bits = int.from_bytes(chunk[9:13], "little")
            width, height = 1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff)
        elif chunk.startswith(b"VP8 ") and chunk[11:14] == b"\x9d\x01\x2a":
            width, height = (n & 0x3fff for n in struct.unpack("<HH", chunk[14:18]))
        else:
            return False
    elif decoder == "JPEG:-[0]":
        source.seek(-2, os.SEEK_END)
        if source.read(2) != b"\xff\xd9":
            return False
        source.seek(2)
        for _ in range(64):
            prefix, marker, length = struct.unpack(">BBH", source.read(4))
            if prefix != 255 or length < 2 or marker in (0xDA, 0xD9):
                return False
            if marker in (0xC0, 0xC1, 0xC2):
                if length < 8:
                    return False
                _, height, width = struct.unpack(">BHH", source.read(5))
                break
            source.seek(length - 2, os.SEEK_CUR)
        else:
            return False
    else:
        return False
    return 0 < min(width, height) and max(width, height) <= 4096 and width * height <= 8_388_608


@lru_cache(maxsize=1)
def packaged_marks():
    """Only public station artwork shipped with the app, keyed by catalog URL."""
    from pkgutil import get_data
    for directory in ("assets/radio_marks", "radio_marks"):
        try:
            file = Path(__file__).parent / directory / "index.json"
            if file.is_file():
                raw = file.read_bytes()
            elif directory == "radio_marks":
                # Packaged Android resources use the Python archive loader.
                raw = get_data(__name__, directory + "/index.json")
            else:
                continue
            if raw:
                names = json.loads(raw)
                if isinstance(names, dict):
                    return directory, names
        except (ValueError, OSError, ImportError, NotImplementedError, AttributeError):
            continue
    return "", {}


def packaged_mark(url):
    directory, index = packaged_marks()
    name = index.get(sha256(url.encode("ascii")).hexdigest())
    if name and Path(name).name == name and name.endswith((".jpg", ".png", ".webp")):
        return directory + "/" + name
    return ""


class RadioLogos:
    def __init__(self, directory, *, bundled=False):
        self.bundled = bundled
        self.directory = Path(directory).absolute()
        self.lock = RLock()
        self.pending = {}
        self.retry = OrderedDict()
        self.checked = OrderedDict()

    def _private(self):
        info = self.directory.lstat()
        if not stat.S_ISDIR(info.st_mode) or (
                os.name == "posix" and (info.st_uid != os.getuid() or info.st_mode & 0o077)):
            raise OSError("Invalid radio logo directory.")

    def _path(self, url):
        return self.directory / (sha256(url.encode("ascii")).hexdigest() + ".station-image")

    def local(self, url):
        """Look up a local file without creating a directory or waiting on network I/O."""
        if not allowed_logo(url):
            return None
        if self.bundled:
            asset = packaged_mark(url)
            if asset:
                path = Path(__file__).parent / asset
                if path.is_file():
                    return path.absolute()
        target = self._path(url)
        with self.lock, suppress(OSError, ValueError, struct.error):
            self._private()
            info = target.lstat()
            if not stat.S_ISREG(info.st_mode) or not 12 <= info.st_size <= MAX_IMAGE:
                return None
            version = (info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns)
            if self.checked.get(target) != version:
                with target.open("rb") as source:
                    if not _valid_image(source):
                        return None
                self.checked[target] = version
                if len(self.checked) > MAX_FILES:
                    self.checked.popitem(last=False)
            return target
        return None

    def _defer(self, target):
        self.retry[target] = monotonic() + RETRY_AFTER
        self.retry.move_to_end(target)
        if len(self.retry) > MAX_FILES:
            self.retry.popitem(last=False)

    def invalidate(self, url):
        """A full decoder can reject an image even after a valid header."""
        if not allowed_logo(url):
            return
        target = self._path(url)
        with self.lock, suppress(OSError):
            self.checked.pop(target, None)
            self._defer(target)
            self._private()
            target.unlink(missing_ok=True)

    def _store(self, target, data):
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        self._private()
        target.unlink(missing_ok=True)  # Replace a corrupt file or a symbolic link.
        entries = []
        total = len(data)
        for file in self.directory.iterdir():
            if NAME.fullmatch(file.name):
                info = file.lstat()
                if stat.S_ISREG(info.st_mode):
                    total += info.st_size
                    entries.append((info.st_mtime_ns, file, info.st_size))
        entries.sort(reverse=True)
        while len(entries) >= MAX_FILES or total > MAX_BYTES:
            _, stale, size = entries.pop()
            stale.unlink(missing_ok=True)
            self.checked.pop(stale, None)
            total -= size
        cache_image(data, target)

    def fetch(self, url):
        """Worker-only. Concurrent requests share one download and retry deadline."""
        if not allowed_logo(url):
            return None
        target = self._path(url)
        with self.lock:
            cached = self.local(url)
            if cached or self.retry.get(target, 0) > monotonic():
                return cached
            pending = self.pending.get(target)
            if pending is None:
                self.pending[target] = Event()
        if pending is not None:
            pending.wait(DEADLINE + 1)
            return self.local(url)
        result = None
        try:
            data = _download(url)
            if 12 <= len(data) <= min(MAX_IMAGE, MAX_BYTES) and _valid_image(BytesIO(data)):
                with self.lock:
                    self._store(target, data)
                    result = self.local(url)
        except (OSError, ValueError, HTTPException, struct.error):
            pass
        finally:
            with self.lock:
                if result is None:
                    self._defer(target)
                else:
                    self.retry.pop(target, None)
                self.pending.pop(target).set()
        return result
