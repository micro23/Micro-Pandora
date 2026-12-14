#!/usr/bin/env python3
"""Fake the PulseAudio commands while supplying real PCM to the visualizer."""

import json
import math
import os
from pathlib import Path
import struct
import sys
import time


def stream_info():
    try:
        return json.loads(Path(os.environ["MICRO_PANDORA_AUDIO_STATE"]).read_text())
    except FileNotFoundError:
        return None


def pactl(arguments):
    if arguments == ["--format=json", "list", "sink-inputs"]:
        stream = stream_info()
        other = {"index": 42, "sink": 12, "properties": {"application.name": "Other audio"}}
        print(json.dumps([other, stream] if stream else [other]))
    elif len(arguments) == 3 and arguments[:2] == ["set-sink-input-volume", "100"]:
        percent = arguments[2].removesuffix("%")
        if not percent.isdigit() or not 0 <= int(percent) <= 100:
            sys.exit(1)
        stream = stream_info()
        stream["volume"]["mono"]["value"] = round(65536 * int(percent) / 100)
        path = Path(os.environ["MICRO_PANDORA_AUDIO_STATE"])
        stage = path.with_suffix(".volume.tmp")
        stage.write_text(json.dumps(stream))
        stage.replace(path)
    elif arguments == ["--format=json", "list", "sinks"]:
        print(json.dumps([{"index": 12, "monitor_source": "speakers.monitor"},
                          {"index": 22, "monitor_source": "headphones.monitor",
                           "properties": {"api.bluez5.codec": "sbc_xq"},
                           "sample_specification": "s16le 2ch 44100Hz"}]))
    else:
        sys.exit(1)


def parec(arguments):
    stream = stream_info()
    expected = {"--device=headphones.monitor", "--monitor-stream=" + str(stream["index"])} if stream else set()
    if not expected or not expected.issubset(arguments):
        sys.exit("The visualizer did not select the fixture playback stream.")
    pcm = b"".join(struct.pack("<hh", round(8192 * math.sin(tick * math.tau / 80)), 0) for tick in range(1280))
    try:
        for _ in range(150):
            sys.stdout.buffer.write(pcm)
            sys.stdout.buffer.flush()
            time.sleep(0.04)
    except BrokenPipeError:
        pass


if __name__ == "__main__":
    tool = Path(sys.argv[0]).name
    if tool == "pactl":
        pactl(sys.argv[1:])
    elif tool == "parec":
        parec(sys.argv[1:])
    else:
        sys.exit(1)
