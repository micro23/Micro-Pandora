"""Offline command queue regressions. Run after portable/stage.py."""
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
from unittest.mock import Mock, patch
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build/app"))
from music_bridge import MusicPlaybackBridge
from personal_music import PersonalLibrary, LOOSE


class PlaybackRaces(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        library = PersonalLibrary(root / "catalog.json")
        songs = [root / "A.mp3", root / "B.mp3"]
        for song in songs:
            song.touch()
        library.add({"kind": "files", "locations": [song.as_uri() for song in songs]})
        self.bridge = b = MusicPlaybackBridge(None, Mock(), personal=library, directory=root,
                                               render_live=None, embedded_art=None, audio_control=Mock)
        self.addCleanup(b.shutdown)
        b._start_renderer = Mock()
        b._start(library.begin(LOOSE, library.resolve(LOOSE)))
        b.started = True

    def test_pause_wins_over_completion(self):
        b = self.bridge
        for action in ("pause", "interrupt", "sleep"):
            if action == "sleep":
                b.command("sleep-timer", 15)
                b.dispatch("sleep", 0, b._sleep_timer)
            else:
                b.command(action, None)
            b.dispatch("finished", b.generation, 0)
            self.assertTrue(b.paused)
            self.assertEqual(b.item.name, "A")
        old = b.generation
        b.command("resume", None)
        b.dispatch("finished", old, 0)
        self.assertEqual(b.item.name, "B")
        self.assertEqual(b._start_renderer.call_count, 2)

    def test_bad_record_does_not_trap_next_choice(self):
        b = self.bridge
        b.personal.data["groups"]["bad"] = {"name": "Broken", "kind": "folder"}
        b.stations = b.personal.stations()
        for key in ("bad", LOOSE):
            b.command("play", key)
            b.dispatch(*b.inbox.get(timeout=3))
            self.assertFalse(b._scanning)
        self.assertEqual(b.item.name, "A")

    def test_new_selection_can_finish_before_cancelled_scan(self):
        b = self.bridge
        b.stations["old"] = "Old"
        entered, release = Event(), Event()
        original = PersonalLibrary.resolve

        def delayed(source, station):
            if station == "old":
                entered.set()
                release.wait(5)
            return original(source, station)

        with patch.object(PersonalLibrary, "resolve", delayed):
            try:
                b.command("play", "old")
                self.assertTrue(entered.wait(2))
                b.command("pause", None)
                b.command("play", LOOSE)
                b.dispatch(*b.inbox.get(timeout=2))
                self.assertEqual(b.item.name, "A")
            finally:
                release.set()
            b.dispatch(*b.inbox.get(timeout=2))
            self.assertEqual(b.item.name, "A")


if __name__ == "__main__":
    unittest.main()
