"""Line-based controller shared by the experimental Quickshell player."""

from contextlib import suppress
from http.client import HTTPException
import json
from queue import Queue
import signal
from threading import Thread

from native_pandora import AudioControl, AudioUrlExpired, PandoraError, render_audio


MAX_COMMAND = 16384


class PlaybackBridge:
    def __init__(self, client, emit, *, render=render_audio):
        self.client = client
        self.emit = emit
        self.render = render
        self.inbox = Queue(maxsize=64)
        self.stations = {}
        self.item = None
        self.audio = None
        self.generation = 0
        self.position = 0
        self.report_at = 0
        self.started = False
        self.paused = False
        self.retried = False

    def snapshot(self):
        item = self.item
        self.emit("state", {
            "connected": self.client.session is not None,
            "status": "Paused" if self.paused else "Playing" if self.started else "Stopped",
            "trackId": f"native-{self.generation}" if item else "",
            "title": item.name if item else "",
            "artist": item.artist if item else "",
            "positionMs": self.position,
            "lengthMs": item.length_ms if item else 0,
            "stationPath": item.source if item else "",
            "stationName": self.stations.get(item.source, "") if item else "",
            "canGoNext": bool(item and item.can_skip),
            "stations": [{"id": key, "path": key, "name": name} for key, name in self.stations.items()],
        })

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

    def close(self):
        if self.audio is not None:
            self.audio.stop()
        self.generation += 1
        self.item = self.audio = None
        self.started = self.paused = False
        self.position = 0

    def _start(self, item, *, retry=False):
        self.close()
        if item is not None:
            self.item = item
            self.audio = AudioControl()
            self.retried = retry
            self.report_at = item.progress_every * 1000
            Thread(target=self._render, daemon=True,
                   args=(item, self.audio, self.generation)).start()
        self.snapshot()

    def _pair(self, secret):
        if self.item is not None:
            raise PandoraError("Stop playback before changing accounts.")
        if not isinstance(secret, str) or not 0 < len(secret) <= 4096:
            raise PandoraError("Provide an approved Pandora application secret.")
        self.stations.clear()
        self.client.pair(secret, lambda url, code: self.emit("pairing", {"url": url, "code": code}))
        self.stations = dict(self.client.stations())
        self.snapshot()

    def _toggle(self):
        if self.item is None:
            return
        paused = not self.paused
        self.audio.set_paused(paused)
        self.paused = paused
        self.snapshot()
        if self.started:
            self.client.event("paused" if paused else "started", self.item, self.position)

    def command(self, name, value):
        if name == "pair":
            self._pair(value)
        elif name == "play":
            if not isinstance(value, str) or value not in self.stations:
                raise PandoraError("Choose a station in the Pandora collection.")
            if self.item is None or self.item.source != value:
                self._start(self.client.select(value))
        elif name == "toggle":
            self._toggle()
        elif name == "next":
            if self.item is not None and self.item.can_skip:
                self._start(self.client.event("skip", self.item, self.position))
        elif name == "stop":
            item, started, position = self.item, self.started, self.position
            self.close()
            self.snapshot()
            if item is not None and started:
                self.client.event("paused", item, position)
        else:
            raise PandoraError("Unknown native player command.")

    def audio_event(self, event, generation, position):
        if self.generation != generation or self.item is None:
            return
        if event == "progress":
            if self.paused:
                return
            self.position = max(self.position, position)
            if self.position and not self.started:
                self.client.event("started", self.item, self.position)
                self.started = True
            if self.started and self.position >= self.report_at:
                self.client.event("progress", self.item, self.position)
                self.report_at = self.position + self.item.progress_every * 1000
            self.snapshot()
        elif event == "finished" and self.started:
            self._start(self.client.event("ended", self.item, self.position))
        elif event == "expired" and not self.started and not self.retried and not self.paused:
            self._start(self.client.renew_audio(self.item), retry=True)
        else:
            self.close()
            self.snapshot()
            raise PandoraError("The native audio stream stopped.")


def serve(client, source, output, *, render=render_audio):
    def emit(kind, payload):
        print(json.dumps({"type": kind, **payload}), file=output, flush=True)

    def receive():
        try:
            while line := source.readline(MAX_COMMAND + 1):
                if len(line) > MAX_COMMAND:
                    break
                bridge.inbox.put(("input", 0, line))
        except (OSError, ValueError):
            pass
        finally:
            bridge.inbox.put(("exit", 0, None))

    def interrupt(_signal, _frame):
        raise KeyboardInterrupt

    bridge = PlaybackBridge(client, emit, render=render)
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
                    request = json.loads(value)
                    if not isinstance(request, dict):
                        raise PandoraError("Malformed native player command.")
                    bridge.command(request.get("action"), request.get("value"))
                else:
                    bridge.audio_event(kind, generation, value)
            except PandoraError as error:
                if kind != "input":
                    bridge.close()
                bridge.snapshot()
                emit("error", {"message": str(error)})
            except (OSError, ValueError, HTTPException):
                if kind != "input":
                    bridge.close()
                bridge.snapshot()
                emit("error", {"message": "The native player could not complete that action."})
    finally:
        bridge.close()
