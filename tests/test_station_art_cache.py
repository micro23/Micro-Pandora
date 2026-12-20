import base64
from pathlib import Path
from queue import Queue
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import sys
import unittest
from unittest.mock import Mock, patch
from threading import Event, Thread

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from station_art_cache import MAX_IMAGE, StationArtCache, fetch_image, public_url
from native_pandora_bridge import PlaybackBridge


PHOTO = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")
SAVED = "https://cont-1.p-cdn.com/saved"
REMOVED = "https://cont-1.p-cdn.com/removed"
SEARCH = "https://cont-1.p-cdn.com/search"


class StationArtTests(unittest.TestCase):
    def test_restart_loads_image_without_a_network_request(self):
        with TemporaryDirectory() as tmp:
            first = StationArtCache(Path(tmp) / "covers")
            first.set_library([SAVED])
            fetch = Mock(return_value=PHOTO)
            self.assertEqual(first.get(SAVED, download=fetch), PHOTO)
            fetch.assert_called_once_with(SAVED)
            second = StationArtCache(first.directory)
            second.set_library([SAVED])
            offline = Mock(side_effect=AssertionError("network called on a cache hit"))
            self.assertEqual(second.get(SAVED, download=offline), PHOTO)
            self.assertTrue(second.path(SAVED).is_file())

    def test_removed_and_search_results_do_not_stay_on_disk(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED, REMOVED])
            fetch = Mock(return_value=PHOTO)
            self.assertFalse(cache.get(SEARCH, download=fetch))
            fetch.assert_not_called()
            cache.get(SAVED, download=fetch)
            cache.get(REMOVED, download=fetch)
            removed = cache.path(REMOVED)
            cache.set_library([SAVED])
            self.assertFalse(removed.exists())
            self.assertIsNotNone(cache.path(SAVED))
            cache.set_library(())
            self.assertFalse(list(cache.directory.iterdir()))

    def test_invalid_existing_file_is_refetched(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            target = cache.path(SAVED)
            target.write_bytes(b"<html>Not a JPEG</html>")
            self.assertIsNone(cache.path(SAVED))
            cache.get(SAVED, download=lambda _: PHOTO)
            self.assertEqual(cache.path(SAVED).read_bytes(), PHOTO)

    def test_unchanged_library_repairs_missing_art_on_refresh_and_reconnection(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED, REMOVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            client = SimpleNamespace(session="signed-in", station_images={"ST:1": SAVED, "ST:2": REMOVED},
                                     stations=lambda: [("ST:1", "A"), ("ST:2", "B")])
            bridge = PlaybackBridge(client, lambda *_: None, station_art_cache=cache)
            # Inspect the worker queue before any downloads can consume it.
            bridge.station_art_worker = Mock()
            for _ in range(2):
                bridge.command("refresh-stations", None)
                _, missing = bridge.station_art_requests.get_nowait()
                self.assertEqual(missing, [REMOVED])
            bridge.dispatch("network", 0, False)
            bridge.dispatch("network", 0, True)
            _, missing = bridge.station_art_requests.get_nowait()
            self.assertEqual(missing, [REMOVED])
            cache.get(REMOVED, download=lambda _: PHOTO)
            bridge.command("refresh-stations", None)
            self.assertTrue(bridge.station_art_requests.empty())
            self.assertEqual(set(bridge.station_art_paths), {SAVED, REMOVED})

    def test_signout_drops_queued_download(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            generation = cache.set_library([SAVED])
            fetching, done = Event(), Event()

            def delayed(_):
                fetching.set()
                done.wait(2)
                return PHOTO

            worker = Thread(target=cache.get, args=(SAVED,), kwargs={"download": delayed, "generation": generation})
            worker.start()
            self.assertTrue(fetching.wait(2))
            cache.set_library(())
            done.set()
            worker.join(2)
            self.assertFalse(worker.is_alive())
            self.assertFalse(list(cache.directory.iterdir()))

    def test_cached_read_cannot_return_an_old_library_after_signout(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            target = cache.path(SAVED)
            opened, proceed = Event(), Event()
            original_open = Path.open
            offline = Mock(side_effect=AssertionError("must not download an old library image"))

            class DelayedRead:
                def __init__(self, file):
                    self.file = file
                def __enter__(self):
                    return self
                def __exit__(self, *_):
                    self.file.close()
                def read(self, limit):
                    if limit > MAX_IMAGE:  # Ignore the initial 12-byte header probe.
                        opened.set()
                        proceed.wait(2)
                    return self.file.read(limit)

            def delayed_open(path, *args, **kwargs):
                file = original_open(path, *args, **kwargs)
                return DelayedRead(file) if path == target else file

            result = []
            with patch.object(Path, "open", delayed_open):
                worker = Thread(target=lambda: result.append(cache.get(SAVED, download=offline)))
                worker.start()
                try:
                    self.assertTrue(opened.wait(2))
                    cache.set_library(())
                finally:
                    proceed.set()
                    worker.join(2)
            self.assertEqual(result, [b""])
            offline.assert_not_called()

    def test_unchanged_libraries_do_not_repeat_prune_but_retry_failed_sweep(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            prune = Mock(side_effect=[OSError("temporary"), None, None])
            with patch.object(cache, "_prune", prune):
                revision = cache.set_library([SAVED])
                self.assertEqual(cache.set_library([SAVED]), revision)
                self.assertEqual(cache.set_library([SAVED, SAVED]), revision)
                self.assertEqual(prune.call_count, 2)
                self.assertGreater(cache.set_library([REMOVED]), revision)
                self.assertEqual(prune.call_count, 3)

    def test_artwork_workers_exit_even_when_inbox_is_full(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            revision = cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            bridge = PlaybackBridge(SimpleNamespace(), lambda *_: None, artwork=lambda _: {"cover": "complete"},
                                    station_art_cache=cache)
            publish = Event()
            base = Queue.put

            class ObservedQueue(Queue):
                def put(self, entry, *args, **kwargs):
                    if entry[0] in ("cover", "station-art"):
                        publish.set()
                    return base(self, entry, *args, **kwargs)

            bridge.inbox = ObservedQueue(maxsize=1)
            bridge.inbox.put(("existing-command",))
            workers = [Thread(target=bridge._load_covers, daemon=True),
                       Thread(target=bridge._load_station_art, daemon=True)]
            bridge.cover_requests.put((bridge.generation, (SAVED,)))
            bridge.station_art_requests.put((revision, [SAVED]))
            for worker in workers:
                worker.start()
            try:
                self.assertTrue(publish.wait(2))
            finally:
                bridge.shutdown()
                for worker in workers:
                    worker.join(2)
            self.assertTrue(all(not worker.is_alive() for worker in workers))
            self.assertEqual(bridge.inbox.get_nowait(), ("existing-command",))
            self.assertTrue(bridge.inbox.empty())

    def test_size_limit_and_expected_image_type(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers", max_bytes=len(PHOTO))
            cache.set_library([SAVED, REMOVED])
            self.assertFalse(cache.get(SAVED, download=lambda _: b"<html>not art</html>"))
            self.assertFalse(cache.get(SAVED, download=lambda _: PHOTO * MAX_IMAGE))
            self.assertFalse(list(cache.directory.iterdir()))
            cache.get(SAVED, download=lambda _: PHOTO)
            cache.get(REMOVED, download=lambda _: PHOTO)
            self.assertEqual(len(list(cache.directory.iterdir())), 1)

    def test_invalid_sources_do_not_contact_the_network(self):
        opener = Mock()
        for url in ["file:///etc/passwd", "https://example.org/image", "http://cdn.pandora.com/a",
                    "https://cdn.pandora.com:444/a", "https://user@cdn.pandora.com/a"]:
            self.assertEqual(public_url(url), "")
            self.assertEqual(fetch_image(url, opener=opener), b"")
        opener.open.assert_not_called()

    def test_bridge_publishes_local_cover_for_saved_station_without_rewriting_remote_metadata(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            client = SimpleNamespace(session="signed-in", station_images={"ST:1": SAVED}, sign_out=Mock())
            events = []
            bridge = PlaybackBridge(client, lambda kind, payload: events.append((kind, payload)),
                                    station_art_cache=cache)
            bridge.stations = {"ST:1": "Saved station"}
            bridge.stations_loaded = True
            bridge.snapshot()
            state = events[-1][1]
            self.assertEqual(state["stations"][0]["thumbnail"], SAVED)
            self.assertEqual(state["stationCoverFiles"], {SAVED: cache.path(SAVED).as_uri()})
            client.session = None
            bridge.snapshot()
            self.assertEqual(events[-1][1]["stationCoverFiles"], {})
