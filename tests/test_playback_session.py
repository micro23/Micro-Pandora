"""Exercise the disposable UI links and the native player's reconnect deadline."""

from contextlib import nullcontext
import io
import json
import os
from pathlib import Path
import select
import stat
import subprocess
import sys
import tempfile
from threading import Event, Thread
import time
import unittest
from unittest.mock import Mock, patch

if os.name != "posix":
    raise unittest.SkipTest("The Quickshell player uses POSIX named pipes")

import fcntl
from test_native_pandora import AUDIO, ROOT, STATION, fixture_audio, playback_item
from test_rest_session import TOKEN, head, response
from native_pandora import render_audio
from native_pandora_bridge import serve
from native_pandora_link import PlayerSession, TOKEN_SIZE, open_pipe, runtime_dir
from native_pandora_rest import DirectPandora
from native_pandora_session import SavedSession


# The real Omarchy helper takes its process lock on the attach FIFO.
# macOS supports FIFOs but rejects flock on them with ENOTSUP.
linux_link = unittest.skipUnless(sys.platform.startswith("linux"), "Omarchy requires Linux FIFO locking")


class PlaybackSessionTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.root), "XDG_CACHE_HOME": str(self.root)}))

    def test_private_directory_and_pipe_types(self):
        directory = runtime_dir()
        self.assertEqual(stat.S_IMODE(directory.stat().st_mode), 0o700)
        path = directory / "attach"
        path.write_text("existing file")
        with self.assertRaises(ValueError):
            open_pipe(path, os.O_RDWR)
        self.assertEqual(path.read_text(), "existing file")
        path.unlink()
        path.symlink_to(self.root)
        with self.assertRaises(OSError):
            open_pipe(path, os.O_RDONLY)
        directory.chmod(0o755)
        with self.assertRaises(ValueError):
            runtime_dir()

    def link(self):
        process = subprocess.Popen([sys.executable, "-ISB", ROOT / "helpers/native_pandora_link.py"],
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
        self.addCleanup(self.disconnect, process)
        return process

    def disconnect(self, process):
        if process.poll() is None:
            process.kill()
        process.wait(timeout=3)
        process.stdin.close()
        process.stdout.close()

    def read(self, process):
        self.assertTrue(select.select([process.stdout], [], [], 3)[0], "No player snapshot")
        line = process.stdout.readline()
        self.assertTrue(line, "Player link closed unexpectedly")
        return json.loads(line)

    def make_session(self, *, lock=True):
        directory = runtime_dir()
        listener = directory / "attach"
        os.mkfifo(listener, 0o600)
        fd = open_pipe(listener, os.O_RDWR)
        self.addCleanup(os.close, fd)
        if lock:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        session = PlayerSession(fd, timeout=0.7)
        self.addCleanup(session.attach, None)
        return session

    def test_frozen_ui_does_not_block_audio_or_lose_the_connection(self):
        # This in-process test uses only the output stream. No other process
        # attaches to the listener, so we can also run it without FIFO locks.
        session = self.make_session(lock=sys.platform.startswith("linux"))
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        os.set_blocking(writer, False)
        # Fill the entire pipe before the song starts and keep it blocked
        # for the duration of the song, like a frozen Quickshell process.
        if sys.platform.startswith("linux"):
            capacity = fcntl.fcntl(writer, fcntl.F_SETPIPE_SZ, 4096)
            self.assertEqual(os.write(writer, b"." * capacity), capacity)
        else:
            capacity = 0
            for block in (b"." * 4096, b"."):
                try:
                    while True:
                        capacity += os.write(writer, block)
                except BlockingIOError:
                    pass
            self.assertGreater(capacity, 0)
        session.attach(writer)
        opener = Mock()
        opener.open.return_value = io.BytesIO(fixture_audio(4.2))
        times = []

        def progress(position):
            start = time.monotonic()
            session.send(str(position), replaceable=True)
            times.append((position, time.monotonic() - start))

        session.send("initial")
        render_audio(AUDIO, progress, opener=opener, output=("null", "-"))
        session.send("complete")
        self.assertGreaterEqual(times[-1][0], 4000)
        self.assertLess(max(delay for _, delay in times), 0.5)
        self.assertEqual(os.read(reader, capacity), b"." * capacity)
        received = b""
        while not received.endswith(b"complete\n"):
            self.assertTrue(select.select([reader], [], [], 2)[0], "UI link stalled")
            chunk = os.read(reader, 4096)
            self.assertTrue(chunk, "Player closed the frozen UI link")
            received += chunk
        self.assertEqual(received.splitlines(), [b"initial", str(times[-1][0]).encode(), b"complete"])

    @linux_link
    def test_cached_station_is_playable_on_a_new_link_while_refresh_is_blocked(self):
        self.enterContext(patch("native_pandora_bridge.signal.signal"))
        store = Mock()
        store.transaction.return_value = nullcontext()
        store.load.return_value = SavedSession("4caae81a-9113-40fa-b296-b786b1b2d496", TOKEN)
        connection = Mock()
        library = {"stations": [{"stationId": "123", "pandoraId": STATION, "name": "Saved radio"}]}
        connection.return_value.getresponse.side_effect = [head(), response(library)]
        serve(DirectPandora(session_store=store, connection=connection),
              io.StringIO('{"action":"restore"}\n'), io.StringIO())
        self.assertTrue((self.root / "micro-pandora/stations.json").is_file())

        # Start a new player with a slow station request, keeping only its XDG
        # cache and saved sign-in. A Play command must pass the blocked fetch.
        refreshing, release = Event(), Event()

        def fetch():
            refreshing.set()
            if not release.wait(timeout=8):
                raise TimeoutError
            return response({"stations": [{"stationId": "123", "pandoraId": STATION, "name": "Updated radio"}]})

        # The public handshake precedes the station request.
        replies = iter((head, fetch))
        connection.return_value.getresponse.side_effect = lambda: next(replies)()
        player = DirectPandora(session_store=store, connection=connection)
        player.select = Mock(return_value=playback_item())
        player.event = Mock()

        def play(url, progress, *, control):
            progress(200)
            while not control.cancelled:
                time.sleep(0.02)

        worker = Thread(target=serve, args=(player, io.StringIO(), io.StringIO()),
                        kwargs={"session": self.make_session(), "render": play, "volume": lambda *_: 0.4},
                        daemon=True)
        worker.start()
        self.addCleanup(worker.join, 2)
        self.addCleanup(release.set)
        link = self.link()
        self.assertFalse(self.read(link)["connected"])
        link.stdin.write(b'{"action":"restore"}\n')
        state = self.read(link)
        self.assertTrue(state["stationPreview"])
        self.assertEqual(state["stations"][0]["name"], "Saved radio")
        self.assertTrue(refreshing.wait(timeout=2))
        link.stdin.write((json.dumps({"action": "play", "value": state["stations"][0]["path"]}) + "\n").encode())
        while state.get("status") != "Playing":
            state = self.read(link)
            self.assertNotEqual(state["type"], "error")
        self.assertTrue(state["stationsPending"])
        release.set()
        while "stations" not in state:
            state = self.read(link)
        self.assertEqual(state["stations"][0]["name"], "Updated radio")
        self.assertFalse(state["stationsPending"])
        self.assertEqual(state["status"], "Playing")
        player.select.assert_called_once_with(STATION)

    @linux_link
    def test_reopen_while_previous_player_is_exiting(self):
        for consumed in (False, True):
            with self.subTest(consumed=consumed), tempfile.TemporaryDirectory() as runtime, \
                    patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}):
                listener = runtime_dir() / "attach"
                os.mkfifo(listener, 0o600)
                # Simulate the old player still holding the lock during Quit.
                fd = open_pipe(listener, os.O_RDWR)
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    link = self.link()
                    self.assertTrue(select.select([fd], [], [], 3)[0])
                    if consumed:
                        self.assertEqual(len(os.read(fd, TOKEN_SIZE)), TOKEN_SIZE)
                finally:
                    os.close(fd)
                # There is no listener now. The same UI link must recover and
                # start one new player without the 45-second startup timeout.
                self.assertEqual(self.read(link)["type"], "state")
                link.stdin.write(b'{"action":"quit"}\n')
                self.assertEqual(link.wait(timeout=3), 0)

    @linux_link
    def test_explicit_quit_releases_the_real_detached_player_and_can_reopen(self):
        first = self.link()
        self.assertEqual(self.read(first)["type"], "state")
        first.stdin.write(b'{"action":"quit"}\n')
        self.assertEqual(first.wait(timeout=3), 0)
        fd = open_pipe(runtime_dir() / "attach", os.O_RDWR)
        try:
            deadline = time.monotonic() + 2
            while True:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except BlockingIOError:
                    self.assertLess(time.monotonic(), deadline, "Quit left the detached playback process running")
                    time.sleep(0.02)
        finally:
            os.close(fd)
        second = self.link()
        self.assertEqual(self.read(second)["type"], "state")
        second.stdin.write(b'{"action":"quit"}\n')
        self.assertEqual(second.wait(timeout=3), 0)

    @linux_link
    def test_overlapping_links_then_unexpected_disconnect_and_expiry(self):
        session = self.make_session()
        directory = session.directory
        listener = directory / "attach"
        radio = Mock(session=None, session_notice="", saved_session=False)
        radio.stations.return_value = [(STATION, "Fixture radio")]
        radio.select.return_value = playback_item()
        radio.login.side_effect = lambda *_: setattr(radio, "session", "private-session")
        render = Mock()

        def play(url, progress, *, control):
            render(control)
            control.output_delay_ms = 360
            progress(725)
            while not control.cancelled:
                time.sleep(0.02)

        self.enterContext(patch("native_pandora_bridge.signal.signal"))
        worker = Thread(target=serve, args=(radio, io.StringIO(), io.StringIO()),
                        kwargs={"session": session, "render": play, "volume": lambda *_: 0.4}, daemon=True)
        worker.start()
        self.addCleanup(worker.join, 2)
        first = self.link()
        self.assertFalse(self.read(first)["connected"])
        first.stdin.write(b'{"action":"login","value":{"email":"fixture","password":"test"}}\n')
        self.assertTrue(self.read(first)["connected"])
        first.stdin.write((json.dumps({"action": "play", "value": STATION}) + "\n").encode())
        current = self.read(first)
        while current["status"] != "Playing":
            current = self.read(first)
        # Partial commands from a dying shell must never be replayed on a new link.
        first.stdin.write(b'{"action":"stop"')
        for _ in range(4):
            second = self.link()
            snapshot = self.read(second)
            self.assertEqual(first.wait(timeout=2), 0)
            self.assertEqual(snapshot["status"], "Playing")
            self.assertEqual(snapshot["audioStream"], current["audioStream"])
            self.assertEqual(snapshot["positionMs"], 725)
            self.assertEqual(snapshot["outputDelayMs"], 360)
            self.assertEqual(snapshot["stations"][0]["id"], STATION)
            self.assertIn("artwork", snapshot)
            self.assertNotIn("private-session", json.dumps(snapshot))
            first = second
        self.assertEqual(list(directory.iterdir()), [listener])
        self.assertTrue(stat.S_ISFIFO(listener.stat().st_mode))
        radio.select.assert_called_once()
        render.assert_called_once()
        control = render.call_args.args[0]
        self.assertFalse(control.cancelled)
        first.kill()
        first.wait(timeout=2)
        worker.join(timeout=2)
        self.assertFalse(worker.is_alive(), "Orphaned player never expired")
        self.assertTrue(control.cancelled)
