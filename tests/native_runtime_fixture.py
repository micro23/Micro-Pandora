"""Drive the real native player pipe against local station and audio fixtures."""

import sys
import time

from test_native_pandora import AUDIO, STATION, native, playback_item
from native_pandora_bridge import serve


class FixturePandora:
    session = None

    def pair(self, secret, show):
        if secret != "fixture-only":
            raise native.PandoraError("Unexpected fixture credentials.")
        show("https://www.pandora.com/activate", "FIXTURE1")
        self.session = "fixture-session"

    def stations(self):
        return [(STATION, "Fixture radio")]

    def select(self, station):
        if station != STATION:
            raise native.PandoraError("Unexpected fixture station.")
        return native.read_item(playback_item())

    def event(self, name, item, position):
        if position != 1250:
            raise native.PandoraError("Incorrect fixture audio position.")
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
