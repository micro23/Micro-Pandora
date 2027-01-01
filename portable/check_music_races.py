"""Offline command queue regressions. Run after portable/stage.py."""
from http.client import HTTPResponse
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
from types import SimpleNamespace
from unittest.mock import Mock, patch
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build/app"))
from music_bridge import MusicPlaybackBridge
from native_pandora import PandoraError
import personal_music as music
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

        def delayed(source, station, **options):
            if station == "old":
                entered.set()
                release.wait(5)
            return original(source, station, **options)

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

    def index_library(self):
        b = self.bridge
        b.command("music-browse", None)
        b.dispatch(*b.inbox.get(timeout=3))
        self.assertEqual(len(b._locations), 2)
        return b._index_id

    def test_select_paused_local_song_resumes_without_reopening(self):
        b = self.bridge
        catalog = self.index_library()
        original = b.audio
        b.command("pause", None)
        self.assertTrue(b.paused)
        b.command("music-local", {"index": 0, "catalog": catalog})
        self.assertFalse(b.paused)
        self.assertIs(b.audio, original)

    def test_latest_local_song_wins_and_busy_survives_unrelated_snapshots(self):
        b = self.bridge
        catalog = self.index_library()
        entered, release = Event(), Event()
        original = PersonalLibrary.resolve

        def delayed(source, station, **options):
            if not entered.is_set():
                entered.set()
                release.wait(10)
            return original(source, station, **options)

        with patch.object(PersonalLibrary, "resolve", delayed):
            try:
                b.command("music-local", {"index": 1, "catalog": catalog})
                self.assertTrue(entered.wait(3))
                b.command("sleep-timer", 15)
                self.assertTrue(b.original_emit.call_args.args[1]["switchingStation"])
                b.command("music-local", {"index": 1, "catalog": catalog})
                self.assertEqual(b._scanning, 1, "a duplicate tap started another scan")
                b.command("music-local", {"index": 0, "catalog": catalog})
                b.dispatch(*b.inbox.get(timeout=3))
                self.assertEqual(b.item.name, "A")
            finally:
                release.set()
            b.dispatch(*b.inbox.get(timeout=3))
            self.assertEqual(b.item.name, "A")
            self.assertEqual(b._scanning, 0)

    def test_end_of_queue_clears_retired_rows_and_rejects_old_clicks(self):
        b = self.bridge
        catalog = self.index_library()
        b.command("music-local", {"index": 1, "catalog": catalog})
        b.dispatch(*b.inbox.get(timeout=3))
        old_queue = b._queue_id
        self.assertEqual(len(b._rows), 2)
        b.dispatch("finished", b.generation, 0)
        self.assertIsNone(b.item)
        self.assertEqual(b.personal.queue, [])
        self.assertEqual(b.personal.cursor, -1)
        self.assertFalse(b._rows)
        self.assertNotEqual(b.original_emit.call_args.args[1]["queueId"], old_queue)
        b.command("play", LOOSE)
        b.dispatch(*b.inbox.get(timeout=3))
        b.command("music-index", {"index": 1, "queue": old_queue})
        self.assertEqual(b.item.name, "A")

    def test_unreadable_tag_does_not_leave_index_permanently_busy(self):
        b = self.bridge
        with patch("personal_music.local_credits", side_effect=[RuntimeError("decoder"), "Album"]):
            b.command("music-browse", None)
            b.dispatch(*b.inbox.get(timeout=3))
        state = b.original_emit.call_args.args[1]
        self.assertFalse(state["indexBusy"])
        self.assertEqual(len(state["localMusic"]), 2)
        self.assertIn("Album", state["localMusic"][1]["label"])
        self.assertTrue(state["localMusic"][0]["label"].startswith("A\n"))

    def test_nested_queue_labels_reset_at_folder_boundaries(self):
        library = self.bridge.personal
        root = library.path.parent / "Private parent"
        library.data["groups"]["collection"] = {"kind": "folder", "source": str(root), "name": "Albums"}
        nested = Path("Zoë") / "Live set"
        tracks = [str(root / path) for path in
                  (nested / "A.mp3", nested / "Two.parts.FLAC", "Root.wav", ".Hidden.mp3", "Other/B.mp3")]
        labels = [f"A\n{nested}", f"Two.parts\n{nested}", "Root", ".Hidden", "B\nOther"]
        self.assertEqual(library.describe("collection", tracks),
                         [{"index": i, "label": label} for i, label in enumerate(labels)])
        with self.assertRaises(ValueError):
            library.describe("collection", [tracks[0], str(root.parent / "outside.mp3")])
        active = iter((True, False))
        self.assertEqual(library.describe("collection", tracks, current=lambda: next(active)), [])

    def test_browse_skips_duplicate_work_and_preserves_first_source(self):
        library = self.bridge.personal
        library.data["favorites"] = library.data["picked"][:1]
        library.data["groups"]["folder"] = {"kind": "folder", "source": str(library.path.parent),
                                             "name": "Albums"}
        with patch.object(music, "audio_name", wraps=music.audio_name) as named, \
                patch.object(music, "local_credits", return_value="") as tagged:
            locations, rows, skipped = library.local_index({}, lambda: True)
        self.assertEqual([key for key, _ in locations], [music.FAVORITES, LOOSE])
        self.assertEqual([row["label"] for row in rows], ["A\nMusic Favorites", "B\nPicked songs"])
        self.assertEqual((skipped, named.call_count, tagged.call_count), (0, 2, 2))

    def test_folder_skips_links_and_files_removed_during_scan(self):
        root = self.bridge.personal.path.parent
        with TemporaryDirectory(dir=root) as directory:
            folder = Path(directory)
            for filename in ("01.mp3", "02.mp3", "03.mp3", "04.mp3", "05.txt"):
                (folder / filename).touch()
            lookup = Path.lstat

            def inspect(path, **kwargs):
                if Path(path).name == "02.mp3":
                    raise FileNotFoundError
                if Path(path).name == "03.mp3":
                    return SimpleNamespace(st_mode=music.stat.S_IFLNK)
                return lookup(path, **kwargs)

            with patch.object(Path, "lstat", inspect):
                self.assertEqual(music.folder_music(folder), [str(folder / "01.mp3"), str(folder / "04.mp3")])

    def test_cancel_stops_checking_individual_files(self):
        library = self.bridge.personal
        current = Event()
        current.set()

        def check_first(path):
            current.clear()
            return True

        with patch.object(music, "local_audio", side_effect=check_first) as checked:
            self.assertEqual(library.local_index({}, current.is_set), ([], [], 0))
            self.assertEqual(checked.call_count, 1)


class SourceFiles(unittest.TestCase):
    source = "https://music.example.invalid/list.m3u"
    song = "https://music.example.invalid/Live%20Set.mp3?access=private"

    def test_playlist_ignores_broken_address_and_keeps_safe_rows(self):
        text = "#EXTM3U\nhttps://[bad/invalid.mp3\nFirst.ogg\nelse.wav\nFirst.ogg\n"
        result = music.parse_playlist(self.source, text)
        self.assertEqual(result, ["https://music.example.invalid/First.ogg",
                                  "https://music.example.invalid/else.wav"])

    def test_partial_playlist_cannot_replace_a_complete_queue(self):
        with patch.object(music, "open_https") as open_https:
            response = open_https.return_value.__enter__.return_value
            response.length = 128
            response.read.return_value = b"First.ogg\n"
            with self.assertRaises(PandoraError):
                music.network_playlist(self.source)

    def test_track_response_complete_truncated_and_unannounced(self):
        control = SimpleNamespace(cancelled=False)
        for size in (3, 9, None):
            header = f"Content-Length: {size}\r\n" if size is not None else ""
            body = BytesIO(f"HTTP/1.1 200 OK\r\n{header}\r\nabc".encode())
            response = HTTPResponse(SimpleNamespace(makefile=lambda *args: body))
            response.begin()
            with self.subTest(size=size), patch.object(music, "open_https", return_value=response):
                if size == 9:
                    with self.assertRaisesRegex(PandoraError, "complete track"):
                        music.network_music(self.song, control)
                else:
                    self.assertEqual(music.network_music(self.song, control), b"abc")
                self.assertTrue(response.closed)

    def test_cancel_and_size_checks_happen_before_reading(self):
        control = SimpleNamespace(cancelled=True)
        with patch.object(music, "open_https") as open_https:
            self.assertEqual(music.network_music(self.song, control), b"")
            open_https.assert_not_called()
            control.cancelled = False
            response = open_https.return_value.__enter__.return_value
            response.length = music.MAX_BYTES + 1
            response.read.return_value = response.read1.return_value = b""
            with self.assertRaisesRegex(PandoraError, "128 MiB"):
                music.network_music(self.song, control)
            response.read.assert_not_called()
            response.read1.assert_not_called()

    def test_network_labels_show_decoded_name_without_private_address(self):
        with TemporaryDirectory() as tmp:
            library = PersonalLibrary(Path(tmp) / "library.json")
            with patch.object(music, "open_https"):
                key = library.add({"kind": "https", "locations": [self.song]})
            self.assertEqual(library.stations()[key], "Live Set")
            self.assertEqual(library.describe(key, [self.song]), [{"index": 0, "label": "Live Set"}])
            self.assertEqual(library.begin(key, [self.song]).name, "Live Set")
            self.assertEqual(library.queue[0], self.song)

    def test_mixed_case_scheme_stays_remote_across_save_and_restart(self):
        address = "HTTPS://music.example.invalid/Suite.mp3?access=private.txt"
        canonical = address.replace("HTTPS:", "https:")
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "library.json"
            library = PersonalLibrary(path)
            with patch.object(music, "open_https"):
                key = library.add({"kind": "https", "locations": [address]})
            self.assertEqual(library.stations()[key], "Suite")
            song = library.begin(key, library.resolve(key))
            self.assertEqual(song.url, canonical)
            library.rate(song, "UP", 0)
            saved = PersonalLibrary(path)
            self.assertEqual(saved.resolve(music.FAVORITES), [canonical])
            self.assertEqual(saved.local_index({}, lambda: True)[0], [])

    def test_playlist_accepts_equivalent_host_but_not_a_different_port(self):
        same = "https://MUSIC.example.invalid:443/Title.mp3"
        other = "https://music.example.invalid:8443/Other.mp3"
        self.assertEqual(music.parse_playlist(self.source, same + "\n" + other), [same])

    def test_empty_track_is_rejected_before_starting_a_decoder(self):
        with patch.object(music, "open_https") as open_https:
            response = open_https.return_value.__enter__.return_value
            response.length = None
            response.read1.return_value = b""
            with self.assertRaisesRegex(PandoraError, "empty"):
                music.network_music(self.song, SimpleNamespace(cancelled=False))

    def test_catalog_keeps_long_credits_and_drops_tagged_paths(self):
        long_title = "Movement " * 60 + "Finale"
        tags = SimpleNamespace(title=long_title, artist="A. Artist",
                               albumartist=r"C:\Private\Folder\recording.mp3", album=self.song)
        with TemporaryDirectory() as tmp, patch.object(music.TinyTag, "get", return_value=tags):
            path = Path(tmp) / "sample.mp3"
            path.touch()
            self.assertEqual(music.local_credits(str(path)), long_title + " · A. Artist")


if __name__ == "__main__":
    unittest.main()
