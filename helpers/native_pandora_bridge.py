"""Connect the Quickshell player to native Pandora playback."""

from contextlib import suppress
from http.client import HTTPException
import json
from queue import Empty, Queue
import signal
from threading import Thread

from native_pandora import AudioControl, AudioUrlExpired, PandoraError, render_audio
from native_pandora_art import load_artwork
from native_pandora_pulse import pulse_volume


MAX_COMMAND = 16384


class PlaybackBridge:
    def __init__(self, client, emit, *, render=render_audio, artwork=load_artwork, volume=pulse_volume):
        self.client = client
        self.emit = emit
        self.render = render
        self.load_artwork = artwork
        self.update_volume = volume
        self.inbox = Queue(maxsize=64)
        self.cover_requests = Queue(maxsize=1)
        self.cover_worker = None
        self.cover = {}
        self.cover_changed = True
        self.stations = {}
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
        self.refresh_collection = False
        self.requested_volume = None
        self.track_volume = None
        self.volume_pending = False
        self.volume_failures = 0

    def station_row(self, key, name):
        return {"id": key, "path": key, "name": name, "factoryId": self.station_origins.get(key, "")}

    @property
    def track_key(self):
        return f"native-{self.generation}" if self.item else ""

    def snapshot(self):
        if self.client.session is None and self.stations:
            self.stations.clear()
            self.factories.clear()
            self.station_origins.clear()
            self.library_changed = True
        item = self.item
        station = item.source if item else self.stopped_station
        snapshot = {
            "connected": self.client.session is not None,
            "sessionNotice": getattr(self.client, "session_notice", ""),
            "savedSession": bool(getattr(self.client, "saved_session", False)),
            "status": "Paused" if self.paused else "Playing" if self.started else "Stopped",
            "trackId": self.track_key,
            "title": item.name if item else "",
            "artist": item.artist if item else "",
            "album": item.album if item else "",
            "positionMs": self.position,
            "lengthMs": item.length_ms if item else 0,
            "stationPath": station,
            "stationName": self.stations.get(station, ""),
            "isAd": bool(item and item.kind == "AudioAdItem"),
            "canGoNext": bool(item and item.can_skip),
            "skipReason": ("Ads cannot be skipped." if item and item.kind == "AudioAdItem"
                           else "Pandora has not enabled skipping this track." if item and not item.can_skip else ""),
            "canRate": bool(self.started and item and item.can_rate),
            "loved": bool(item and item.rating == "UP"),
            "thumbedDown": bool(item and item.rating == "DOWN"),
            "volume": self.track_volume,
            "volumeSupported": self.track_volume is not None,
            "audioStream": self.audio.stream_name if self.audio else "",
        }
        if self.library_changed:
            snapshot["stations"] = [self.station_row(key, name) for key, name in self.stations.items()]
            self.library_changed = False
        if self.cover_changed:
            snapshot["artwork"] = self.cover
            self.cover_changed = False
        self.emit("state", snapshot)

    def _render(self, item, audio, generation):
        def report(position):
            if not audio.cancelled:
                self.inbox.put(("progress", generation, position))

        try:
            self.render(item.url, report, control=audio)
        except AudioUrlExpired:
            outcome = "expired"
        except (PandoraError, OSError, ValueError, HTTPException):
            outcome = "failed"
        else:
            outcome = "finished"
        if not audio.cancelled:
            self.inbox.put((outcome, generation, 0))

    def _load_covers(self):
        while True:
            generation, url = self.cover_requests.get()
            self.inbox.put(("cover", generation, self.load_artwork(url)))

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

    def close(self, *, stopped_station=""):
        if self.audio is not None:
            self.audio.stop()
        self.generation += 1
        self.item = self.audio = None
        self.stopped_station = stopped_station
        self.started = self.paused = False
        self.position = 0
        self.refresh_collection = False
        self.track_volume = None
        self.volume_pending = False
        self.volume_failures = 0
        with suppress(Empty):
            self.cover_requests.get_nowait()
        self.cover = {}
        self.cover_changed = True

    def _start(self, item, *, refresh_collection=False):
        self.close()
        if item is not None:
            self.item = item
            self.audio = AudioControl()
            self.refresh_collection = refresh_collection
            Thread(target=self._render, daemon=True,
                   args=(item, self.audio, self.generation)).start()
            if item.cover_url:
                self.cover_requests.put_nowait((self.generation, item.cover_url))
                if self.cover_worker is None:
                    self.cover_worker = Thread(target=self._load_covers, daemon=True)
                    self.cover_worker.start()
        self.snapshot()

    def _login(self, value):
        if (self.client.session is not None or self.item is not None
                or not isinstance(value, dict)):
            raise PandoraError("Direct sign-in is unavailable for this session.")
        self.client.login(value.get("email"), value.get("password"))
        self.stations = dict(self.client.stations())
        self.library_changed = True
        self.snapshot()

    def _restore(self):
        try:
            self.stopped_station = ""
            if self.client.restore():
                self.stations = dict(self.client.stations())
                self.library_changed = True
            self.snapshot()
        finally:
            self.emit("authFinished", {"action": "restore"})

    def _sign_out(self):
        self.close()
        self.stations.clear()
        self.factories.clear()
        self.station_origins.clear()
        self.library_changed = True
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
        return {"results": [{"musicId": key, "title": name, "subtitle": "", "type": "station"}
                            for key, name in self.factories.items()]}

    def _play_station(self, station):
        if self.item is not None and self.item.source == station:
            self._transport("resume")
        else:
            self._start(self.client.select(station))

    def _create(self, value):
        factory = value.get("factory")
        if not isinstance(factory, str) or factory not in self.factories:
            raise PandoraError("Choose a station from the current search results.")
        for station, origin in self.station_origins.items():
            if factory == origin and station in self.stations:
                self._play_station(station)
                return {"station": self.station_row(station, self.stations[station])}

        item = self.client.select(factory, create=True)
        name = self.stations.setdefault(item.source, self.factories[factory])
        self.station_origins[item.source] = factory
        self.library_changed = True
        self._start(item, refresh_collection=True)
        return {"station": self.station_row(item.source, name)}

    def _station_command(self, name, value):
        request = value.get("request") if isinstance(value, dict) else None
        if type(request) is not int or not 0 < request < 2**53:
            raise PandoraError("Malformed native station command.")
        try:
            result = self._search(value) if name == "search" else self._create(value)
        except PandoraError as error:
            result = {"error": str(error)}
        except (OSError, ValueError, HTTPException):
            result = {"error": "The native player could not complete that station request."}
        if self.client.session is None:
            self.close()
            self.snapshot()
        self.emit(name, {"request": request, **result})

    def _transport(self, action):
        if self.item is None:
            if action != "pause" and self.client.session is not None and self.stopped_station in self.stations:
                self._start(self.client.select(self.stopped_station))
            return
        paused = not self.paused if action == "toggle" else action == "pause"
        if self.paused == paused:
            return
        self.audio.set_paused(paused)
        self.paused = paused
        self.snapshot()
        if self.started:
            self.client.event("paused" if paused else "started", self.item, self.position)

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

    def command(self, name, value):
        if name == "check-connection" and value is None:
            self.client.check_connection()
            self.emit("authFinished", {"action": "check-connection"})
        elif name == "login":
            self._login(value)
        elif name == "restore":
            self._restore()
        elif name == "sign-out":
            self._sign_out()
        elif name in ("search", "create"):
            self._station_command(name, value)
        elif name == "play":
            if not isinstance(value, str) or value not in self.stations:
                raise PandoraError("Choose a station in the Pandora collection.")
            self._play_station(value)
        elif name in ("toggle", "resume", "pause"):
            self._transport(name)
        elif name == "rate":
            self._rate(value)
        elif name == "volume":
            self._set_volume(value)
        elif name == "refresh-stations":
            if self.client.session is None:
                raise PandoraError("Sign in to Pandora first.")
            stations = dict(self.client.stations())
            self.stations = stations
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
                return
            was_playing, position = self.started and not self.paused, self.position
            self.close(stopped_station=item.source)
            self.snapshot()
            if was_playing:
                self.client.event("paused", item, position)
        else:
            raise PandoraError("Unknown native player command.")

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
        elif event == "progress":
            if self.track_volume is None:
                self._volume_job()
            if self.paused:
                return
            self.position = max(self.position, payload)
            if self.position and not self.started:
                self.client.event("started", self.item, self.position)
                self.started = True
                if self.refresh_collection:
                    self.refresh_collection = False
                    # Keep the confirmed station even if it has yet to reach the first collection pages.
                    with suppress(PandoraError, OSError, ValueError, HTTPException):
                        collection = dict(self.client.stations())
                        collection.setdefault(self.item.source, self.stations[self.item.source])
                        if list(collection.items()) != list(self.stations.items()):
                            self.stations = collection
                            self.library_changed = True
            self.snapshot()
        elif event == "finished" and self.started:
            self._start(self.client.event("ended", self.item, self.position))
        elif event == "expired":
            # Fetching another fragment could skip a song or ad. Wait for Play.
            raise PandoraError("The audio link expired. Press Play to reconnect to the station.")
        else:
            raise PandoraError("The native audio stream stopped.")


def serve(client, source, output, *, render=render_audio, artwork=load_artwork, volume=pulse_volume,
          media_keys=False):
    desktop = None

    def emit(kind, payload):
        nonlocal desktop, media_keys
        print(json.dumps({"type": kind, **payload}), file=output, flush=True)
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

    def interrupt(_signal, _frame):
        raise KeyboardInterrupt

    bridge = PlaybackBridge(client, emit, render=render, artwork=artwork, volume=volume)
    signal.signal(signal.SIGTERM, interrupt)
    Thread(target=receive, daemon=True).start()
    try:
        bridge.snapshot()
        while True:
            kind, generation, value = bridge.inbox.get()
            if kind == "exit":
                return
            try:
                if kind == "input":
                    try:
                        request = json.loads(value)
                        if not isinstance(request, dict):
                            raise PandoraError("Malformed native player command.")
                        bridge.command(request.get("action"), request.get("value"))
                    finally:
                        # A login command contains a password. Drop it before waiting for more input.
                        request = value = None
                elif kind == "media":
                    emit("mediaCommand", {})
                    bridge.command(*value)
                else:
                    bridge.audio_event(kind, generation, value)
            except (PandoraError, OSError, ValueError, HTTPException, RecursionError) as error:
                if client.session is None:
                    bridge.close()
                elif kind not in ("input", "media") and bridge.item is not None:
                    # Keep the station for an explicit Play retry, never the failed stream.
                    bridge.close(stopped_station=bridge.item.source)
                bridge.snapshot()
                message = str(error) if isinstance(error, PandoraError) else "The native player could not complete that action."
                emit("error", {"message": message})
    finally:
        bridge.close()
        if desktop:
            desktop.close()
