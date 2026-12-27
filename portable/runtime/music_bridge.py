"""Switch between the desktop's original Pandora bridge and an explicitly picked library."""
from contextlib import suppress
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
        super().__init__(personal if self.in_personal else pandora, self.source_emit, **kwargs)
        if self.in_personal:
            self.stations = personal.stations()
            self.stations_loaded = True

    def source_emit(self, kind, payload):
        if kind == "state":
            payload["musicSource"] = "personal" if self.in_personal else "pandora"
            if self.in_personal:
                payload["stationCoverFiles"] = {}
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
        self.personal.set_active(personal)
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

    def command(self, name, value):
        if name == "music-source":
            if not isinstance(value, dict) or value.get("source") not in ("personal", "pandora"):
                raise PandoraError("Choose Personal Library or Pandora.")
            self.switch_source(value["source"]=="personal", value.get("restore") is True)
            return
        if name == "music-add":
            station = self.personal.add(value)
            self.switch_source(True)
            self.stations = self.personal.stations()
            self.library_changed = True
            self.snapshot()
            self.emit("musicAdded", {"station": self.station_row(station, self.stations[station])})
            return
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
