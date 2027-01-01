import base64
from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
from queue import Queue
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import sys
import time
import unittest
from unittest.mock import Mock, patch
from threading import Event, Thread

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "helpers"))
from station_art_cache import MAX_IMAGE, StationArtCache, cache_key, fetch_image, public_url
from native_pandora_bridge import PlaybackBridge


PHOTO = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z/AfAAQAAf8iCjrwAAAAAElFTkSuQmCC")
SAVED = "https://cont-1.p-cdn.com/saved"
REMOVED = "https://cont-1.p-cdn.com/removed"
SEARCH = "https://cont-1.p-cdn.com/search"


class StationArtTests(unittest.TestCase):
    def test_preview_leaves_later_pages_intact_until_full_list(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED, REMOVED])
            cache.get(REMOVED, download=lambda _: PHOTO)
            target = cache.path(REMOVED)
            cache.set_library([SAVED], partial=True)
            self.assertTrue(target.exists())
            cache.set_library([SAVED])
            self.assertFalse(target.exists())

    def test_statistics_are_nonblocking_and_scoped_to_the_last_library(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED, REMOVED])
            self.assertEqual(cache.paths(), {})
            self.assertEqual(cache.statistics(), (0, 0, 0, 2))
            cache.get(SAVED, download=lambda url: PHOTO)
            self.assertEqual(cache.statistics(), (1, len(PHOTO), 0, 2))
            cache.paths()
            with cache.lock:
                self.assertIsNone(cache.statistics())
            with patch.object(Path, "lstat", side_effect=AssertionError("disk access")):
                self.assertEqual(cache.statistics(), (1, len(PHOTO), 1, 2))
            cache.path(SAVED).unlink()
            cache.paths()
            self.assertEqual(cache.statistics(), (0, 0, 0, 2))
            cache.get(SAVED, download=lambda url: PHOTO)
            cache.set_library([REMOVED], partial=True)
            self.assertEqual(cache.statistics(), (0, 0, 0, 0))
            cache.set_library([])
            self.assertEqual(cache.statistics(), (0, 0, 0, 0))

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

    def test_public_cdn_rotation_reuses_previous_release_cache_without_aliasing_other_covers(self):
        original = "https://cont-2.p-cdn.com/images/public/123.jpg?size=500&Signature=a&Expires=10"
        rotated = "https://cont-3.p-cdn.com/images/public/123.jpg?size=500&Signature=b&Expires=20"
        self.assertEqual(cache_key(original), cache_key(rotated))
        self.assertNotEqual(cache_key(original), cache_key(rotated.replace("500", "128")))
        self.assertNotEqual(cache_key(original), cache_key(rotated.replace("123", "124")))
        self.assertNotEqual(cache_key(original), cache_key(rotated + "&version=2"))
        self.assertNotEqual(cache_key(SAVED + "?token=1"), cache_key(SAVED + "?token=2"))
        self.assertEqual(cache_key("https://example.org/images/public/123.jpg"), "")
        with TemporaryDirectory() as tmp:
            directory = Path(tmp) / "covers"
            directory.mkdir(mode=0o700)
            legacy = directory / (hashlib.sha256(original.encode()).hexdigest() + ".station-image")
            legacy.write_bytes(PHOTO)
            old = StationArtCache(directory)
            old.set_library([original])
            target = old.path(original)
            self.assertTrue(target.is_file())
            self.assertFalse(legacy.exists())
            new = StationArtCache(directory)
            new.set_library([rotated])
            self.assertEqual(new.paths(), {rotated: target.as_uri()})
            self.assertEqual(new.read(rotated), PHOTO)
            self.assertFalse(new.read(original))  # The exact URL must still be authorized.
            new.invalidate(rotated)
            self.assertFalse(new.read(rotated))
            self.assertFalse(target.exists())

    def test_one_directory_scan_and_no_repeated_file_opens_on_warm_refresh(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            urls = [f"{SAVED}-{n}" for n in range(32)]
            with patch.object(cache, "_prune", wraps=cache._prune) as scans:
                cache.set_library(urls)
                for url in urls:
                    cache.get(url, download=lambda _: PHOTO)
                with patch.object(Path, "open", side_effect=AssertionError("warm file reopened")):
                    for _ in range(3):
                        cache.set_library(urls)
                        self.assertEqual(len(cache.paths()), len(urls))
                scans.assert_called_once()
            cache.path(urls[0]).unlink()
            self.assertNotIn(urls[0], cache.paths())

    def test_preview_confirmation_and_edits_reuse_only_unchanged_header_probes(self):
        with TemporaryDirectory() as tmp:
            urls = [f"{SAVED}-{n}" for n in range(50)]
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library(urls)
            for url in urls:
                cache.get(url, download=lambda _: PHOTO)

            warm = StationArtCache(cache.directory)
            warm.set_library(urls, partial=True)
            self.assertEqual(len(warm.paths()), len(urls))
            with patch.object(Path, "open", side_effect=AssertionError("unchanged file reopened")):
                warm.set_library(urls)
                self.assertEqual(len(warm.paths()), len(urls))
                warm.set_library(urls[1:])
                self.assertEqual(len(warm.paths()), len(urls) - 1)
            target = warm.path(urls[1])
            replacement = target.with_suffix(".new")
            replacement.write_bytes(b"!" * len(PHOTO))
            replacement.replace(target)
            warm.set_library(urls[1:-1])
            self.assertNotIn(urls[1], warm.paths())
            warm.set_library(())
            self.assertFalse(warm.probed)

    @unittest.skipUnless(os.name == "posix", "POSIX ctime tracks in-place changes")
    def test_confirmation_rechecks_a_rewrite_that_preserves_size_and_mtime(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED], partial=True)
            cache.get(SAVED, download=lambda _: PHOTO)
            path = cache.path(SAVED)
            original = path.stat()
            path.write_bytes(b"!" * len(PHOTO))
            # tmpfs can combine both writes into the same clock tick.
            for _ in range(5):
                os.utime(path, ns=(original.st_atime_ns, original.st_mtime_ns))
                if path.stat().st_ctime_ns != original.st_ctime_ns:
                    break
                time.sleep(0.01)
            else:
                self.skipTest("File system did not distinguish the two writes")
            cache.set_library([SAVED])
            self.assertNotIn(SAVED, cache.paths())
            self.assertEqual(cache.get(SAVED, download=lambda _: PHOTO), PHOTO)
            self.assertEqual(cache.path(SAVED), path)

    def test_concurrent_aliases_share_one_download_and_disk_only_lookup_does_not_wait(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            first = "https://cont-1.p-cdn.com/images/public/art.jpg?Signature=a"
            second = first.replace("=a", "=b")
            cache.set_library([first, second])
            active, release = Event(), Event()

            def download(_):
                active.set()
                release.wait(3)
                return PHOTO

            fetch = Mock(side_effect=download)
            results = []
            threads = [Thread(target=lambda u=url: results.append(cache.get(u, download=fetch)))
                       for url in [first, second]]
            threads[0].start()
            try:
                self.assertTrue(active.wait(2))
                threads[1].start()
                self.assertEqual(cache.read(second), b"")
            finally:
                release.set()
                for worker in threads:
                    worker.join(3)
            self.assertEqual(results, [PHOTO, PHOTO])
            fetch.assert_called_once_with(first)
            self.assertEqual(cache.path(first), cache.path(second))

    def test_expired_cover_can_use_current_alias_but_signout_releases_waiters(self):
        first = "https://cont-1.p-cdn.com/images/public/art.jpg?Signature=old"
        second = first.replace("old", "current")
        for sign_out in (False, True):
            with self.subTest(sign_out=sign_out), TemporaryDirectory() as tmp:
                entered, waiting, release = Event(), Event(), Event()
                cache = StationArtCache(Path(tmp) / "covers")
                cache.set_library([first, second])

                class ObservedEvent(Event):
                    def wait(self, timeout=None):
                        waiting.set()
                        return super().wait(timeout)

                def download(url):
                    if url == first:
                        entered.set()
                        release.wait(5)
                        return b""
                    return PHOTO

                fetch = Mock(side_effect=download)
                with patch("station_art_cache.Event", ObservedEvent), ThreadPoolExecutor(2) as workers:
                    lead = workers.submit(cache.get, first, download=fetch)
                    try:
                        self.assertTrue(entered.wait(2))
                        other = workers.submit(cache.get, second, download=fetch)
                        self.assertTrue(waiting.wait(2))
                        if sign_out:
                            cache.set_library(())
                            self.assertEqual(other.result(timeout=2), b"")
                    finally:
                        release.set()
                    expected = b"" if sign_out else PHOTO
                    self.assertEqual(lead.result(timeout=2), expected)
                    self.assertEqual(other.result(timeout=2), expected)
                    self.assertEqual(cache.read(second), expected)
                    self.assertEqual([c.args[0] for c in fetch.call_args_list],
                                     [first] if sign_out else [first, second])

    def test_slow_first_cover_does_not_block_others_or_duplicate_qml_downloads(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            client = SimpleNamespace(session="active", station_images={"ST:1": SAVED, "ST:2": REMOVED})
            events = []
            bridge = PlaybackBridge(client, lambda _, payload: events.append(payload), station_art_cache=cache)
            bridge.stations = {"ST:1": "Slow", "ST:2": "Fast"}
            bridge.stations_loaded = True
            fetching, release = Event(), Event()

            def fetch(url, **kwargs):
                if url == SAVED:
                    fetching.set()
                    release.wait(5)
                return original(url, **kwargs)

            original = cache.get
            with patch.object(cache, "get", side_effect=lambda url, **kw:
                              fetch(url, download=lambda _: PHOTO, **kw)):
                try:
                    bridge.snapshot()
                    self.assertEqual(events[-1]["stationCoverFiles"], {SAVED: None, REMOVED: None})
                    self.assertTrue(fetching.wait(2))
                    bridge.dispatch(*bridge.inbox.get(timeout=2))
                    self.assertEqual(events[-1]["stationCoverFiles"],
                                     {SAVED: None, REMOVED: cache.path(REMOVED).as_uri()})
                    release.set()
                    bridge.dispatch(*bridge.inbox.get(timeout=2))
                    self.assertEqual(events[-1]["stationCoverFiles"], cache.paths())
                finally:
                    release.set()
                    bridge.shutdown()

    def test_unreadable_file_releases_pending_tile_and_worker_retries_after_refresh(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            client = SimpleNamespace(session="active", station_images={"ST:1": SAVED})
            events = []
            bridge = PlaybackBridge(client, lambda _, payload: events.append(payload), station_art_cache=cache)
            bridge.stations = {"ST:1": "Station"}
            bridge.stations_loaded = True
            try:
                with patch.object(cache, "get", side_effect=OSError("unreadable")):
                    bridge.snapshot()
                    bridge.dispatch(*bridge.inbox.get(timeout=2))
                    self.assertEqual(events[-1]["stationCoverFiles"], {})
                original = cache.get
                with patch.object(cache, "get", side_effect=lambda url, **kw:
                                  original(url, download=lambda _: PHOTO, **kw)):
                    bridge.library_changed = True
                    bridge.snapshot()
                    bridge.dispatch(*bridge.inbox.get(timeout=2))
                    self.assertEqual(events[-1]["stationCoverFiles"], {SAVED: cache.path(SAVED).as_uri()})
            finally:
                bridge.shutdown()

    def test_overlapping_refresh_keeps_success_even_after_failure(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            client = SimpleNamespace(session="active", station_images={"ST:1": SAVED})
            events = []
            bridge = PlaybackBridge(client, lambda _, payload: events.append(payload), station_art_cache=cache)
            bridge.stations = {"ST:1": "Station"}
            bridge.stations_loaded = True
            bridge.station_art_worker = Mock()  # Deliver both completions explicitly.
            try:
                bridge.snapshot()
                revision, _ = bridge.station_art_requests.get_nowait()
                bridge.library_changed = True
                bridge.snapshot()
                self.assertEqual(bridge.station_art_requests.get_nowait()[0], revision)
                bridge.dispatch("station-art", revision, {SAVED: ""})
                self.assertEqual(events[-1]["stationCoverFiles"], {})
                cache.get(SAVED, download=lambda _: PHOTO)
                hit = {SAVED: cache.path(SAVED).as_uri()}
                bridge.dispatch("station-art", revision, hit)
                self.assertEqual(events[-1]["stationCoverFiles"], hit)
                count = len(events)
                bridge.dispatch("station-art", revision, {SAVED: ""})
                bridge.dispatch("station-art", revision, hit)
                bridge.dispatch("station-art", revision - 1, {SAVED: "old"})
                self.assertEqual(len(events), count)
            finally:
                bridge.shutdown()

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

    def test_truncated_image_with_valid_signature_is_repaired_once(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            cache.set_library([SAVED])
            self.assertFalse(cache.get(SAVED, download=lambda _: PHOTO[:-12]))
            cache.get(SAVED, download=lambda _: PHOTO)
            cache.path(SAVED).write_bytes(PHOTO[:-12])
            warm = StationArtCache(cache.directory)
            warm.set_library([SAVED])
            self.assertFalse(warm.paths())
            download = Mock(return_value=PHOTO)
            for _ in range(2):
                self.assertEqual(warm.get(SAVED, download=download), PHOTO)
            download.assert_called_once_with(SAVED)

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

    def test_decoder_repair_is_bounded_and_scoped_to_current_file(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            client = SimpleNamespace(session="active", station_images={"ST:1": SAVED})
            events = []
            bridge = PlaybackBridge(client, lambda _, payload: events.append(payload), station_art_cache=cache)
            self.addCleanup(bridge.shutdown)
            cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            path = cache.path(SAVED).as_uri()
            bridge.stations = {"ST:1": "Saved"}
            bridge.stations_loaded = True
            bridge.snapshot()
            with patch.object(bridge, "_queue_station_art") as queue:
                bridge.command("repair-station-art", {"url": SAVED, "path": "foreign"})
                self.assertTrue(cache.path(SAVED))
                bridge.command("repair-station-art", {"url": SAVED, "path": path})
                self.assertFalse(cache.path(SAVED))
                self.assertIsNone(events[-1]["stationCoverFiles"][SAVED])
                bridge.dispatch("station-art", bridge.station_art_generation, {SAVED: path})
                bridge.command("repair-station-art", {"url": SAVED, "path": path})
                queue.assert_called_once_with([SAVED])

    def test_user_can_clear_station_cache_without_signing_out(self):
        with TemporaryDirectory() as tmp:
            cache = StationArtCache(Path(tmp) / "covers")
            client = SimpleNamespace(session="active", station_images={"ST:1": SAVED})
            bridge = PlaybackBridge(client, lambda *_: None, station_art_cache=cache)
            self.addCleanup(bridge.shutdown)
            revision = cache.set_library([SAVED])
            cache.get(SAVED, download=lambda _: PHOTO)
            self.assertTrue(cache.path(SAVED))
            bridge.library_changed = False
            bridge.command("clear-station-cache", None)
            bridge.dispatch("station-art", revision, {SAVED: "stale"})
            self.assertFalse(bridge.station_art_paths)
            self.assertFalse(list(cache.directory.iterdir()))
            self.assertEqual(client.session, "active")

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
