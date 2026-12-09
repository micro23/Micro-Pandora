"""Drive the real native player pipe against local station and audio fixtures."""

import sys
import time

from test_native_pandora import AUDIO, STATION, native, playback_item
from native_pandora_bridge import serve


FACTORY = "SF:0:451"
NEW_STATION = "ST:0:451"
FACTORY_NAME = "<b>Fixture station</b>"


class FixturePandora:
    session = None
    collection_updated = False

    def pair(self, secret, show):
        if secret != "fixture-only":
            raise native.PandoraError("Unexpected fixture credentials.")
        show("https://www.pandora.com/activate", "FIXTURE1")
        self.session = "fixture-session"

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
            reply["current"]["track"]["name"] = "New fixture track"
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


def render(url, progress, *, control):
    if url != AUDIO:
        raise native.PandoraError("Unexpected fixture media URL.")
    progress(1250)
    while not control.cancelled:
        time.sleep(0.02)


if __name__ == "__main__":
    serve(FixturePandora(), sys.stdin, sys.stdout, render=render)
