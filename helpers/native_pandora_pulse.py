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


def pulse_objects(run, category):
    entries = json.loads(pulse_command(run, "--format=json", "list", category))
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


def stream_route(stream_name, run):
    if not STREAM_NAME.fullmatch(stream_name):
        return None
    try:
        stream = playback_stream(run, stream_name)
        if not stream or not valid_index(stream.get("sink")):
            return None
        for sink in pulse_objects(run, "sinks"):
            if sink.get("index") != stream["sink"]:
                continue
            return stream, sink
    except PULSE_ERRORS:
        pass
    return None


def stream_monitor(stream_name, *, run=subprocess.run):
    route = stream_route(stream_name, run)
    if route:
        stream, sink = route
        monitor = sink.get("monitor_source")
        if isinstance(monitor, str) and MONITOR_NAME.fullmatch(monitor):
            return monitor, stream["index"]
    return None


def silent_level(entry):
    channels = entry.get("volume")
    return isinstance(channels, dict) and bool(channels) and all(
        isinstance(channel, dict) and channel.get("value") == 0 for channel in channels.values())


def output_quality(stream_name, *, run=subprocess.run):
    """Describe the sink actually playing this song, even if the default differs."""
    route = stream_route(stream_name, run)
    if not route:
        return ""
    stream, sink = route
    props = sink.get("properties")
    codec = props.get("api.bluez5.codec") if isinstance(props, dict) else None
    labels = []
    device = sink.get("description")
    if isinstance(device, str) and device.strip():
        labels.append(" ".join(device.split())[:80])
    if isinstance(codec, str) and re.fullmatch(r"[A-Za-z0-9_-]{1,32}", codec):
        labels.append(codec.upper().replace("_", "-"))
    rate = re.search(r"\b([0-9]{4,6})\s*Hz\b", str(sink.get("sample_specification", "")), re.I)
    if rate:
        labels.append(f"{int(rate[1]) / 1000:g} kHz")
    notices = []
    if stream.get("mute") is True or silent_level(stream):
        notices.append("Micro-Pandora is muted or at zero volume.")
    if sink.get("mute") is True or silent_level(sink):
        notices.append("The desktop output is muted or at zero volume.")
    if sink.get("name") == "auto_null":
        notices.append("No audio device is available. Select an output in Omarchy.")
    elif sink.get("state") == "SUSPENDED" and stream.get("corked") is False:
        notices.append("The desktop output is suspended.")
    if sink.get("name"):
        try:
            default = pulse_command(run, "get-default-sink").decode("utf-8").strip()
            if default and default != sink["name"]:
                notices.append("This song is using a different output from the desktop default.")
        except PULSE_ERRORS:
            pass
    return "\n".join(filter(None, [" · ".join(labels), *notices]))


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
    if len(sys.argv) == 3 and sys.argv[1] == "--quality":
        print(output_quality(sys.argv[2]))
        sys.exit(0)
    route = stream_monitor(sys.argv[1]) if len(sys.argv) == 2 else None
    if route is None:
        sys.exit(1)
    print(*route)
