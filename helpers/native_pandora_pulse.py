"""Locate and control a single Micro-Pandora PulseAudio stream."""

import json
import re
import subprocess
import sys


APPLICATION_NAME = "Micro-Pandora"
PULSE_NORMAL_VOLUME = 65536
MAX_INDEX = 2**32 - 2
MONITOR_NAME = re.compile(r"[A-Za-z0-9_.:-]+\.monitor")
STREAM_NAME = re.compile(rf"{APPLICATION_NAME} [a-f0-9]{{32}}")
PULSE_ERRORS = (OSError, ValueError, RecursionError, subprocess.SubprocessError)


def pulse_command(run, *arguments):
    return run(["pactl", *arguments], capture_output=True, timeout=1, check=True).stdout


def pulse_objects(run, category, *, format_args=("--format=json",)):
    entries = json.loads(pulse_command(run, *format_args, "list", category))
    return [entry for entry in entries if isinstance(entry, dict)] if isinstance(entries, list) else []


def playback_stream(run, stream_name):
    matches = []
    for entry in pulse_objects(run, "sink-inputs"):
        properties = entry.get("properties")
        if (isinstance(properties, dict) and properties.get("application.name") == APPLICATION_NAME
                and properties.get("media.name") == stream_name):
            matches.append(entry)
    if len(matches) != 1 or not valid_index(matches[0].get("index")):
        return None
    return matches[0]


def valid_index(index):
    return type(index) is int and 0 <= index <= MAX_INDEX


def stream_monitor(stream_name, *, run=subprocess.run):
    if not STREAM_NAME.fullmatch(stream_name):
        return None
    try:
        stream = playback_stream(run, stream_name)
        if not stream or not valid_index(stream.get("sink")):
            return None
        for sink in pulse_objects(run, "sinks"):
            if sink.get("index") != stream["sink"]:
                continue
            monitor = sink.get("monitor_source")
            if isinstance(monitor, str) and MONITOR_NAME.fullmatch(monitor):
                return monitor, stream["index"]
    except PULSE_ERRORS:
        pass
    return None


def pulse_volume(stream_name, target, *, run=subprocess.run):
    """Find this playback instance by its private stream name before writing."""

    try:
        entry = playback_stream(run, stream_name)
        if entry is None:
            return None
        index, channels = entry["index"], entry.get("volume")
        if not isinstance(channels, dict) or entry.get("volume_writable") is False:
            return None
        if target is not None:
            if type(target) not in (int, float) or not 0 <= target <= 1:
                return None
            percent = round(target * 100)
            pulse_command(run, "set-sink-input-volume", str(index), f"{percent}%")
            if percent and entry.get("mute") is True:
                pulse_command(run, "set-sink-input-mute", str(index), "0")
            return percent / 100
        levels = [channel["value"] for channel in channels.values()
                  if isinstance(channel, dict) and type(channel.get("value")) is int]
        if not levels:
            return None
        return 0.0 if entry.get("mute") is True else max(0.0, min(1.0, max(levels) / PULSE_NORMAL_VOLUME))
    except PULSE_ERRORS:
        return None


if __name__ == "__main__":
    route = stream_monitor(sys.argv[1]) if len(sys.argv) == 2 else None
    if route is None:
        sys.exit(1)
    print(*route)
