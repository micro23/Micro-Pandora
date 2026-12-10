#!/usr/bin/env python3
"""Store Micro-Pandora station pins without loading a playback backend."""

from contextlib import contextmanager, suppress
import fcntl
import json
import os
from pathlib import Path
import sys
import tempfile


PINS_DIRECTORY = Path.home() / ".config/omarchy"
PINS_FILES = {
    "--native": PINS_DIRECTORY / "micro-pandora-native-pins.json",
    "--pithos": PINS_DIRECTORY / "omapandora-pins.json",
}
MAX_PINS_BYTES = 256 * 1024


def read_json(raw):
    if len(raw) > MAX_PINS_BYTES:
        raise ValueError("Pin list too large.")
    return json.loads(raw)


def read_pins(path):
    try:
        with path.open("rb") as handle:
            raw = handle.read(MAX_PINS_BYTES + 1)
        pins = read_json(raw) if raw.strip() else []
        if len(raw) > MAX_PINS_BYTES or not isinstance(pins, list):
            raise ValueError("Expected a bounded JSON array.")
    except FileNotFoundError:
        return []
    except (OSError, ValueError, RecursionError) as error:
        raise ValueError(f"{path} could not be read, so it was not replaced") from error
    return pins


@contextmanager
def locked(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path.with_name(f".{path.name}.lock"), os.O_NOFOLLOW | os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(fd, "rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def write_pins(path, pins):
    raw = json.dumps(pins, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if len(raw) > MAX_PINS_BYTES:
        raise ValueError("Pin list too large.")
    fd, temporary = tempfile.mkstemp(prefix=".omapandora-pins-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(raw)
        os.replace(temporary, path)
    except BaseException:
        with suppress(OSError):
            os.unlink(temporary)
        raise


def replace_pins(path, pins):
    """Support callers of the original whole-list save command."""
    if not isinstance(pins, list):
        raise ValueError("Pin list must be a JSON array.")
    with locked(path):
        read_pins(path)
        write_pins(path, pins)


def pin_path(pin):
    if isinstance(pin, dict):
        return pin.get("path")
    return pin


def set_pin(path, change):
    if not isinstance(change, dict) or type(change.get("pinned")) is not bool:
        raise ValueError("Invalid station pin change.")
    pin = {key: change.get(key) for key in ("path", "name", "id")}
    if (not all(isinstance(value, str) and len(value) <= 1024 for value in pin.values())
            or not pin["path"] or any(ord(char) < 32 for char in pin["path"])):
        raise ValueError("Invalid station pin.")
    with locked(path):
        pins = read_pins(path)
        if change["pinned"]:
            if not any(pin_path(saved) == pin["path"] for saved in pins):
                pins.append(pin)
                write_pins(path, pins)
        else:
            kept = [saved for saved in pins if pin_path(saved) != pin["path"]]
            if kept != pins:
                write_pins(path, kept)
            pins = kept
        return pins


def remove_deleted(path, ids):
    if not path.is_file():
        return
    with locked(path):
        pins = read_pins(path)
        kept = [pin for pin in pins if not isinstance(pin, dict) or str(pin.get("id")) not in ids]
        if kept != pins:
            write_pins(path, kept)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2 or sys.argv[1] not in PINS_FILES:
            sys.exit("Choose --native or --pithos.")
        change = read_json(sys.stdin.buffer.read(MAX_PINS_BYTES + 1))
        print(json.dumps({"pins": set_pin(PINS_FILES[sys.argv[1]], change)}))
    except (OSError, ValueError, RecursionError) as error:
        sys.exit(str(error))
