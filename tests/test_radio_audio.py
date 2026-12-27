"""Omarchy live transport without a network connection, Pulse server or FFmpeg."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from queue import Queue
import sys
from threading import Event
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from native_pandora import ConnectionUnavailable, PandoraError
from radio_audio import RadioControl, render_live


class Decoder:
    def __init__(self, command, opened):
        self.command = command
        self.closed = Event()
        self.opened = opened

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.closed.set()

    @property
    def stdout(self):
        yield b"out_time_us=250000"
        self.opened.put(self)
        self.closed.wait(timeout=5)

    def poll(self):
        return 0 if self.closed.is_set() else None

    def kill(self):
        self.closed.set()

    def send_signal(self, _):
        self.kill()


class OmarchyRadioTests(unittest.TestCase):
    def test_pause_drops_decoder_resume_reopens_and_end_is_a_disconnect(self):
        opened = Queue()
        ticks = []
        track = RadioControl()
        url = "https://fixture.invalid/radio.m3u8"
        with patch("radio_audio.subprocess.Popen", side_effect=lambda command, **_: Decoder(command, opened)), \
                ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(render_live, url, ticks.append, control=track)
            try:
                first = opened.get(timeout=2)
                self.assertIn(url, first.command)
                self.assertNotIn("file", first.command[first.command.index("-protocol_whitelist") + 1])
                track.set_paused(True)
                self.assertTrue(first.closed.wait(timeout=2))
                self.assertFalse(future.done())
                track.set_paused(False)
                second = opened.get(timeout=2)
                self.assertIsNot(second, first)
                self.assertEqual(ticks, [250, 250])
                second.closed.set()
                with self.assertRaises(ConnectionUnavailable):
                    future.result(timeout=2)
            finally:
                track.stop()

    def test_icy_metadata_uses_the_existing_decoder_and_coalesces_at_progress(self):
        from unittest.mock import MagicMock
        player = MagicMock()
        player.stdout = [
            b"[https @ 0x123] Metadata update for StreamUrl: https://example.invalid/",
            b"[https @ 0x123] Metadata update for StreamTitle: First - Before startup",
            b"[https @ 0x123] Metadata update for StreamTitle: Test Artist - Test Song",
            b"out_time_us=250000", b"out_time_us=500000",
            b"[https @ 0x123] Metadata update for StreamTitle: " + b"x" * 2048,
            b"out_time_us=750000",
            b"[https @ 0x123] Metadata update for StreamTitle: Another - Fixture",
            b"out_time_us=1000000",
        ]
        track = RadioControl()
        tags, ticks = [], []
        with patch("radio_audio.subprocess.Popen") as decoder:
            decoder.return_value.__enter__.return_value = player
            with self.assertRaises(ConnectionUnavailable):
                render_live("https://fixture.invalid/channel", ticks.append, control=track,
                            metadata=lambda control, pair: tags.append((control, pair)) or True)
            decoder.assert_called_once()
        self.assertEqual(ticks, [250, 500, 750, 1000])
        self.assertEqual(tags, [(track, ("Test Artist - Test Song", "")), (track, ("Another - Fixture", ""))])

    def test_cancel_while_paused_and_reject_non_catalog_protocols(self):
        track = RadioControl()
        for url in ("file:///tmp/test", "http://fixture.invalid/stream"):
            with self.assertRaises(PandoraError):
                render_live(url, self.fail, control=track)
        with patch("radio_audio.subprocess.Popen") as decoder, ThreadPoolExecutor(max_workers=1) as pool:
            track.set_paused(True)
            job = pool.submit(render_live, "https://fixture.invalid/radio", self.fail, control=track)
            track.stop()
            job.result(timeout=2)
            decoder.assert_not_called()
