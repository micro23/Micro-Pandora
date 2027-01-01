"""Offline Qt decoder and network handoff tests, run after stage.py."""
from io import BytesIO
from pathlib import Path
from subprocess import check_output
import sys
from threading import Event, Thread
from time import monotonic, sleep
from types import SimpleNamespace
from unittest.mock import patch

from PySide6.QtMultimedia import QMediaTimeRange

from PySide6.QtWidgets import QApplication

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build/app"))
import audio


def verify_buffer_ranges():
    ranges = QMediaTimeRange()
    ranges.addInterval(0, 500)
    ranges.addInterval(1500, 5250)
    metadata = SimpleNamespace(stringValue=lambda key: "Unspecified")
    player = SimpleNamespace(bufferedTimeRange=lambda: ranges, metaData=lambda: metadata)
    for at, expected in ((0, ["Buffered ahead · 0.5 s"]), (600, []),
                         (1750, ["Buffered ahead · 3.5 s"]), (6000, [])):
        player.position = lambda: at
        assert audio.AudioEngine.stream_details(SimpleNamespace(player=player)) == expected
    print("Qt buffered intervals, gaps and unavailable codec passed")


class Response(BytesIO):
    def __init__(self, data, stop_after=None, *, truncate=False):
        super().__init__(data)
        self.expected = len(data)
        self.stop_after = stop_after
        self.truncate = truncate
        self.blocked = Event()
        self.resume = Event()

    @property
    def length(self):
        return self.expected - self.tell()

    def read1(self, count):
        if self.stop_after and self.tell() >= self.stop_after:
            self.blocked.set()
            if not self.resume.wait(30):
                raise TimeoutError("Fixture stalled")
            if self.truncate:
                return b""
        return self.read(count)


def verify_abandoned_download():
    # A decoder can reject the header before the rest of the file arrives.
    # Stop reading immediately and never retry a bad codec as a Wi-Fi failure.
    for timeout in (False, True):
        track = audio.Track(None)
        engine = SimpleNamespace(track=track, source=None)
        response = Response(bytes(1024 * 1024))

        def reject():
            audio.AudioEngine.finish(engine, track, True)

        if timeout:
            def delayed_read(count):
                if response.tell() >= 192 * 1024:
                    reject()
                    raise TimeoutError("late read failure")
                return response.read(count)
            response.read1 = delayed_read
        track.start_feed = lambda feed: None if timeout else reject()
        with patch.object(audio, "media_url", return_value="fixture"), patch.object(audio, "build_opener") as opener:
            opener.return_value.open.return_value = response
            data = audio.download("https://fixture.invalid/", track)
        assert track.failed and track.done.is_set() and response.closed
        assert not data and track.feed.closed
        assert track.download_progress.received == 192 * 1024

    track = audio.Track(None)
    track.cancelled = True
    with patch.object(audio, "build_opener") as opener:
        assert audio.download("https://fixture.invalid/", track) == b""
        opener.assert_not_called()
    print("Cancelled and decoder-rejected tracks stop before downloading the tail")


def verify():
    app = QApplication([])
    engine = audio.AudioEngine()
    engine.output.setMuted(True)
    tone = check_output(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi",
                         "-i", "sine=frequency=300:duration=45", "-b:a", "192k", "-f", "mp3", "pipe:1"])
    track = audio.Track(engine)
    positions, errors = [], []

    def pump(condition):
        deadline = monotonic() + 20
        while not condition():
            app.processEvents()
            assert monotonic() < deadline, (len(positions), errors, track.failed)
            sleep(0.01)

    def start(response):
        def render():
            try:
                with patch.object(audio, "media_url", return_value="fixture"), patch.object(audio, "build_opener") as opener:
                    opener.return_value.open.return_value = response
                    engine.render("https://fixture.invalid/", positions.append, control=track)
            except Exception as error:
                errors.append(error)
        worker = Thread(target=render, daemon=True)
        worker.start()
        return worker

    first = Response(tone, 384 * 1024, truncate=True)
    worker = start(first)
    try:
        pump(lambda: first.blocked.is_set() and len(positions) >= 4)
        assert len(track.feed.content) < len(tone) and not track.failed
        details = engine.stream_details()
        assert all("://" not in line and "fixture" not in line for line in details)
        assert any(line.startswith("Audio codec · ") for line in details), details
        print("Qt stream details", details)
        progress = track.download_progress
        assert progress.received == len(track.feed.content) and progress.expected == len(tone)
        assert progress.first_ms is not None and "://" not in progress.describe()
        track.set_paused(True)
        pump(lambda: engine.player.playbackState() == engine.player.PlaybackState.PausedState)
        track.set_paused(False)
        pump(lambda: positions[-1] >= 900)
        first.resume.set()
        pump(lambda: not worker.is_alive() and engine.player is None)
        assert engine.stream_details() == []
        assert len(errors) == 1 and isinstance(errors.pop(), audio.ConnectionUnavailable)
        assert not track.done.is_set()
        previous = track.resume_ms
        assert previous >= 900, previous
        positions.clear()
        second = Response(tone, 384 * 1024)
        worker = start(second)
        pump(lambda: second.blocked.is_set() and len(positions) >= 3)
        assert positions[0] >= previous - 100, (positions[:3], previous)
        assert positions[-1] > positions[0]
        assert track.download_progress is not progress
        track.stop()
        pump(lambda: engine.player is None)
        second.resume.set()
        pump(lambda: not worker.is_alive())
        assert not errors and not track.failed
        print("Early audio, pause, truncated response, position recovery and cancellation passed")
    finally:
        track.stop()
        first.resume.set()
        if "second" in locals():
            second.resume.set()
        engine.release()
        worker.join(timeout=2)
        app.processEvents()


if __name__ == "__main__":
    verify_buffer_ranges()
    verify_abandoned_download()
    verify()
