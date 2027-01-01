"""Connect the Quickshell player to native Pandora playback."""

from contextlib import suppress
from dataclasses import replace
from http.client import HTTPException
import json
import os
from pathlib import Path
from queue import Empty, Full, Queue
import signal
from threading import Event, Thread, Timer
from time import monotonic, time

from native_pandora import AudioControl, AudioUrlExpired, ConnectionUnavailable, PandoraError, render_audio
from native_pandora_art import load_artwork
from native_pandora_rest import public_thumbnail
from station_art_cache import StationArtCache, public_url
from native_pandora_pulse import pulse_volume


MAX_COMMAND = 16384
STATION_ART_WORKERS = 4


class PlaybackBridge:
    def __init__(self, client, emit, *, render=render_audio, artwork=load_artwork,
                 volume=pulse_volume, audio_control=AudioControl, station_art_cache=None):
        self.client = client
        self.emit = emit
        self.render = render
        self.load_artwork = artwork
        self.update_volume = volume
        self.audio_control = audio_control
        self.inbox = Queue(maxsize=64)
        self.artwork_stopped = Event()
        self.cover_requests = Queue(maxsize=1)
        self.cover_worker = None
        self.station_art_cache = station_art_cache
        self.station_art_requests = Queue(maxsize=1)
        self.station_art_worker = None
        self.station_art_scope = None
        self.station_art_generation = 0
        self.station_art_paths = {}
        self.station_art_pending = set()
        self.station_art_repaired = set()
        self.station_art_changed = False
        self.cover = {}
        self.cover_changed = True
        self.stations = {}
        self.station_refresh = None
        self.stations_loaded = False
        self.library_changed = True
        self.factories = {}
        self.station_origins = {}
        self.item = None
        self.stopped_station = ""
        self.audio = None
        self.generation = 0
        self.position = 0
        self.started = False
        self.paused = False
        self.resume_after_interruption = False
        # User pause and a temporary network hold have different resume rules.
        self.offline = False
        self.retry = ""
        self.retry_timer = None
        self._sleep_timer = None
        self._sleep_until = 0
        self.retry_delay = 1
        self.retrying_download = False
        self.refresh_collection = False
        self.requested_volume = None
        self.interrupted_track = ""
        self.track_volume = None
        self.volume_pending = False
        self.volume_failures = 0

    def station_row(self, key, name):
        row = {"id": key, "path": key, "name": name, "factoryId": self.station_origins.get(key, "")}
        locked = getattr(self.client, "locked_stations", None)
        if isinstance(locked, set) and key in locked:
            row["locked"] = True
        image = getattr(self.client, "station_images", {}).get(key)
        if isinstance(image, str) and image:
            row["thumbnail"] = public_thumbnail(image)
        return row

    def _station_art_library(self, rows):
        cache = self.station_art_cache
        if cache is None:
            return
        urls = tuple(dict.fromkeys(url for row in rows
                                   if (url := public_url(row.get("thumbnail")))))
        # Even an unchanged library may have missed downloads or purged files.
        # Recheck on library refresh, never on a playback progress tick.
        self.station_art_scope = urls
        self.station_art_generation = cache.set_library(urls, partial=bool(rows and not self.stations_loaded))
        self.station_art_paths = cache.paths()
        self.station_art_repaired.intersection_update(urls)
        self.station_art_changed = True
        missing = [url for url in urls if url not in self.station_art_paths]
        self.station_art_pending = set(missing)
        self._queue_station_art(missing)

    def _queue_station_art(self, missing):
        with suppress(Empty):
            self.station_art_requests.get_nowait()
        if missing:
            self.station_art_requests.put_nowait((self.station_art_generation, missing))
            if self.station_art_worker is None:
                self.station_art_worker = Thread(target=self._load_station_art, daemon=True)
                self.station_art_worker.start()

    def _repair_station_art(self, value):
        # A decoder may reject pixels even with a valid signature and trailer.
        # Treat the path as an identity check only. Invalidate by library URL.
        if not isinstance(value, dict) or self.station_art_cache is None:
            return
        url = value.get("url")
        if (not isinstance(url, str) or not self.client.session
                or not self.station_art_paths.get(url)
                or self.station_art_paths[url] != value.get("path")
                or url in self.station_art_repaired):
            return
        self.station_art_repaired.add(url)
        self.station_art_cache.invalidate(url)
        del self.station_art_paths[url]
        self.station_art_pending.add(url)
        self.station_art_changed = True
        self.snapshot()
        # Preserve any queued batch and keep the normal concurrency limit.
        pending = [url]
        with suppress(Empty):
            generation, queued = self.station_art_requests.get_nowait()
            if generation == self.station_art_generation:
                pending.extend(other for other in queued if other != url)
        self._queue_station_art(pending)

    def _station_cover_files(self):
        return {**dict.fromkeys(self.station_art_pending), **self.station_art_paths}

    def _fetch_station_art(self, work):
        cache = self.station_art_cache
        while not self.artwork_stopped.is_set():
            task = work.get()
            if task is None:
                return
            generation, url, ready = task
            if not cache.current(generation):
                continue
            path = ""
            try:
                if cache.get(url, generation=generation):
                    target = cache.path(url)
                    if target is not None:
                        path = target.as_uri()
            except Exception:
                # Every current request must complete, even for a bad individual
                # cache entry. An empty path enables the tile's normal fallback.
                pass
            ready.put_nowait((url, path))

    def _load_station_art(self):
        # Reuse the same bounded daemon pool even when the library changes
        # during a slow download. Shutdown never waits for a network timeout.
        work = Queue()
        workers = 0
        while True:
            request = self.station_art_requests.get()
            if request is None or self.artwork_stopped.is_set():
                for _ in range(workers):
                    work.put_nowait(None)
                return
            generation, urls = request
            with suppress(Empty):
                while True:
                    work.get_nowait()  # Discard queued work from a retired revision.
            while workers < min(STATION_ART_WORKERS, len(urls)):
                Thread(target=self._fetch_station_art, args=(work,), daemon=True).start()
                workers += 1
            ready = Queue()
            for url in urls:
                work.put_nowait((generation, url, ready))
            self._publish_station_batch(generation, len(urls), ready)

    def _publish_station_batch(self, generation, remaining, ready):
        def current():
            return not self.artwork_stopped.is_set() and self.station_art_cache.current(generation)

        paths = {}
        deadline = 0
        while remaining and current():
            try:
                url, path = ready.get(timeout=max(0, deadline - monotonic()) if paths else 0.1)
                paths[url] = path
                remaining -= 1
            except Empty:
                pass
            # Deliver the first image immediately. Coalesce subsequent arrivals
            # to avoid rebuilding every QML binding for each individual cover.
            if paths and (not remaining or len(paths) >= 12 or monotonic() >= deadline):
                self._publish_result(("station-art", generation, paths), current)
                paths = {}
                deadline = monotonic() + 0.060

    def _publish_result(self, entry, current):
        # A busy or closed consumer must not leave background workers blocked on
        # a full inbox. Current results still arrive in order during playback.
        while not self.artwork_stopped.is_set() and current():
            try:
                self.inbox.put(entry, timeout=0.1)
                return
            except Full:
                pass

    def shutdown(self):
        """Retire this bridge rather than just close the current track."""
        self.artwork_stopped.set()
        self._cancel_sleep()
        self.close()
        for requests in (self.cover_requests, self.station_art_requests):
            with suppress(Empty):
                requests.get_nowait()
            requests.put_nowait(None)

    @property
    def track_key(self):
        return f"native-{self.generation}" if self.item else ""

    def _extend_snapshot(self, snapshot):
        pass

    def snapshot(self, *, switching_station=False):
        if self.client.session is None or getattr(self, "in_personal", False):
            self.station_refresh = None
        if self.client.session is None and self.stations:
            self.stations.clear()
            self.factories.clear()
            self.station_origins.clear()
            self.stations_loaded = False
            self.library_changed = True
        item = self.item
        station = item.source if item else self.stopped_station
        bitrate = item.bitrate_kbps if item else 0
        estimated = False
        if not bitrate and item and item.length_ms and self.audio and self.audio.source_bytes:
            # Content-Length is the encoded file, not the decoded PCM stream.
            average = round(self.audio.source_bytes * 8 / item.length_ms)
            if 8 <= average <= 999:
                bitrate, estimated = average, True
        holding = bool(self.retry or self.retrying_download or (self.offline and item))
        if self.client.session is None:
            self._cancel_sleep()
        snapshot = {
            "hasStationCache": self.station_art_cache is not None,
            "sleepUntil": self._sleep_until,
            "connected": self.client.session is not None,
            "sessionNotice": getattr(self.client, "session_notice", ""),
            "keychainLocked": getattr(getattr(self.client, "session_store", None), "needs_authorization", False) is True,
            "savedSession": bool(getattr(self.client, "saved_session", False)),
            "keepSignedIn": getattr(self.client, "keep_signed_in", False) is True,
            "restoreRetryable": getattr(self.client, "restore_retryable", False) is True,
            "stationPreview": bool(self.stations and not self.stations_loaded),
            "stationRefreshActive": self.station_refresh is not None,
            "stationsPending": self.client.session is not None and not self.stations_loaded,
            "status": "Paused" if self.paused or holding else "Playing" if self.started else "Stopped",
            "reconnecting": holding and not self.paused,
            "trackId": self.track_key,
            "title": item.name if item else "",
            "artist": item.artist if item else "",
            "album": item.album if item else "",
            "positionMs": self.position,
            "outputDelayMs": self.audio.output_delay_ms if self.audio else 0,
            "lengthMs": item.length_ms if item else 0,
            "stationPath": station,
            "switchingStation": switching_station,
            "stationName": self.stations.get(station, ""),
            "isAd": bool(item and item.kind == "AudioAdItem"),
            "canGoNext": bool(item and item.can_skip and not holding),
            "skipReason": ("Ads cannot be skipped." if item and item.kind == "AudioAdItem"
                           else "Pandora has not enabled skipping this track." if item and not item.can_skip else ""),
            "canRate": bool(self.started and item and item.can_rate and not holding),
            "canSnooze": bool(self.started and item and item.can_snooze and not holding),
            "loved": bool(item and item.rating == "UP"),
            "thumbedDown": bool(item and item.rating == "DOWN"),
            "volume": self.track_volume,
            "volumeSupported": self.track_volume is not None,
            "audioStream": self.audio.stream_name if self.audio else "",
            "sourceKbps": bitrate,
            "sourceKbpsEstimated": estimated,
            "decoderGapMs": self.audio.longest_gap_ms if self.audio else 0,
            "highQualityAvailable": getattr(self.client, "high_quality_available", None) is not False,
            "accountQualityOff": getattr(self.client, "high_quality_enabled", None) is False,
        }
        if self.library_changed:
            snapshot["stations"] = [self.station_row(key, name) for key, name in self.stations.items()]
            if self.stations or self.stations_loaded or (self.client.session is None and self.station_art_scope is not None):
                self._station_art_library(snapshot["stations"])
            self.library_changed = False
            if self.station_art_cache is not None:
                self.station_art_changed = True
        if self.station_art_changed:
            # Null means the cache owns an in-flight download. A missing entry
            # permits the tile to fall back to its public URL after a failure.
            snapshot["stationCoverFiles"] = self._station_cover_files()
            self.station_art_changed = False
        if self.cover_changed:
            snapshot["artwork"] = self.cover
            self.cover_changed = False
        self._extend_snapshot(snapshot)
        self.emit("state", snapshot)

    def _report_progress(self, generation, position):
        # During a slow server acknowledgement a stream of ticks can fill
        # the inbox, dropping real controls and replaying old positions. Only
        # replace the tail, never cross a control or a track boundary.
        inbox = self.inbox
        with inbox.mutex:
            tail = inbox.queue[-1] if inbox.queue else None
            if tail and tail[:2] == ("progress", generation):
                inbox.queue[-1] = ("progress", generation, max(position, tail[2]))
                return
        with suppress(Full):
            inbox.put_nowait(("progress", generation, position))

    def _renderer_for(self, item):
        return self.render

    def _render(self, item, audio, generation):
        def report(position):
            if not audio.cancelled:
                audio.mark_progress(monotonic())
                self._report_progress(generation, position)

        try:
            self._renderer_for(item)(item.url, report, control=audio)
        except ConnectionUnavailable:
            outcome = "download-interrupted"
        except AudioUrlExpired:
            outcome = "expired"
        except (PandoraError, OSError, ValueError, HTTPException):
            outcome = "failed"
        else:
            outcome = "finished"
        if not audio.cancelled:
            self.inbox.put((outcome, generation, 0))

    def _cover_sources(self, generation, urls, reader, artist, album):
        yield from urls
        if reader is None or generation != self.generation or self.artwork_stopped.is_set():
            return
        # Only the isolated reader may issue requests on this worker.
        with suppress(PandoraError, OSError, ValueError, HTTPException):
            alternatives = reader.album_covers(artist, album)
            yield from [url for url in alternatives if url not in urls][:2]

    def _load_covers(self):
        while True:
            request = self.cover_requests.get()
            if request is None or self.artwork_stopped.is_set():
                return
            generation, urls = request
            for url in urls:
                if generation != self.generation or self.artwork_stopped.is_set():
                    break
                # Missing, purged, or unreadable artwork is not a playback error.
                with suppress(OSError, ValueError, HTTPException):
                    art = self.load_artwork(url)
                    if art:
                        self._publish_result(("cover", generation, art),
                                              lambda: generation == self.generation)
                        break

    def _volume_job(self):
        if not self.audio or self.volume_pending or self.volume_failures >= 3:
            return
        self.volume_pending = True
        generation, name, target = self.generation, self.audio.stream_name, self.requested_volume

        def set_level():
            self.inbox.put(("volume", generation, (target, self.update_volume(name, target))))

        Thread(target=set_level, daemon=True).start()

    def _set_volume(self, target):
        if type(target) not in (int, float) or not 0 <= target <= 1:
            raise PandoraError("Invalid native volume level.")
        if self.audio is None or target == self.requested_volume:
            return
        self.requested_volume = target
        self.volume_failures = 0
        self._volume_job()

    def _cancel_retry_timer(self):
        if self.retry_timer is not None:
            self.retry_timer.cancel()
            self.retry_timer = None

    def _hold(self, operation):
        self._cancel_retry_timer()
        self.retrying_download = False
        self.retry = operation
        if self.audio and not self.audio.paused:
            self.audio.set_paused(True)
        if not self.paused and not self.offline:
            # Network requests stay on the serialized player queue. A delayed
            # callback cannot resume a different song or override a user pause.
            generation = self.generation
            timer = Timer(self.retry_delay, lambda: self.inbox.put(("retry", generation, timer)))
            self.retry_timer = timer
            self.retry_timer.daemon = True
            self.retry_timer.start()
            self.retry_delay = min(30, self.retry_delay * 2)
        self.snapshot()

    def _recover(self):
        if self.offline or self.paused:
            return
        self._cancel_retry_timer()
        operation = self.retry
        try:
            if operation == "select":
                self._start_selected_station(self.stopped_station)
                return
            if operation == "ended":
                self._start(self.client.recover_end(self.item, self.position))
                return
            if operation == "started":
                self._confirm_started()
            if operation == "download":
                # Reuse this item's URL and transport. Progressive renderers
                # retain the last played position across a network interruption.
                self.retrying_download = True
                self._start_renderer()
        except ConnectionUnavailable:
            self._hold(operation)
            return
        except (PandoraError, OSError, ValueError, HTTPException, RecursionError):
            self.close(stopped_station=self.item.source if self.item else self.stopped_station)
            raise
        self.retry = ""
        if not self.retrying_download:
            self.retry_delay = 1
        if self.audio:
            self.audio.set_paused(False)
        self.snapshot()

    def _network_changed(self, online):
        if self.offline == (not online) and not (online and self.retry):
            return
        reconnected = self.offline and online
        self.offline = not online
        if (reconnected and self.stations_loaded and self.station_art_scope
                and len(self.station_art_paths) < len(self.station_art_scope)):
            self.library_changed = True
            self.snapshot()
        if self.item is None and not self.retry:
            return
        if self.offline:
            self._cancel_retry_timer()
            if self.audio:
                self.audio.set_paused(True)
            self.snapshot()
        elif not self.paused:
            self._recover()
        else:
            self.snapshot()

    def close(self, *, stopped_station="", replacing=False):
        self.interrupted_track = ""
        self._cancel_retry_timer()
        self.retry = ""
        self.retry_delay = 1
        self.retrying_download = False
        if self.audio is not None:
            if replacing:
                self.audio.retire_for_next_track()
            else:
                self.audio.stop()
        self.generation += 1
        self.item = self.audio = None
        self.stopped_station = stopped_station
        self.started = self.paused = False
        self.resume_after_interruption = False
        self.position = 0
        self.refresh_collection = False
        self.track_volume = None
        self.volume_pending = False
        self.volume_failures = 0
        with suppress(Empty):
            self.cover_requests.get_nowait()
        self.cover = {}
        self.cover_changed = True

    def _start_renderer(self):
        Thread(target=self._render, daemon=True,
               args=(self.item, self.audio, self.generation)).start()

    def _start(self, item, *, refresh_collection=False):
        self.close(replacing=item is not None)
        if item is not None:
            self.item = item
            self.audio = self.audio_control()
            self.refresh_collection = refresh_collection
            if self.offline:
                self._hold("download")
            else:
                self._start_renderer()
            reader = None
            if (item.kind == "TrackItem" and item.artist and item.album and not self.offline
                    and not getattr(self, "in_personal", False) and self.client.session
                    and hasattr(self.client, "catalog_reader")):
                reader = self.client.catalog_reader()
            if item.cover_url or reader is not None:
                urls = (item.cover_url, *item.cover_fallbacks) if item.cover_url else ()
                sources = self._cover_sources(self.generation, urls, reader, item.artist, item.album)
                self.cover_requests.put_nowait((self.generation, sources))
                if self.cover_worker is None:
                    self.cover_worker = Thread(target=self._load_covers, daemon=True)
                    self.cover_worker.start()
        self.snapshot()

    def _login(self, value):
        if (self.client.session is not None or self.item is not None
                or not isinstance(value, dict)):
            raise PandoraError("Direct sign-in is unavailable for this session.")
        self.client.login(value.get("email"), value.get("password"), value.get("keepSignedIn") is True)
        self._first_library()
        self.snapshot()

    def _preview(self, rows):
        self.stations = dict(rows)
        self.stations_loaded = False
        self.library_changed = True
        self.snapshot()

    def _continue_library(self, rows):
        self._refresh_preview(rows)
        self._preview(rows)
        return True

    @property
    def _has_station_cache(self):
        return isinstance(getattr(self.client, "station_cache", None), (str, Path))

    def _first_library(self):
        if self._has_station_cache:
            rows = self.client.stations(first_page=self._continue_library)
            if rows is None:
                return
        else:
            rows = self.client.stations()
        self.stations = dict(rows)
        self.stations_loaded = True
        self.library_changed = True

    def _refresh_preview(self, page=None, *, required_station=None):
        job = self.station_refresh = self.client.station_refresh(page, required_station=required_station)

        def fetch():
            job.fetch()
            self._publish_result(("library", 0, job), lambda: self.station_refresh is job)

        Thread(target=fetch, daemon=True).start()

    def _finish_refresh(self, job):
        if job is not self.station_refresh:
            return
        self.station_refresh = None
        try:
            rows = job.apply(self.client)
        except (PandoraError, OSError, ValueError, HTTPException):
            if self.client.session is None:
                self.close()
                raise
            # Keep usable cached rows. The normal station retry timer can
            # revalidate them without blocking play, pause or sign-out.
            rows = None
        if rows is not None:
            self.stations = dict(rows)
            self.stations_loaded = True
            self.library_changed = True
        self.snapshot()

    def _cached_rows(self):
        return self.client.cached_stations() if self._has_station_cache else None

    def _restore(self):
        try:
            # An already connected player may be reattaching after shell reload.
            if self.client.restore():
                self.stopped_station = ""
                self.stations_loaded = False
                rows = self._cached_rows()
                if rows:
                    self._refresh_preview()
                    self._preview(rows)
                    return
                self.snapshot()
                try:
                    self._first_library()
                except (PandoraError, OSError, ValueError, HTTPException):
                    if self.client.session is None:
                        raise
                    self.library_changed = True
            self.snapshot()
        finally:
            self.emit("authFinished", {"action": "restore"})

    def _sign_out(self):
        self._cancel_sleep()
        self.station_refresh = None
        self.close()
        self.stations.clear()
        self.stations_loaded = False
        self.factories.clear()
        self.station_origins.clear()
        self.library_changed = True
        self._station_art_library([])
        if self.station_art_cache is not None:
            self.station_art_cache.set_library(())
        other_session_saved = False
        try:
            other_session_saved = bool(self.client.sign_out())
            self.snapshot()
        finally:
            self.emit("authFinished", {"action": "sign-out", "otherSessionSaved": other_session_saved})

    def _search(self, value):
        self.factories.clear()
        query = value.get("query")
        if not isinstance(query, str) or not query.strip() or len(query) > 128:
            raise PandoraError("Enter a Pandora search of up to 128 characters.")
        self.factories = dict(self.client.search_factories(query))
        results = []
        for key, name in self.factories.items():
            kind, title, subtitle = getattr(self.client, "search_details", {}).get(key, ("station", name, ""))
            result = {"musicId": key, "title": title, "subtitle": subtitle, "type": kind}
            image = getattr(self.client, "search_images", {}).get(key)
            if isinstance(image, str) and image:
                result["thumbnail"] = public_thumbnail(image)
            results.append(result)
        return {"results": results}

    def _select_item(self, station):
        return self.client.select(station)

    def _start_selected_station(self, station, *, refresh_collection=False):
        if self.item is not None:
            # A station switch is explicit: silence the previous stream before
            # asking the provider. Errors must not leave it playing under the
            # user's new selection, and queued old audio events are stale.
            self.close(stopped_station=station)
            # The old stream is gone, but the listener is still in the player.
            # Only this intermediate snapshot is a handoff. Failure, sign-out
            # and explicit stop publish ordinary idle snapshots.
            self.snapshot(switching_station=True)
        else:
            self.stopped_station = station
        item = self._select_item(station)
        if item is not None and item.source != station:
            raise PandoraError("Pandora returned an item from a different station.")
        self._start(item, refresh_collection=refresh_collection)

    def _play_station(self, station):
        if self.item is not None and self.item.source == station:
            self._transport("resume")
            return
        if not self.offline:
            try:
                self._start_selected_station(station)
                return
            except ConnectionUnavailable:
                pass
        self.close(stopped_station=station)
        self._hold("select")

    def _create(self, value):
        factory = value.get("factory")
        if not isinstance(factory, str) or factory not in self.factories:
            raise PandoraError("Choose a station from the current search results.")
        play = value.get("playAfter", True)
        if not isinstance(play, bool):
            raise PandoraError("Choose Add or Add and play.")
        key = next((s for s, origin in self.station_origins.items()
                    if origin == factory and s in self.stations), None)
        if not key:
            key, name = self.client.create_station(factory)
            self.stations[key] = name
            self.station_origins[key] = factory
            self.library_changed = True
            self.snapshot()
        result = {"station": self.station_row(key, self.stations[key]), "playAfter": play}
        # A successful library change must survive a separate playback failure.
        # Retrying playback must never submit a second station creation.
        if play:
            try:
                if self.item is not None and self.item.source == key:
                    self._transport("resume")
                else:
                    self._start_selected_station(key, refresh_collection=True)
            except (PandoraError, OSError, ValueError, HTTPException):
                self.snapshot()  # Terminate a failed handoff without retrying creation.
                result["playbackError"] = "Station saved. Choose it in Stations to retry playback."
        return result

    def _edit_station(self, key, action, name):
        self.stations = dict(self.client.edit_station(key, action, name))

    def _station_command(self, name, value):
        request = value.get("request") if isinstance(value, dict) else None
        if type(request) is not int or not 0 < request < 2**53:
            raise PandoraError("Malformed native station command.")
        try:
            if name == "edit-station":
                key = value.get("key")
                action = value.get("action")
                if not isinstance(key, str) or key not in self.stations or self.stations[key] != value.get("original"):
                    raise PandoraError("The station changed. Refresh your stations and try again.")
                if action == "remove" and self.item and self.item.source == key:
                    raise PandoraError("Play a different station before removing this one.")
                self._edit_station(key, action, value.get("name"))
                if action == "remove":
                    self.station_origins.pop(key, None)
                    if self.stopped_station == key:
                        self.stopped_station = ""
                self.library_changed = True
                self.snapshot()
                result = {"action": action, "key": key}
            else:
                result = self._search(value) if name == "search" else self._create(value)
        except PandoraError as error:
            result = {"error": str(error)}
        except (OSError, ValueError, HTTPException):
            result = {"error": "The native player could not complete that station request."}
        if self.client.session is None:
            self.close()
            self.snapshot()
        self.emit(name, {"request": request, **result})

    def _report_playback(self, event, item, position):
        self.client.event(event, item, position)

    def _transport(self, action):
        # An explicit Pause during a call must win even if already paused.
        self.resume_after_interruption = False
        if self.retry or (self.offline and self.item):
            self.paused = not self.paused if action == "toggle" else action == "pause"
            if self.paused or self.offline:
                self._cancel_retry_timer()
                self.snapshot()
            else:
                self._recover()
            return
        if self.item is None:
            if action != "pause" and self.client.session is not None and self.stopped_station in self.stations:
                self._play_station(self.stopped_station)
            return
        paused = not self.paused if action == "toggle" else action == "pause"
        if self.paused == paused:
            return
        if not paused and self.item.kind == "live":
            # A broadcast opens a new connection. Confirm on its first audio tick.
            self.started = False
        self.audio.set_paused(paused)
        self.paused = paused
        self.snapshot()
        if self.started:
            try:
                self._report_playback("paused" if paused else "started", self.item, self.position)
            except ConnectionUnavailable:
                if not paused:
                    self._hold("started")

    def _audio_session(self, control, event):
        if control is not self.audio or self.item is None:
            return
        if event == "interrupted" and not self.paused:
            self._transport("pause")
            self.resume_after_interruption = True
        elif event == "resume-allowed" and self.resume_after_interruption:
            self._transport("resume")
        elif event == "disconnected":
            self._transport("pause")
        elif event == "reset":
            self.command("stop", None)

    def _widget(self, action, target):
        # Recheck on the serialized player queue. A tap can sit behind a
        # station change or a skip even after the intent checked its snapshot.
        if action == "play":
            if target in self.stations and self.client.session is not None:
                self.command("play", target)
            return
        if not self.item or target != self.track_key:
            return
        if action in ("pause", "resume", "stop", "next", "snooze"):
            self.command(action, target)
        elif action in ("love", "unlove", "ban", "unban"):
            rating = "UP" if action in ("love", "unlove") else "DOWN"
            if action.startswith("un"):
                if self.item.rating != rating:
                    return
                rating = ""
            self.command("rate", {"track": target, "rating": rating})

    def _rate(self, value):
        if not isinstance(value, dict):
            raise PandoraError("Malformed native rating command.")
        item = self.item
        if not self.started or not item or value.get("track") != self.track_key or not item.can_rate:
            return
        rating = value.get("rating")
        if rating == item.rating:
            return
        rated = self.client.rate(item, rating, self.position)
        if rated.index != item.index:
            # A thumbs-down may also advance the server-managed station.
            self._start(rated)
        else:
            self.item = rated
            self.snapshot()

    def _snooze(self, track):
        item = self.item
        if not self.started or not item or track != self.track_key or not item.can_snooze:
            return
        result = self.client.snooze(item, self.position)
        # The change is saved even when the following track cannot be loaded.
        self.item = replace(item, can_snooze=False)
        self.snapshot()
        following = self.client.after_snooze(item, self.position, result)
        if following:
            self._start(following)

    def _cancel_sleep(self):
        timer, self._sleep_timer = self._sleep_timer, None
        self._sleep_until = 0
        if timer is not None:
            timer.cancel()

    def _set_sleep(self, minutes):
        if type(minutes) is not int or not 0 <= minutes <= 180:
            raise PandoraError("Choose a sleep timer of up to three hours.")
        self._cancel_sleep()
        if minutes and self.client.session is not None:
            # Never call the renderer on a timer thread. The queue verifies
            # the identity again in case cancellation raced with delivery.
            def expire():
                self._publish_result(("sleep", 0, timer), lambda: self._sleep_timer is timer)

            timer = Timer(minutes * 60, expire)
            timer.daemon = True
            self._sleep_until = int((time() + minutes * 60) * 1000)
            self._sleep_timer = timer
            timer.start()
        self.snapshot()

    def command(self, name, value):
        if name == "repair-station-art":
            self._repair_station_art(value)
            return
        if name == "clear-station-cache":
            if self.station_art_cache is not None:
                self.station_art_generation = self.station_art_cache.set_library(())
                self.station_art_scope = ()
                self.station_art_paths.clear()
                self.station_art_repaired.clear()
                self.station_art_pending.clear()
                self.station_art_changed = True
                self.snapshot()
            return
        if name == "sleep-timer":
            self._set_sleep(value)
            return
        # Keep interruptions on the playback queue. A route loss, a manual
        # pause or a new track cancels the system's permission to resume.
        if name == "interrupt":
            if self.item and not self.paused:
                self.interrupted_track = self.track_key
                self._transport("pause")
            return
        if name in ("interrupt-resume", "interrupt-end"):
            track, self.interrupted_track = self.interrupted_track, ""
            if name == "interrupt-resume" and self.paused and track and track == self.track_key:
                self._transport("resume")
            return
        if name in ("pause", "resume", "toggle", "play", "stop"):
            self.interrupted_track = ""
        if name in ("next", "rate", "snooze") and (self.retry or self.offline or self.retrying_download):
            return
        if name == "check-connection" and value is None:
            self.client.check_connection()
            self.emit("authFinished", {"action": "check-connection"})
        elif name == "login":
            self._login(value)
        elif name == "restore":
            store = getattr(self.client, "session_store", None)
            if value == "authorize" and getattr(store, "needs_authorization", False) is True:
                store.authorize_next = True
                try:
                    self._restore()
                finally:
                    store.authorize_next = False
            else:
                self._restore()
        elif name == "sign-out":
            self._sign_out()
        elif name in ("search", "create", "edit-station"):
            self._station_command(name, value)
        elif name == "play":
            if not isinstance(value, str) or value not in self.stations:
                raise PandoraError("Choose a station in the Pandora collection.")
            self._play_station(value)
        elif name in ("toggle", "resume", "pause"):
            self._transport(name)
        elif name == "rate":
            self._rate(value)
        elif name == "snooze":
            self._snooze(value)
        elif name == "volume":
            self._set_volume(value)
        elif name == "refresh-stations":
            if self.client.session is None:
                raise PandoraError("Sign in to Pandora first.")
            if self.station_refresh is not None:
                return
            if self.stations and not self.stations_loaded and self._has_station_cache:
                self._refresh_preview()
                self.snapshot()
                return
            stations = dict(self.client.stations())
            self.stations = stations
            self.stations_loaded = True
            self.library_changed = True
            self.snapshot()
        elif name == "next":
            # A second click on the same track must not skip the following song.
            if value is not None and value != self.track_key:
                return
            if self.item is not None and self.item.can_skip:
                self._start(self.client.event("skip", self.item, self.position))
        elif name == "stop":
            item = self.item
            if item is None:
                if self.retry:
                    self.close(stopped_station=self.stopped_station)
                    self.snapshot()
                return
            was_playing, position = self.started and not self.paused and not self.offline and not self.retry, self.position
            self.close(stopped_station=item.source)
            self.snapshot()
            if was_playing:
                self._report_playback("paused", item, position)
        else:
            raise PandoraError("Unknown native player command.")

    def _confirm_started(self):
        self._report_playback("started", self.item, self.position)
        self.started = True
        if self.refresh_collection:
            self.refresh_collection = False
            # Creation already confirmed this station. Refresh its place in
            # the library without holding playback controls behind every page.
            if self._has_station_cache:
                self._refresh_preview(required_station=self.item.source)

    def audio_event(self, event, generation, payload):
        if self.generation != generation or self.item is None:
            return
        if event == "cover":
            if payload:
                self.cover = payload
                self.cover_changed = True
                self.snapshot()
        elif event == "volume":
            self.volume_pending = False
            target, level = payload
            if target != self.requested_volume:
                self._volume_job()
                return
            self.volume_failures = self.volume_failures + 1 if level is None else 0
            self.track_volume = level
            self.snapshot()
        elif event == "download-interrupted":
            self._hold("download")
        elif event == "progress":
            if self.track_volume is None:
                self._volume_job()
            if self.paused or self.offline or self.retry:
                return
            self.position = max(self.position, payload)
            if self.retrying_download and self.position:
                self.retrying_download = False
                if self.item.kind != "live":
                    self.retry_delay = 1
            if self.position and not self.started:
                try:
                    self._confirm_started()
                except ConnectionUnavailable:
                    self._hold("started")
                    return
            self.snapshot()
        elif event == "finished" and self.started:
            if self.offline or self.paused:
                self._hold("ended")
                return
            try:
                self._start(self.client.event("ended", self.item, self.position))
            except ConnectionUnavailable:
                self._hold("ended")
        elif event == "expired":
            # Fetching another fragment could skip a song or ad. Wait for Play.
            raise PandoraError("The audio link expired. Press Play to reconnect to the station.")
        else:
            raise PandoraError("The native audio stream stopped.")

    def dispatch(self, kind, generation, value):
        try:
            if kind == "sleep":
                if value is not None and value is self._sleep_timer:
                    self._cancel_sleep()
                    self.command("pause", None)
                    self.snapshot()
            elif kind == "library":
                self._finish_refresh(value)
            elif kind == "station-art":
                if generation != self.station_art_generation:
                    return
                # An overlapping refresh may retry the same library generation.
                # A failure can clear pending before the successful retry arrives.
                # Let success win in either order without replaying identical hits.
                changes = {url: path for url, path in value.items()
                           if path and self.station_art_paths.get(url) != path
                           and url in (self.station_art_scope or ())}
                if changes or self.station_art_pending.intersection(value):
                    self.station_art_pending.difference_update(value)
                    self.station_art_paths.update(changes)
                    self.station_art_changed = True
                    self.snapshot()
            elif kind == "network":
                self._network_changed(value)
            elif kind == "audio-session":
                self._audio_session(generation, value)
            elif kind == "widget":
                self._widget(*value)
            elif kind == "retry":
                if generation == self.generation and value is self.retry_timer and value is not None:
                    self._recover()
            elif kind == "input":
                request = value if isinstance(value, dict) else json.loads(value)
                if not isinstance(request, dict):
                    raise PandoraError("Malformed native player command.")
                self.command(request.get("action"), request.get("value"))
            elif kind == "media":
                self.emit("mediaCommand", {})
                self.command(*value)
            else:
                self.audio_event(kind, generation, value)
        except (PandoraError, OSError, ValueError, HTTPException, RecursionError) as error:
            if self.client.session is None:
                self.close()
            elif kind not in ("input", "media", "widget") and (self.item is not None or self.retry):
                self.close(stopped_station=self.item.source if self.item else self.stopped_station)
            self.snapshot()
            message = str(error) if isinstance(error, PandoraError) else "The native player could not complete that action."
            self.emit("error", {"message": message})


def serve(client, source, output, *, render=render_audio, artwork=load_artwork, volume=pulse_volume,
          media_keys=False, session=None):
    desktop = None

    def emit(kind, payload):
        nonlocal desktop, media_keys
        if session is None:
            print(json.dumps({"type": kind, **payload}), file=output, flush=True)
        elif session.output is not None:
            replaceable = kind == "state" and not {"stations", "artwork", "stationCoverFiles", "radioMatches"}.intersection(payload)
            session.send(json.dumps({"type": kind, **payload}), replaceable=replaceable)
        if kind != "state":
            return
        if media_keys and payload["stationPath"]:
            # Load stock GIO only on first playback. A minimal desktop without
            # its bindings can still play through the panel.
            media_keys = False
            with suppress(ImportError, ValueError):
                from native_pandora_mpris import MediaKeys
                desktop = MediaKeys(media_command)
        if desktop:
            desktop.update(payload)

    def media_command(action, value):
        # Only the bridge thread may touch Pandora or change the audio stream.
        bridge.inbox.put_nowait(("media", 0, (action, value)))

    def receive():
        try:
            while line := source.readline(MAX_COMMAND + 1):
                if len(line) > MAX_COMMAND:
                    break
                bridge.inbox.put(("input", 0, line))
                del line
        except (OSError, ValueError):
            pass
        finally:
            bridge.inbox.put(("exit", 0, None))

    quitting = Event()

    class PlayerQuit(BaseException):
        pass

    def request_quit():
        # Private session input asks this exact process to exit. Interrupt a
        # pending network call rather than waiting behind it in the inbox.
        quitting.set()
        os.kill(os.getpid(), signal.SIGTERM)

    def interrupt(_signal, _frame):
        if quitting.is_set():
            raise PlayerQuit
        raise KeyboardInterrupt

    station_cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    if hasattr(client, "station_cache") and client.station_cache is None:
        client.station_cache = station_cache / "micro-pandora" / "stations.json"
    from radio_bridge import RadioPlaybackBridge
    from radio_logos import RadioLogos
    from radio_audio import RadioControl, render_live
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "micro-pandora"
    def live_tags(control, pair):
        try:
            bridge.inbox.put_nowait(("audio-session", control, pair))
            return True
        except Full:
            return False

    def render_broadcast(url, progress, *, control):
        return render_live(url, progress, control=control, metadata=live_tags)

    bridge = RadioPlaybackBridge(
        client, emit, render=render, artwork=artwork, volume=volume, audio_control=RadioControl,
        render_live=render_broadcast, directory=state, metadata=True,
        logos=RadioLogos(station_cache / "micro-pandora" / "radio-logos" / "station-art", bundled=True),
        station_art_cache=StationArtCache(station_cache / "micro-pandora-station-art"))
    signal.signal(signal.SIGTERM, interrupt)
    if session is None:
        Thread(target=receive, daemon=True).start()
    else:
        Thread(target=session.receive, args=(bridge.inbox, MAX_COMMAND, request_quit), daemon=True).start()
    try:
        if session is None:
            bridge.snapshot()
        while True:
            kind, generation, value = bridge.inbox.get()
            if kind == "exit":
                return
            if kind in ("attach", "detach"):
                session.attach(value)
                if kind == "attach":
                    # The new controller has no cached library or artwork.
                    bridge.library_changed = bridge.cover_changed = True
                    bridge.snapshot()
                continue
            try:
                bridge.dispatch(kind, generation, value)
            finally:
                # A login command contains a password. Drop it before waiting for more input.
                value = None
    except PlayerQuit:
        pass
    finally:
        bridge.shutdown()
        if session is not None:
            session.attach(None)
        if desktop:
            desktop.close()
