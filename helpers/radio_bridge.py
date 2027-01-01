"""Merge local live stations with the station library on the playback queue."""

from contextlib import suppress
from dataclasses import replace
from pathlib import Path
from threading import Thread

from live_radio import radio_library
from native_pandora import Item, PandoraError
from native_pandora_bridge import PlaybackBridge
from radio_session import RadioSession


class RadioPlaybackBridge(RadioSession, PlaybackBridge):
    def __init__(self, client, emit, *, directory, render_live, logos=None, **kwargs):
        super().__init__(client, emit, **kwargs)
        self.directory = Path(directory)
        self.render_live = render_live
        self.logos = logos
        self._logo_files = {}
        self._logo_jobs = {}
        self._logo_queue = {}
        self.radio = None
        self.broadcasts = {}
        self._added_radio = None
        self._logo_generation = None
        self._session_device = None
        self._requested = None
        self._searching = False
        self._matches = None
        self._stable_position = 0

    def _bind_radio(self):
        device = getattr(self.client, "_device", None) if self.client.session and not getattr(self, "in_personal", False) else None
        if not isinstance(device, str):
            device = None
        if device == self._session_device:
            return
        self._session_device = device
        self._requested = self._matches = None
        self.radio = None
        self._added_radio = None
        self.broadcasts.clear()
        self._logo_files.clear()
        self._logo_queue.clear()
        self.station_art_changed = True
        self.library_changed = True
        if not device:
            return
        self.radio, self._pin_scope = radio_library(self.directory, self.client)
        if self.radio is None:
            return
        with suppress(PandoraError):
            self.broadcasts = {row["path"]: row for row in self.radio.stations()}

    def _logo(self, key, *, priority=False):
        url = self.broadcasts.get(key, {}).get("logo")
        if not self.logos or not url:
            return
        path = self.logos.local(url)
        if path:
            self._logo_files[key] = path.as_uri()
        elif key not in self._logo_jobs:
            self._logo_files.pop(key, None)
            self._logo_queue[key] = url
            if priority:
                # Only the selected station jumps ahead of saved tiles.
                self._logo_queue = {key: url, **self._logo_queue}
            self._start_logo_jobs()

    def _start_logo_jobs(self):
        def load(key, url):
            result = None
            try:
                result = self.logos.fetch(url)
            finally:
                self._publish_result(("radio-logo", key, (url, result)), lambda: True)

        while self._logo_queue and len(self._logo_jobs) < 3 and not self.artwork_stopped.is_set():
            key = next(iter(self._logo_queue))
            url = self._logo_jobs[key] = self._logo_queue.pop(key)
            Thread(target=load, args=(key, url), daemon=True, name="station-logo").start()

    def _start_search(self):
        # The player owns queue state. Only immutable public directory data
        # crosses to the worker, and intermediate keystrokes can be dropped.
        if not self._requested or self._searching:
            return
        request = self._requested
        radio, query, limit = request
        self._searching = True

        def find():
            matches = []
            with suppress(PandoraError):
                matches = radio.search_tiles(query, self.logos, limit=limit)
            self._publish_result(("radio-results", request, matches), lambda: True)

        Thread(target=find, daemon=True, name="radio-search").start()

    def _extend_snapshot(self, snapshot):
        self._radio_state(snapshot)
        if self._matches is not None:
            snapshot["radioQuery"], snapshot["radioMatches"] = self._matches
            self._matches = None
        if snapshot["stationPath"].startswith("FM:"):
            snapshot["skipReason"] = ""

    def dispatch(self, kind, generation, value):
        if kind == "radio-results":
            self._searching = False
            if generation == self._requested:
                self._requested = None
                self._matches = generation[1], value
                self.snapshot()
            else:
                self._start_search()
            return
        if kind == "radio-logo-failed":
            key = generation
            if isinstance(key, str) and self.logos and value and self._logo_files.get(key) == value:
                self.logos.invalidate(self.broadcasts[key]["logo"])
                del self._logo_files[key]
                self.station_art_changed = True
                self.snapshot()
            return
        if kind != "radio-logo":
            return super().dispatch(kind, generation, value)
        key = generation
        url, path = value
        self._logo_jobs.pop(key, None)
        self._start_logo_jobs()
        # Only publish to a current saved row. A slow logo for a different
        # station can update its tile without replacing the playing cover.
        if path and self.client.session and self.broadcasts.get(key, {}).get("logo") == url:
            self._logo_files[key] = path.as_uri()
            self.station_art_changed = True
            self.snapshot()

    def _station_art_library(self, rows):
        if self._added_radio:
            # One local addition cannot invalidate the Pandora art library.
            self.station_art_changed = True
            return
        super()._station_art_library(rows)
        if self.logos:
            self._logo_files.clear()
            self._logo_queue.clear()
            for row in rows:
                if row.get("live"):
                    self._logo(row["path"])
            self.station_art_changed = True

    def _station_cover_files(self):
        return {**super()._station_cover_files(), **self._logo_files}

    def snapshot(self, *, switching_station=False):
        self._bind_radio()
        if self.library_changed:
            # A fresh collection, a late preview or an edit may replace the
            # Pandora rows. The independently owned radio rows always survive.
            self.stations = {k: v for k, v in self.stations.items() if not k.startswith("FM:")}
            self.stations.update((key, row["name"]) for key, row in self.broadcasts.items())
        # A local tune needs no service call. Keep the handoff lightweight
        # and let the renderer start before touching tiles or the logo cache.
        if self._added_radio and not switching_station:
            self.library_changed = True
            if not self.item or self.item.source != self._added_radio:
                self._logo(self._added_radio)
        if self.item and self.item.kind == "live":
            if self._logo_generation != self.generation:
                self._logo_generation = self.generation
                self._logo(self.item.source, priority=True)
                self.station_art_changed = True
            url = self._logo_files.get(self.item.source)
            art = {"artUrl": url} if url else {}
            if self.cover != art:
                self.cover = art
                self.cover_changed = True
        super().snapshot(switching_station=switching_station)
        if not switching_station:
            self._added_radio = None

    def station_row(self, key, name):
        if key in self.broadcasts:
            # A public call sign is identical for every listener. Only the
            # local pin record needs an account-specific identity.
            row = dict(self.broadcasts[key], pinKey=key + "@" + self._pin_scope)
            if row.pop("logo", ""):
                row["thumbnail"] = key
            return row
        return super().station_row(key, name)

    def _cached_rows(self):
        rows = super()._cached_rows()
        if rows or not self._has_station_cache:
            return rows
        # A radio-only library is selectable even when the Pandora cache
        # has been purged. Keep the refresh off the playback queue.
        self._bind_radio()
        return [(key, row["name"]) for key, row in self.broadcasts.items()]

    def _save_radio(self, key, *, play=False):
        self._bind_radio()
        if not self.radio:
            raise PandoraError("Sign in before saving a radio station.")
        if key not in self.broadcasts:
            row = self.radio.save(key)
            self.broadcasts[key] = row
            self.stations[key] = row["name"]
            if not self.library_changed:
                self._added_radio = key
            if not play:
                self.snapshot()
        return self.broadcasts[key]

    def command(self, name, value):
        if name == "radio-search":
            self._bind_radio()
            limit = 30
            if isinstance(value, dict):
                limit = value.get("limit", 30)
                value = value.get("query")
            if (self.radio and isinstance(value, str) and 2 <= len(value.strip()) <= 128
                    and type(limit) is int and 0 < limit <= 10000):
                self._requested = self.radio, value, limit
                self._start_search()
            else:
                self._requested = None
                if isinstance(value, str):
                    self._matches = value, []
                    self.snapshot()
            return
        if name == "radio-logo-failed" and isinstance(value, dict):
            self.dispatch(name, value.get("station"), value.get("source"))
            return
        if self.item and self.item.kind == "live":
            if name in ("next", "snooze", "rate"):
                return
            if name == "stop":
                name = "pause"
        if name == "play" and isinstance(value, str) and value.startswith("FM:"):
            self._save_radio(value, play=True)
        super().command(name, value)

    def _create(self, value):
        key = value.get("factory")
        if not isinstance(key, str) or not key.startswith("FM:"):
            return super()._create(value)
        play = value.get("playAfter", True)
        if not isinstance(play, bool):
            raise PandoraError("Choose Save or Add and play.")
        row = self._save_radio(key, play=play)
        if play:
            self._play_station(key)
        return {"station": self.station_row(key, row["name"]), "playAfter": play}

    def _edit_station(self, key, action, name):
        if key not in self.broadcasts:
            return super()._edit_station(key, action, name)
        rows = self.radio.edit_station(key, action, name if action == "rename" else "")
        self.broadcasts = {row["path"]: row for row in rows}
        if self.item and self.item.source == key:
            self.item = replace(self.item, name=self.broadcasts[key]["name"])

    def _select_item(self, station):
        if not station.startswith("FM:"):
            return super()._select_item(station)
        row = self.broadcasts.get(station)
        if not row or not self.radio:
            raise PandoraError("Choose a saved radio station.")
        return Item(station, 0, self.radio.url(station), row["name"], "live", "",
                    row["location"], 0, False)

    def _report_playback(self, event, item, position):
        if item.kind != "live":
            super()._report_playback(event, item, position)

    def _renderer_for(self, item):
        return self.render_live if item.kind == "live" else super()._renderer_for(item)

    def audio_event(self, event, generation, payload):
        if self.generation == generation and self.item and self.item.kind == "live":
            if event == "progress":
                # A new connection can report zero while the previous tune
                # still has a positive playback position. Wait for real audio.
                if not payload:
                    return
                if self.retry_delay > 1 and not (self.paused or self.retry or self.offline):
                    # Use decoded audio, not time spent paused or stalled. The
                    # renderer can report cumulative positions across reconnects.
                    if self.retrying_download or not self.started:
                        self._stable_position = payload + 30_000
                    elif payload >= self._stable_position:
                        self.retry_delay = 1
            # Live audio never reports a completed song or advances Pandora.
            if event in ("finished", "download-interrupted"):
                if self.retry_delay >= 8:
                    message = "The radio station is unavailable. Press Play to try again."
                    self._radio_failure = self.item.source, self._pin_scope, message
                    raise PandoraError(message)
                event = "download-interrupted"
            elif event in ("failed", "expired"):
                message = "This live stream could not play. Press Play to retry."
                self._radio_failure = self.item.source, self._pin_scope, message
                raise PandoraError(message)
        super().audio_event(event, generation, payload)
