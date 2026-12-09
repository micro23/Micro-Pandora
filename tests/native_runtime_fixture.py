"""Drive the real native player pipe against local station and audio fixtures."""

from dataclasses import replace
from functools import partial
import json
import os
from pathlib import Path
import re
import sys
import time
from types import SimpleNamespace

from test_native_pandora import AUDIO, COVER, ROOT, STATION, native, playback_item
from native_pandora_art import load_artwork
from native_pandora_bridge import serve
from native_pandora_pulse import APPLICATION_NAME, pulse_volume


FACTORY = "SF:0:451"
NEW_STATION = "ST:0:451"
FACTORY_NAME = "<b>Fixture station</b>"


class FixturePandora:
    session = None
    collection_updated = False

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
        stations = [(STATION, "Fixture radio")]
        if self.collection_updated:
            stations.append((NEW_STATION, "New fixture radio"))
        return stations

    def search_factories(self, query):
        if query == "discard this search":
            return [("SF:0:44", "Discarded fixture")]
        if query == "expected failure":
            raise native.PandoraError("Pandora rejected this fixture search.")
        if query == "fixture jazz":
            return [(FACTORY, FACTORY_NAME), ("SF:0:452", FACTORY_NAME)]
        raise native.PandoraError("Unexpected fixture search.")

    def select(self, station, *, create=False):
        reply = playback_item()
        if create and station == FACTORY:
            reply["id"] = NEW_STATION
            reply["current"]["track"].update(name="New fixture track", album={"name": "Fixture release"}, art={"url": COVER})
        elif station != STATION or create:
            raise native.PandoraError("Unexpected fixture station.")
        return native.read_item(reply)

    def event(self, name, item, position):
        if position != 1250:
            raise native.PandoraError("Incorrect fixture audio position.")
        if name == "started" and item.source == NEW_STATION:
            self.collection_updated = True
        if name == "skip":
            if not item.can_skip:
                raise native.PandoraError("The fixture ad cannot be skipped.")
            ad = playback_item("AudioAdItem", index=2)
            ad["current"].pop("track")
            return native.read_item(ad)
        if name not in ("started", "paused", "progress"):
            raise native.PandoraError("Unexpected fixture playback event.")

    def rate(self, item, rating, position):
        if item.source != NEW_STATION or not item.can_rate or position != 1250:
            raise native.PandoraError("Unexpected fixture rating.")
        if item.index == 1 and rating == "DOWN":
            reply = playback_item(index=3)
            reply["id"] = NEW_STATION
            reply["current"]["track"]["name"] = "Follow-on fixture track"
            return native.read_item(reply)
        if item.index == 3 and rating == "UP":
            raise native.PandoraError("A stale rating reached the next track.")
        return replace(item, rating=rating)


def render(url, progress, *, control, pulse):
    if url != AUDIO:
        raise native.PandoraError("Unexpected fixture media URL.")
    pulse.publish(control.stream_name)
    progress(1250)
    while not control.cancelled:
        time.sleep(0.02)


class FixtureCover:
    def open(self, url, *, timeout):
        assert url == COVER
        return (ROOT / "helpers/micro-pandora.png").open("rb")


def artwork(url):
    return load_artwork(url, opener=FixtureCover())


class FixturePulse:
    def __init__(self):
        self.levels = {}

    def publish(self, stream_name):
        index, _ = self.levels.setdefault(stream_name, (len(self.levels) + 100, 70))
        state = os.environ.get("MICRO_PANDORA_AUDIO_STATE")
        if state:
            target = Path(state)
            temporary = target.with_suffix(".tmp")
            temporary.write_text(json.dumps({"index": index, "sink": 22, "properties": {
                "application.name": APPLICATION_NAME, "media.name": stream_name}}))
            temporary.replace(target)

    def update(self, stream_name, target):
        assert re.fullmatch(fr"{APPLICATION_NAME} [a-f0-9]{{32}}", stream_name)
        index, level = self.levels.setdefault(stream_name, (len(self.levels) + 100, 70))

        def run(command, **_):
            if command == ["pactl", "--format=json", "list", "sink-inputs"]:
                stream = {"index": index, "properties": {"application.name": APPLICATION_NAME, "media.name": stream_name},
                          "volume": {"mono": {"value": round(level * 65536 / 100)}}}
                unrelated = {**stream, "index": 42, "properties": {**stream["properties"], "application.name": "Other player"}}
                return SimpleNamespace(stdout=json.dumps([unrelated, stream]).encode())
            assert command[:3] == ["pactl", "set-sink-input-volume", str(index)], command
            self.levels[stream_name] = index, int(command[3].rstrip("%"))
            return SimpleNamespace(stdout=b"")

        return pulse_volume(stream_name, target, run=run)


if __name__ == "__main__":
    pulse = FixturePulse()
    serve(FixturePandora(), sys.stdin, sys.stdout, render=partial(render, pulse=pulse),
          artwork=artwork, volume=pulse.update)
