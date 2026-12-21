"""Control events keep their order even when the server is busy."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from native_pandora_bridge import PlaybackBridge


class PlaybackInboxTest(unittest.TestCase):
    def test_slow_response_preserves_pause_skip_and_latest_positions(self):
        bridge = PlaybackBridge(None, None)
        pause = ("media", 0, ("pause", None))
        skip = ("media", 0, ("next", "native-1"))
        for i in range(200):
            bridge._report_progress(1, i)
        bridge.inbox.put_nowait(pause)
        for i in range(200, 400):
            bridge._report_progress(1, i)
        bridge._report_progress(1, 210)
        bridge.inbox.put_nowait(skip)
        bridge._report_progress(1, 401)
        bridge._report_progress(2, 10)
        expected = [("progress", 1, 199), pause, ("progress", 1, 399), skip,
                    ("progress", 1, 401), ("progress", 2, 10)]
        self.assertEqual([bridge.inbox.get_nowait() for _ in expected], expected)
        self.assertTrue(bridge.inbox.empty())

    def test_full_inbox_does_not_block_the_audio_producer(self):
        bridge = PlaybackBridge(None, None)
        for i in range(bridge.inbox.maxsize):
            bridge.inbox.put_nowait(("input", 0, i))
        bridge._report_progress(1, 100)
        self.assertEqual(bridge.inbox.get_nowait(), ("input", 0, 0))
        self.assertEqual(bridge.inbox.qsize(), bridge.inbox.maxsize - 1)
