"""Private launch snapshot. Only a restored device can use its own station rows."""
import hmac
import json
import os
from pathlib import Path
import stat
import tempfile

from station_art_cache import MAX_STATIONS, StationArtCache, cache_key, public_url


MAX_BYTES = 2 * 1024 * 1024


def _image(url):
    # Never persist query credentials. Reuse an unsigned path only when it
    # resolves to exactly the same local artwork as the original URL.
    if not public_url(url):
        return ""
    path = url.split("?", 1)[0].split("#", 1)[0]
    return path if path == url or cache_key(path) == cache_key(url) else ""


def _tag(device, data):
    # The device is a fresh random UUID on each login, stable through token
    # renewal. It remains in secure storage, never in this cache.
    return hmac.digest(device.encode(), b"stations-v1\0" + data, "sha256")


def _read(path, device):
    StationArtCache._verify_directory(path.parent)
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or not 32 < info.st_size <= MAX_BYTES:
        return None
    with path.open("rb") as f:
        raw = f.read(MAX_BYTES + 1)
    if len(raw) == info.st_size and hmac.compare_digest(raw[:32], _tag(device, raw[32:])):
        return raw[32:]


def read(path, device):
    try:
        data = _read(Path(path), device)
        if data:
            rows = json.loads(data)
            if isinstance(rows, list) and 0 < len(rows) <= MAX_STATIONS:
                return rows
    except (OSError, ValueError, RecursionError):
        pass
    return None


def clear(path, device):
    try:
        path = Path(path)
        if _read(path, device):
            path.unlink()
    except OSError:
        pass


def save(path, device, rows, ids, images, locked):
    path = Path(path)
    temp = None
    try:
        if not rows:
            clear(path, device)
            return
        records = [[key, ids[key], name, _image(images.get(key)), key in locked]
                   for key, name in rows]
        data = json.dumps(records, ensure_ascii=False, separators=(",", ":")).encode()
        if len(data) + 32 > MAX_BYTES or len(records) > MAX_STATIONS:
            clear(path, device)
            return
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        StationArtCache._verify_directory(path.parent)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
            temp = Path(f.name)
            f.write(_tag(device, data))
            f.write(data)
        temp.replace(path)
    except (OSError, ValueError):
        pass  # A full disk must never block playback or a fresh station list.
    finally:
        if temp:
            try:
                temp.unlink(missing_ok=True)
            except OSError:
                pass
