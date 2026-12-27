"""Muted Qt radio decoder check. Run after stage.py with ffmpeg on PATH."""

from pathlib import Path
import subprocess
import sys
import tempfile
from threading import Event, Thread
from time import monotonic
from unittest.mock import patch

from PySide6.QtCore import QUrl
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

from stage import STAGE

sys.path.insert(0, str(STAGE))
import audio
from native_pandora import ConnectionUnavailable


def until(predicate):
    deadline = monotonic() + 15
    while not predicate():
        assert monotonic() < deadline, "No decoded audio or transport response"
        QTest.qWait(20)


def check(app, port):
    engine = audio.AudioEngine()
    assert engine._output is None
    cancelled = audio.Track(engine)
    cancelled.stop()
    engine.prepareOutput.emit(cancelled)
    app.processEvents()
    assert engine._output is None

    # While a simulated first download is still blocked, Qt can prepare
    # the device on the GUI thread. Cancelling must leave no active player.
    gate, entered = Event(), Event()
    def download(url, control):
        entered.set()
        gate.wait(10)
        return b""

    first = audio.Track(engine)
    worker = Thread(target=engine.render, args=("https://fixture.invalid/track", lambda ms: None),
                    kwargs={"control": first}, daemon=True)
    with patch.object(audio, "download", download):
        try:
            worker.start()
            until(lambda: entered.is_set() and engine._output is not None)
            assert worker.is_alive() and engine.player is None
            engine.output.setMuted(True)
        finally:
            first.stop()
            gate.set()
            worker.join(timeout=2)
    app.processEvents()
    assert not worker.is_alive() and engine.player is None
    print("Output prepared during the first download, cancelled playback stayed idle")
    bands = []
    engine.spectrum.connect(bands.append)
    engine.capture = True
    for name in ("radio.m3u8", "radio.mp3"):
        bands.clear()
        tags = []
        engine.radio_tags = lambda owner, info: tags.append(info) if owner is track else None
        url = "https://fixture.invalid/" + name
        routed = QUrl(f"http://127.0.0.1:{port}/{name}")
        track = audio.Track(engine)
        ticks = []
        errors = []

        def play():
            try:
                engine.render_live(url, ticks.append, control=track)
            except ConnectionUnavailable as error:
                errors.append(str(error))

        # Only replace the fixture URL at the decoder boundary. Both the
        # HTTPS check and the real audio-buffer progress callback run.
        with patch.object(audio, "QUrl", lambda value="": routed if value == url else QUrl(value)):
            worker = Thread(target=play, daemon=True)
            try:
                worker.start()
                until(lambda: len(ticks) >= 2 or errors)
                assert ticks and not errors, errors
                until(lambda: bands and any(int(n) for row in bands for n in row.split(";") if n))
                if name.endswith("mp3"):
                    assert ("Station fixture", "Fixture artist") in tags, tags
                track.set_paused(True)
                until(lambda: engine.player.source().isEmpty())
                count = len(ticks)
                QTest.qWait(350)
                assert count == len(ticks) and not engine.live_timeout.isActive()
                track.set_paused(False)
                until(lambda: len(ticks) > count or errors)
                assert not errors and engine.live_timeout.isActive()
                # A dropped connection must reach the bridge as an interruption.
                engine.live_stalled()
                until(lambda: not worker.is_alive())
                assert errors and not engine.player
                print(name, "decoded, paused, reopened and reported a stall")
            finally:
                track.stop()
                worker.join(timeout=2)
                engine.release()
                app.processEvents()


if __name__ == "__main__":
    app = QApplication(sys.argv)
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi",
                        "-i", "sine=frequency=220:duration=10", "-c:a", "aac", "-hls_time", "1",
                        "-hls_list_size", "0", "radio.m3u8",
                        "-metadata", "title=Station fixture", "-metadata", "artist=Fixture artist",
                        "radio.mp3"], check=True, cwd=temp)
        # Qt can wait for its demuxer while holding the Python GIL during a
        # pause. Keep the local HTTP server independent, like a broadcaster.
        serve = """
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
with ThreadingHTTPServer(("127.0.0.1", 0), SimpleHTTPRequestHandler) as server:
    print(server.server_port, flush=True)
    server.serve_forever()
"""
        with subprocess.Popen([sys.executable, "-I", "-c", serve], cwd=temp,
                              stdout=subprocess.PIPE, text=True) as server:
            try:
                check(app, int(server.stdout.readline()))
            finally:
                server.terminate()
