"""Drive the real native player pipe against local station and audio fixtures."""

from dataclasses import replace
import json
import os
from pathlib import Path
import sys
import time

import native_pandora as native
from native_pandora_art import load_artwork
from native_pandora_bridge import serve
from native_pandora_pulse import APPLICATION_NAME


STATION = "ST:0:123"
NEW_STATION = "ST:0:456"
FACTORY = "SF:fixture"
AUDIO = "https://audio.p-cdn.us/fixture.mp3"
COVER = "https://dyn-images.p-cdn.com/runtime-fixture-cover.png"


class FixturePandora:
    session = None

    def __init__(self):
        self.created = False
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
        library = [(STATION, "Fixture radio")]
        if self.created:
            library.append((NEW_STATION, "New fixture radio"))
        return library

    def search_factories(self, query):
        return [(FACTORY, "New fixture radio")] if query == "Fixture artist" else []

    def select(self, station, *, create=False):
        if create and station == FACTORY:
            self.created = True
            station = NEW_STATION
        if station not in dict(self.stations()):
            raise native.PandoraError("Unexpected fixture station.")
        return native.read_item({"id": station, "current": {
            "__typename": "TrackItem", "index": 1, "audioUrl": AUDIO, "trackToken": "fixture-track",
            "interactions": ["THUMB", "SKIP"],
            "track": {"id": "TR:1", "name": "Fixture track", "duration": 2,
                      "artist": {"name": "Fixture artist"}, "album": {"name": "Fixture album"},
                      "art": {"url": COVER}},
        }})

    def rate(self, item, rating, position):
        if (item.source != STATION or item.catalog_id != "TR:1" or position != 1250
                or rating not in ("UP", "DOWN", "")):
            raise native.PandoraError("Unexpected fixture track feedback.")
        return replace(item, rating=rating)

    def event(self, name, item, position):
        if item.source in dict(self.stations()) and position == 1250:
            if name == "skip":
                return replace(item, index=item.index + 1, name="Next fixture track", track_token="next-track",
                               catalog_id="TR:2", rating="")
            if name in ("started", "paused", "progress"):
                return None
        raise native.PandoraError("Unexpected fixture playback event.")


class FixtureCoverOpener:
    def open(self, url, timeout):
        if url != COVER:
            raise ValueError("Unexpected fixture artwork URL.")
        return Path(native.__file__).with_name("micro-pandora.png").open("rb")


def artwork(url):
    return load_artwork(url, opener=FixtureCoverOpener())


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
    serve(FixturePandora(), sys.stdin, sys.stdout, render=render, artwork=artwork)
