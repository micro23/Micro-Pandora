"""Read or adjust a single Micro-Pandora PulseAudio stream."""

import json
import subprocess


APPLICATION_NAME = "Micro-Pandora"
PULSE_NORMAL_VOLUME = 65536


def pulse_volume(stream_name, target, *, run=subprocess.run):
    """Find this playback instance by its private stream name before writing."""
    def command(*arguments):
        return run(["pactl", *arguments], capture_output=True, timeout=1, check=True).stdout

    try:
        inputs = json.loads(command("--format=json", "list", "sink-inputs"))
        if not isinstance(inputs, list):
            return None
        matches = []
        for entry in inputs:
            properties = entry.get("properties") if isinstance(entry, dict) else None
            if (isinstance(properties, dict) and properties.get("application.name") == APPLICATION_NAME
                    and properties.get("media.name") == stream_name):
                matches.append(entry)
        if len(matches) != 1:
            return None
        entry = matches[0]
        index, channels = entry.get("index"), entry.get("volume")
        if (type(index) is not int or not 0 <= index < 2**32 - 1 or not isinstance(channels, dict)
                or entry.get("volume_writable") is False):
            return None
        if target is not None:
            if type(target) not in (int, float) or not 0 <= target <= 1:
                return None
            percent = round(target * 100)
            command("set-sink-input-volume", str(index), f"{percent}%")
            if percent and entry.get("mute") is True:
                command("set-sink-input-mute", str(index), "0")
            return percent / 100
        levels = [channel["value"] for channel in channels.values()
                  if isinstance(channel, dict) and type(channel.get("value")) is int]
        if not levels:
            return None
        return 0.0 if entry.get("mute") is True else max(0.0, min(1.0, max(levels) / PULSE_NORMAL_VOLUME))
    except (OSError, ValueError, RecursionError, subprocess.SubprocessError):
        return None
