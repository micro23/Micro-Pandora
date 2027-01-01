"""Queue-owned live metadata and non-blocking Add Station lookups."""
from contextlib import suppress
from http.client import HTTPException
from threading import Thread
from time import monotonic

from native_pandora import PandoraError
from native_pandora_rest import public_thumbnail
import radio_metadata


class RadioSession:
    def __init__(self, *args, metadata=False, **kwargs):
        super().__init__(*args, **kwargs)
        self._metadata = metadata
        self._broadcast_key = None
        self._song = None
        self._native_until = self._next_poll = 0
        self._poll_busy = False
        self._radio_failure = None
        self._catalog_active = False
        self._catalog_requested = None

    def _radio_state(self, snapshot):
        scope = getattr(self, "_pin_scope", "") if self.radio and self.client.session else ""
        failure = self._radio_failure
        if not failure or self.item or not scope or (snapshot["stationPath"], scope) != failure[:2]:
            self._radio_failure = None
        snapshot.update(libraryScope=scope, radioError=self._radio_failure[2] if self._radio_failure else "",
                        radioTitle="", radioArtist="")
        if (not self.item or self.item.kind != "live" or self.paused or self.retry or self.retrying_download or self.offline
                or snapshot["switchingStation"] or not self.client.session):
            self._broadcast_key = self._song = None
            self._native_until = self._next_poll = 0
            return
        if self._broadcast_key is None or self._broadcast_key[0] != self.generation:
            self._broadcast_key = self.generation, object()
            self._song = None
            self._native_until = self._next_poll = 0
        if not self.started:
            return
        now = monotonic()
        if self._native_until and now >= self._native_until:
            self._native_until = 0
            self._song = None
        if self._song:
            snapshot["radioTitle"], snapshot["radioArtist"] = self._song
        if self._metadata and not self._poll_busy and now >= max(self._native_until, self._next_poll):
            self._next_poll = now + 25
            token, item = self._broadcast_key, self.item
            if not radio_metadata.feed(item.source, item.url):
                self._next_poll = float("inf")
                return
            self._poll_busy = True

            def poll():
                song = None
                try:
                    song = radio_metadata.now_playing(item.source, item.url)
                finally:
                    self._publish_result(("radio-feed", token, song), lambda: True)
            Thread(target=poll, name="radio-song", daemon=True).start()

    def _audio_session(self, control, event):
        if isinstance(event, tuple) and len(event) == 2:
            if control is self.audio:
                self.dispatch("radio-metadata", self.generation, event)
            return
        super()._audio_session(control, event)

    def dispatch(self, kind, generation, value):
        if kind == "catalog-results":
            self._finish_catalog(generation, value)
            return
        if kind in ("radio-feed", "radio-metadata"):
            if kind == "radio-feed":
                self._poll_busy = False
                if generation is not self._broadcast_key or self._native_until > monotonic():
                    return
            elif generation != self.generation:
                return
            if (not self.item or self.item.kind != "live" or self.paused or self.retry
                    or self.retrying_download or self.offline):
                return
            song = radio_metadata.clean(*value, station=self.item.name) if value else None
            if kind == "radio-metadata":
                self._native_until = monotonic() + radio_metadata.MAX_AGE if song else 0
            if song != self._song:
                self._song = song
                self.snapshot()
            return
        return super().dispatch(kind, generation, value)

    def _station_command(self, name, value):
        if name != "search" or not isinstance(value, dict) or getattr(self, "in_personal", False):
            return super()._station_command(name, value)
        request, query = value.get("request"), value.get("query")
        if type(request) is not int or not 0 < request < 2**53:
            raise PandoraError("Malformed native station command.")
        self.factories.clear()
        self._catalog_requested = None
        if not self.client.session or not isinstance(query, str) or not query.strip() or len(query) > 128:
            self.emit("search", dict(request=request, error="Enter a search of up to 128 characters while signed in."))
            return
        live = []
        if self.radio:
            with suppress(PandoraError):
                for row in self.radio.search_tiles(query, self.logos):
                    result = dict(musicId=row["path"], title=row["name"], subtitle=row["location"], type="live")
                    for field in ("scope", "callSign", "frequency", "thumbnail", "cachedThumbnail"):
                        if field in row:
                            result[field] = row[field]
                    live.append(result)
        q = query.strip().casefold()
        if live:
            first = live[0]
            exact = {first["musicId"][3:].casefold(), first.get("callSign", "").casefold(),
                     *(f.strip() for f in first.get("frequency", "").split("/"))}
            area = q.split()[0] in ("local", "nationwide", "national") and not q.startswith("national public")
            if q in exact or q.removesuffix(" radio") in exact or area:
                self.emit("search", dict(request=request, results=live))
                return
            self.emit("search", dict(request=request, results=live, partial=True))
        # One in flight and at most one pending request. Coalesce rapid edits.
        self._catalog_requested = (self.client, self.client.session, self.radio, request, query, live)
        self._start_catalog()

    def _start_catalog(self):
        job = self._catalog_requested
        if not job or self._catalog_active:
            return
        client, session, radio, request, query, live = job
        if client is not self.client or session != client.session or radio is not self.radio:
            self._catalog_requested = None
            self.emit("search", dict(request=request, results=[]))
            return
        reader = client.catalog_reader()
        self._catalog_active = True

        def find():
            factories, error = {}, ""
            try:
                factories = dict(reader.search_factories(query))
            except PandoraError as exc:
                error = str(exc)
            except (OSError, HTTPException, ValueError, RecursionError):
                error = "Could not search Pandora. Try again."
            finally:
                self._publish_result(("catalog-results", job, (reader, factories, error)), lambda: True)
        Thread(target=find, name="station-catalog", daemon=True).start()

    def _finish_catalog(self, job, value):
        self._catalog_active = False
        if self._catalog_requested is not job:
            self._start_catalog()
            return
        self._catalog_requested = None
        client, session, radio, request, _, live = job
        if self.client is not client or client.session != session or self.radio is not radio:
            self.emit("search", dict(request=request, results=[]))
            return
        reader, factories, error = value
        if error and not live:
            self.emit("search", dict(request=request, error=error))
            return
        client.adopt_catalog(reader)
        self.factories = factories
        results = list(live)
        for key, name in factories.items():
            kind, title, subtitle = reader.search_details.get(key, ("station", name, ""))
            result = dict(musicId=key, title=title, subtitle=subtitle, type=kind)
            image = reader.search_images.get(key)
            if image:
                result["thumbnail"] = public_thumbnail(image)
            results.append(result)
        self.emit("search", dict(request=request, results=results))
