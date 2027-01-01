"""Switch between the desktop's original Pandora bridge and an explicitly picked library."""
from contextlib import suppress
from copy import copy
from http.client import HTTPException
from dataclasses import replace
from queue import Full
from threading import Thread

from native_pandora import PandoraError
from radio_bridge import RadioPlaybackBridge
from personal_music import FAVORITES


class MusicPlaybackBridge(RadioPlaybackBridge):
    def __init__(self, pandora, emit, *, personal, embedded_art, **kwargs):
        self.pandora = pandora
        self.personal = personal
        self.embedded_art = embedded_art
        self.original_emit = emit
        self.in_personal = personal.active
        self.pandora_online = None
        self._selection = None
        self._scanning = 0
        self._active_scan = None
        self._adding = None
        self._pending_end = None
        self._index_job = self._indexed_catalog = self._index_rows = None
        self._index_id = 0
        self._locations = []
        self._known_labels = {}
        self._index_skipped = 0
        self._queue_id = 0
        self._rows = []
        self._publish_queue = False
        self._updated_row = None
        super().__init__(personal if self.in_personal else pandora, self.source_emit, **kwargs)
        if self.in_personal:
            self.stations = personal.stations()
            self.stations_loaded = True

    def source_emit(self, kind, payload):
        if kind == "state":
            payload["musicSource"] = "personal" if self.in_personal else "pandora"
            if self.in_personal:
                # Timer, volume and index updates can arrive while a scan is
                # opening the chosen station. Only its result ends that wait.
                if self._selection is not None:
                    payload["switchingStation"] = True
                payload["stationCoverFiles"] = {}
                if self._indexed_catalog is not None and self._indexed_catalog is not self.personal.data:
                    self._clear_index()
                payload["indexBusy"] = self._index_job is not None
                payload["localIndexId"] = self._index_id
                payload["indexSkipped"] = self._index_skipped
                if self._index_rows is not None:
                    payload["localMusic"] = self._index_rows
                    self._index_rows = None
                payload["musicIndex"] = self.personal.cursor
                payload["queueId"] = self._queue_id
                if self._publish_queue:
                    self._publish_queue = False
                    payload["musicQueue"] = self._rows
                elif self._updated_row is not None:
                    payload["musicRow"] = self._updated_row
                self._updated_row = None
                payload["skipReason"] = "" if payload["canGoNext"] else "No more songs in this source."
                # Personal audio must not reuse an account quality or artwork scope.
                payload["highQualityAvailable"] = True
                payload["accountQualityOff"] = False
        self.original_emit(kind, payload)

    def _station_art_library(self, rows):
        if not self.in_personal:
            super()._station_art_library(rows)

    def _network_changed(self, online):
        self.pandora_online = online
        # Local music must keep playing even when Qt reports the internet is down.
        if not self.in_personal:
            super()._network_changed(online)

    def switch_source(self, personal, restore=False):
        if personal == self.in_personal:
            return
        self._adding = None
        self.personal.set_active(personal)
        self._clear_index()
        self._known_labels.clear()
        self._cancel_sleep()
        self.close()
        self.in_personal = personal
        self.client = self.personal if personal else self.pandora
        self.factories.clear()
        self.station_origins.clear()
        self.stations = self.personal.stations() if personal else {}
        self.stations_loaded = personal
        self.library_changed = True
        self.offline = False if personal else self.pandora_online is False
        self.snapshot()
        if not personal:
            if self.client.session is not None:
                self.command("refresh-stations",None)
            elif restore:
                self._restore()

    def _clear_index(self):
        self._index_job = self._indexed_catalog = None
        self._locations = []
        self._index_rows = []
        self._index_skipped = 0
        self._index_id += 1

    def _browse(self):
        if self._index_job is not None:
            return
        self._clear_index()
        job = self._index_job = copy(self.personal)
        known = dict(self._known_labels)
        self.snapshot()

        def read():
            def current():
                return self._index_job is job and not self.artwork_stopped.is_set()
            try:
                result = job.local_index(known, current)
            except Exception:  # Always finish the request, even if a reader fails unexpectedly.
                result = [], [], 1
            self._publish_result(("index-ready", job, result), current)
        Thread(target=read, daemon=True, name="local-music-index").start()

    def _play_station(self, station, location=None):
        if not self.in_personal or (location is None and self.item and self.item.source == station):
            return super()._play_station(station)
        if self._selection and (self._selection[0], self._selection[2]) == (station, location):
            return
        self.close(stopped_station=station)
        # PersonalLibrary replaces its catalog on edits. A shallow copy reads
        # a consistent catalog and cannot mutate the playing queue.
        self._selection = (station, copy(self.personal), location)
        self.snapshot(switching_station=True)
        self._scan()

    def _scan(self):
        # Reserve a second slot for a new choice while an obsolete read unwinds.
        if self._scanning >= 2 or self._selection is None or self._selection is self._active_scan:
            return
        self._scanning += 1
        self._active_scan = self._selection
        job = self._selection
        station, library, location = job

        def resolve():
            def current():
                return self._selection is job and not self.artwork_stopped.is_set()
            try:
                tracks = library.resolve(station, current=current)
                if location is not None and location not in tracks:
                    raise PandoraError("This file is no longer available. Refresh local music.")
                result = tracks, library.describe(station, tracks, current=current)
            except PandoraError as error:
                result = error
            except Exception:  # Never strand the busy flag if a reader fails.
                result = PandoraError("Could not read this music source. Check the drive or connection.")
            self._publish_result(("music-ready", job, result), lambda: True)

        Thread(target=resolve, daemon=True, name="music-source").start()

    def dispatch(self, kind, generation, value):
        if kind == "add-ready":
            if generation is not self._adding:
                return
            self._adding = None
            try:
                if generation.data is not self.personal.data:
                    raise PandoraError("Music library changed. Add the source again.")
                if isinstance(value, PandoraError):
                    raise value
                station, catalog = value
                self.personal.transact(catalog)
                self.switch_source(True)
                self.stations = self.personal.stations()
                self.library_changed = True
                self.snapshot()
                self.emit("musicAdded", {"station": self.station_row(station, self.stations[station])})
            except (PandoraError, OSError, ValueError) as error:
                message = str(error) if isinstance(error, PandoraError) else "Could not save this source."
                self.emit("error", {"message": message})
            return
        if kind == "index-ready":
            if generation is self._index_job and self.in_personal:
                self._index_job = None
                if generation.data is self.personal.data:
                    self._indexed_catalog = generation.data
                    self._locations, self._index_rows, self._index_skipped = value
                else:
                    self._clear_index()
                self.snapshot()
            return
        if kind != "music-ready":
            return super().dispatch(kind, generation, value)
        self._scanning -= 1
        if generation is self._active_scan:
            self._active_scan = None
        if generation is not self._selection:
            self._scan()
            return
        station, library, location = self._selection
        self._selection = None
        if station not in self.stations or library.data is not self.personal.data:
            self.snapshot()
            return
        if isinstance(value, PandoraError):
            self.snapshot()
            self.emit("error", {"message": str(value)})
            return
        tracks, self._rows = value
        self._queue_id += 1
        self._publish_queue = True
        self.personal.queue = tracks
        self.personal.cursor = tracks.index(location) if location is not None else 0
        self._start(self.personal.track(station))

    def command(self, name, value):
        if self._selection and name in ("stop", "pause", "interrupt", "toggle"):
            self._selection = None
            self.snapshot()
            return
        if name == "music-browse":
            if self.in_personal:
                self._browse()
            return
        if name == "music-local":
            if (self.in_personal and self._indexed_catalog is self.personal.data
                    and isinstance(value, dict) and value.get("catalog") == self._index_id
                    and type(value.get("index")) is int and 0 <= value["index"] < len(self._locations)):
                station, location = self._locations[value["index"]]
                if self.item and self.item.url == location:
                    self._transport("resume")
                else:
                    self._play_station(station, location)
            return
        if name == "music-index":
            if not self.in_personal or not self.item or not isinstance(value, dict):
                return
            index = value.get("index")
            if (type(index) is int and 0 <= index < len(self._rows)
                    and value.get("queue") == self._queue_id):
                self.personal.cursor = index
                self._start(self.personal.track(self.item.source))
            return
        if name == "music-source":
            if not isinstance(value, dict) or value.get("source") not in ("personal", "pandora"):
                raise PandoraError("Choose Personal Library or Pandora.")
            self._adding = None
            self.switch_source(value["source"]=="personal", value.get("restore") is True)
            return
        if name == "music-add":
            if self._adding is not None:
                raise PandoraError("Wait for the current music source to finish opening.")
            job = self._adding = copy(self.personal)
            def validate():
                try:
                    result = job.prepare_add(value)
                except PandoraError as error:
                    result = error
                except Exception:
                    result = PandoraError("Could not open this source. Check the drive or connection.")
                self._publish_result(("add-ready", job, result), lambda: self._adding is job)
            Thread(target=validate, daemon=True, name="music-add").start()
            return
        if name in ("sign-out", "login"):
            self._adding = None
        if self.in_personal and name in ("restore", "login", "sign-out", "check-connection"):
            if name != "login":
                self.emit("authFinished", {"action": name})
            return
        super().command(name, value)

    def _create(self, value):
        if not self.in_personal:
            return super()._create(value)
        station = value.get("factory")
        if station not in self.factories or station not in self.stations:
            raise PandoraError("Choose a playlist from the current search.")
        self._play_station(station)
        return {"station": self.station_row(station,self.stations[station])}

    def _rate(self, value):
        super()._rate(value)
        if self.in_personal and self.stations != self.personal.stations():
            saved = self.personal.stations()
            # Keep the currently playing Favorites row until its queue is done.
            if self.item and self.item.source == FAVORITES:
                saved.setdefault(FAVORITES,"Music Favorites")
            self.stations = saved
            self.library_changed = True
            self.snapshot()

    def close(self, **kwargs):
        self._pending_end = None
        if self.in_personal and not kwargs.get("replacing"):
            self._selection = None
            self.personal.queue = []
            self.personal.cursor = -1
            self._rows = []
            self._queue_id += 1
            self._updated_row = None
            self._publish_queue = False
        super().close(**kwargs)

    def _transport(self, action):
        if self._selection is not None and action == "resume":
            return  # Do not replace a specific file selection with its source's first track.
        if self.in_personal and self._pending_end == self.generation and self.paused and action in ("toggle", "resume"):
            self._pending_end = None
            self.paused = False
            self.audio_event("finished", self.generation, 0)
            return
        super()._transport(action)

    def _start_renderer(self):
        if self.in_personal:
            self.audio.personal = True
            generation = self.generation
            def tag(metadata):
                with suppress(Full):
                    self.inbox.put_nowait(("personal-meta",generation,metadata))
            self.audio.metadata = tag
        super()._start_renderer()

    def audio_event(self, event, generation, payload):
        if self.in_personal and generation == self.generation and self.item:
            if event == "finished":
                if self.paused:
                    self._pending_end = generation
                    return
                following = self.client.event("ended",self.item,self.position)
                if following is not None:
                    self._start(following)
                else:
                    station = self.item.source
                    self.close(stopped_station=station)
                    self.stations = self.personal.stations()
                    self.library_changed = True
                    self.snapshot()
                return
            if event in ("failed","expired","download-interrupted"):
                raise PandoraError("Couldn’t play this personal audio. Check the format, drive, or HTTPS source.")
            if event == "personal-meta":
                tags, cover = payload
                current = self.item
                new = replace(current, name=tags.get("name") or current.name,
                              artist=tags.get("artist") or current.artist,
                              album=tags.get("album") or current.album,
                              length_ms=tags.get("duration") or current.length_ms,
                              bitrate_kbps=tags.get("bitrate") or current.bitrate_kbps)
                if new != current:
                    if self._rows:
                        index = self.personal.cursor
                        row = self._rows[index]
                        label = " · ".join(filter(None, [new.name, new.artist, new.album]))
                        if "\n" in row["label"]:
                            label += "\n" + row["label"].split("\n", 1)[1]
                        if label and not current.url.startswith("https://"):
                            self._known_labels[current.url] = label
                            if len(self._known_labels) > 10000:
                                self._known_labels.pop(next(iter(self._known_labels)))
                        if label and label != row["label"]:
                            self._rows[index] = {"index": index, "label": label}
                            self._updated_row = self._rows[index]
                    self.item = new
                    self.snapshot()
                if cover is not None:
                    def save():
                        art = self.embedded_art(cover)
                        if art:
                            with suppress(Full):
                                self.inbox.put_nowait(("cover",generation,art))
                    Thread(target=save,daemon=True).start()
                return
        super().audio_event(event,generation,payload)
