"""Drive the real native player pipe against local station and audio fixtures."""

import json
import os
from pathlib import Path
import sys
import time

import native_pandora as native
from native_pandora_bridge import serve
from native_pandora_pulse import APPLICATION_NAME


STATION = "ST:0:123"
AUDIO = "https://audio.p-cdn.us/fixture.mp3"


class FixturePandora:
    session = None

    def __init__(self):
        self.saved = Path(os.environ["MICRO_PANDORA_AUDIO_STATE"]).with_name("fixture-signed-in")

    def pair(self, secret, show):
        if secret is not None:
            raise native.PandoraError("The sign-in screen provided an application secret.")
        show("https://www.pandora.com/activate?code=FIXTURE1", "FIXTURE1")
        time.sleep(0.18)
        self.saved.touch()
        self.session = "fixture-session"

    def restore(self):
        if not self.saved.is_file():
            return False
        self.session = "fixture-session"
        return True

    def sign_out(self):
        self.saved.unlink(missing_ok=True)
        self.session = None

    def stations(self):
        return [(STATION, "Fixture radio")]

    def select(self, station):
        if station != STATION:
            raise native.PandoraError("Unexpected fixture station.")
        return native.read_item({"id": STATION, "current": {
            "__typename": "TrackItem", "index": 1, "audioUrl": AUDIO, "trackToken": "fixture-track",
            "track": {"id": "TR:1", "name": "Fixture track", "duration": 2},
        }})

    def event(self, name, item, position):
        if name not in ("started", "paused", "progress") or item.source != STATION or position != 1250:
            raise native.PandoraError("Unexpected fixture playback event.")


def render(url, progress, *, control):
    if url != AUDIO:
        raise native.PandoraError("Unexpected fixture media URL.")
    state = {"index": 100, "sink": 22, "volume": {"mono": {"value": 45875}},
             "properties": {"application.name": APPLICATION_NAME, "media.name": control.stream_name}}
    path = Path(os.environ["MICRO_PANDORA_AUDIO_STATE"])
    stage = path.with_suffix(".tmp")
    stage.write_text(json.dumps(state))
    stage.replace(path)
    progress(1250)
    while not control.cancelled:
        time.sleep(0.02)


if __name__ == "__main__":
    serve(FixturePandora(), sys.stdin, sys.stdout, render=render)
