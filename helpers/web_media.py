"""Read Chromium's exported cover and the audio stream of the dedicated web player."""

import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
from urllib.parse import unquote, urlsplit

sys.dont_write_bytecode = True
from cover_art import (cache_image, cover_backdrop_url, cover_cache_dir, cover_decoder,
                       extract_art_palette, magick, prune_cache)

MAX_INDEX = 2**32 - 2
MONITOR_NAME = re.compile(r"[A-Za-z0-9_.:-]+\.monitor")
MEDIA_ERRORS = (OSError, ValueError, RecursionError, subprocess.SubprocessError)


def browser_temp_directory():
    """Use one private directory for Chromium's exported artwork and short socket paths."""
    cache = Path(os.environ.get("XDG_CACHE_HOME", ""))
    if not cache.is_absolute():
        cache = Path.home() / ".cache"
    directory = cache / "micro-pandora/web-tmp"
    if len(os.fsencode(directory)) <= 55:
        return directory
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", ""))
    if runtime.is_absolute():
        directory = runtime / "micro-pandora-web"
        if len(os.fsencode(directory)) <= 55:
            return directory
    # Keep different long XDG profiles separate, including on hosts without a short runtime path.
    key = hashlib.sha256(os.fsencode(cache)).hexdigest()[:16]
    return Path("/tmp") / f"micro-pandora-{os.getuid()}-{key}"


def web_cover(url):
    if not isinstance(url, str) or len(url) > 8192:
        return {}
    uri = urlsplit(url)
    if uri.scheme == "https":
        # A public Pandora CDN image follows the same allowlist, redirect and raster rules as native artwork.
        from native_pandora_art import load_artwork
        return load_artwork(url)
    if uri.scheme != "file" or uri.netloc not in ("", "localhost") or uri.query or uri.fragment:
        return {}
    source = Path(unquote(uri.path))
    directory = browser_temp_directory()
    if source.parent != directory:
        return {}
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        return {}
    with os.fdopen(os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as image:
        info = os.fstat(image.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                not 0 < info.st_size <= 8 * 1024 * 1024):
            return {}
        data = image.read(8 * 1024 * 1024 + 1)
    if len(data) > 8 * 1024 * 1024:
        return {}
    cache = cover_cache_dir()
    if not cache:
        return {}
    decoder = cover_decoder(data)
    cover = cache / (hashlib.sha256(data).hexdigest() + ".cover.png")
    if not cover.is_file():
        result = magick(data, decoder, "-auto-orient", "-thumbnail", "960x960>", "-strip", "PNG32:-")
        cache_image(result.stdout, cover)
        prune_cache(cache, ".cover.png", 23, exclude=cover)
    url = cover.as_uri()
    return {"artUrl": url, "backdropUrl": cover_backdrop_url(url), "artPalette": extract_art_palette(url)}


def descendant(pid, browser, proc=Path("/proc")):
    # Pulse's process ID is usually Chrome's audio-service child.
    for _ in range(16):
        if pid == browser:
            return True
        if pid <= 1:
            break
        try:
            with (proc / str(pid) / "status").open() as status:
                pid = next((int(line.split()[1]) for line in status if line.startswith("PPid:")), 0)
        except (OSError, ValueError):
            break
    return False


def pulse(*args):
    return subprocess.run(["pactl", *args], check=True, capture_output=True, timeout=2).stdout


def playback_stream(browser):
    streams = []
    for entry in json.loads(pulse("--format=json", "list", "sink-inputs")):
        pid = str(entry.get("properties", {}).get("application.process.id", ""))
        index = entry.get("index")
        if (pid.isascii() and pid.isdigit() and 0 < len(pid) <= 10
                and type(index) is int and 0 <= index <= MAX_INDEX and descendant(int(pid), browser)):
            streams.append(entry)
    active = [entry for entry in streams if not entry.get("corked")]
    candidates = active or streams
    return candidates[0] if len(candidates) == 1 else None


def stream_monitor(entry):
    for sink in json.loads(pulse("--format=json", "list", "sinks")):
        name = sink.get("monitor_source")
        if sink.get("index") == entry.get("sink") and isinstance(name, str) and MONITOR_NAME.fullmatch(name):
            return f"{name} {entry['index']}"
    return None


def volume(entry, target=None):
    if entry.get("volume_writable") is False:
        return None
    if target is not None:
        value = float(target)
        if not 0 <= value <= 1:
            raise ValueError("Volume must be between zero and one")
        percent = round(100 * value)
        pulse("set-sink-input-volume", str(entry["index"]), f"{percent}%")
        if percent and entry.get("mute"):
            pulse("set-sink-input-mute", str(entry["index"]), "0")
        return percent / 100
    levels = [channel["value"] for channel in entry.get("volume", {}).values()
              if isinstance(channel, dict) and type(channel.get("value")) is int]
    if levels:
        return 0.0 if entry.get("mute") else max(0.0, min(1.0, max(levels) / 65536))
    return None


def main(args):
    if len(args) == 2 and args[0] == "--cover":
        try:
            cover = web_cover(args[1])
        except MEDIA_ERRORS:
            cover = {}
        print(json.dumps(cover))
        return 0
    if len(args) == 1:
        action, pid, target = "monitor", args[0], None
    elif len(args) in (2, 3) and args[0] == "--volume":
        action, pid, target = "volume", args[1], args[2] if len(args) == 3 else None
    else:
        return 2
    if not re.fullmatch(r"[1-9][0-9]{0,9}", pid):
        return 2
    entry = playback_stream(int(pid))
    if entry is None:
        return 1
    result = stream_monitor(entry) if action == "monitor" else volume(entry, target)
    if result is None:
        return 1
    print(result)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except MEDIA_ERRORS:
        sys.exit(1)
