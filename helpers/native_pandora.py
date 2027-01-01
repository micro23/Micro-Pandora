#!/usr/bin/env python3
"""Play Pandora stations directly through the local audio service."""

import argparse
from contextlib import closing, suppress
from dataclasses import dataclass, field
from http.client import HTTPException
import re
from queue import Full, Queue
import signal
from ssl import SSLError
import subprocess
import sys
from threading import Event, Lock, Thread
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, build_opener
from uuid import uuid4

from native_pandora_pulse import APPLICATION_NAME


MAX_JSON = 512 * 1024
OUTPUT_BUFFER_MS = 300
CHUNK_SIZE = 8192
READ_AHEAD_CHUNKS = 32
STATION_ID = re.compile(r"ST(?::[A-Za-z0-9_-]{1,64}){1,4}")


class PandoraError(Exception):
    """An error we can safely display without exposing a response or token."""


class ConnectionUnavailable(PandoraError):
    """A temporary transport failure. Only retry recoverable playback operations."""


class AudioUrlExpired(PandoraError):
    """The media server rejected the short-lived URL before decoding began."""


def allowed_host(url):
    if (not isinstance(url, str) or len(url) > 8192 or
            any(ord(char) < 32 or 127 <= ord(char) <= 159 or char.isspace() for char in url)):
        return None
    try:
        uri = urlsplit(url)
        if (uri.scheme != "https" or uri.username is not None or uri.password is not None
                or uri.port not in (None, 443)):
            return None
    except ValueError:
        return None
    return uri.hostname


def media_url(url):
    host = allowed_host(url)
    if not host or not (host == "pandora.com" or host.endswith((".pandora.com", ".p-cdn.com", ".p-cdn.us"))):
        raise PandoraError("Pandora returned an unsupported audio host.")
    return url


class MediaRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return super().redirect_request(request, fp, code, message, headers, media_url(newurl))


@dataclass(frozen=True)
class Item:
    source: str
    index: int
    url: str = field(repr=False)
    name: str
    kind: str
    track_token: str = field(repr=False)
    artist: str
    length_ms: int
    can_skip: bool
    can_rate: bool = False
    rating: str = ""
    album: str = ""
    cover_url: str = field(default="", repr=False)
    bitrate_kbps: int = 0
    can_snooze: bool = False
    cover_fallbacks: tuple[str, ...] = field(default=(), repr=False)


class AudioControl:
    """Signal only the FFmpeg process that owns this playback item."""

    def __init__(self):
        self.lock = Lock()
        self.stream_name = f"{APPLICATION_NAME} {uuid4().hex}"
        self.process = None
        self.paused = False
        self.cancelled = False
        self.source_bytes = 0
        self.output_delay_ms = 0
        self.last_progress = None
        self.longest_gap_ms = 0

    def mark_progress(self, now):
        # Measure at FFmpeg's pipe, before the UI queue or Pandora calls.
        with self.lock:
            if self.cancelled or self.paused:
                return
            if self.last_progress is not None:
                gap = round((now - self.last_progress) * 1000)
                if gap >= 800:
                    self.longest_gap_ms = max(self.longest_gap_ms, gap)
            self.last_progress = now

    def _signal(self, value):
        if self.process is not None and self.process.poll() is None:
            with suppress(ProcessLookupError):
                self.process.send_signal(value)

    def attach(self, process):
        with self.lock:
            self.process = process
            if self.cancelled:
                self._signal(signal.SIGTERM)
            elif self.paused:
                self._signal(signal.SIGSTOP)

    def detach(self):
        with self.lock:
            self.process = None

    def set_paused(self, paused):
        with self.lock:
            if self.paused != paused and not self.cancelled:
                self.paused = paused
                self.last_progress = None
                self._signal(signal.SIGSTOP if paused else signal.SIGCONT)

    def stop(self):
        with self.lock:
            if not self.cancelled:
                self.cancelled = True
                if self.paused:
                    self._signal(signal.SIGCONT)
                self._signal(signal.SIGTERM)

    def retire_for_next_track(self):
        """Platforms with a continuous audio session can keep it open here."""
        self.stop()


def buffered_audio(stream):
    """Read ahead up to 256 KiB of the current song, even when FFmpeg is busy."""
    chunks = Queue(maxsize=READ_AHEAD_CHUNKS)
    done = Event()

    def enqueue(value):
        while not done.is_set():
            try:
                chunks.put(value, timeout=0.5)
                return
            except Full:
                continue

    def download():
        # HTTPResponse.read(n) can wait for a whole block on a slow link.
        read = getattr(stream, "read1", stream.read)
        try:
            expected = getattr(stream, "length", None)
            received = 0
            while not done.is_set():
                block = read(CHUNK_SIZE)
                if not block:
                    # read1 can signal EOF without reporting a short transfer.
                    # FFmpeg may otherwise accept the partial song as complete.
                    if type(expected) is int and received < expected:
                        raise HTTPException("The audio download ended early.")
                    break
                received += len(block)
                enqueue(block)
        except (OSError, ValueError, HTTPException) as error:
            enqueue(error)
        finally:
            enqueue(None)

    Thread(target=download, daemon=True, name="pandora-download").start()
    try:
        while (value := chunks.get()) is not None:
            if isinstance(value, Exception):
                raise value
            yield value
    finally:
        done.set()


def render_audio(url, progress, *, opener=None, output=("pulse", "default"), control=None):
    opener = opener or build_opener(MediaRedirects())
    pacing = ["-re"]
    if output[0] == "pulse":
        # Pulse already blocks when the output buffer is full. An additional
        # input clock prevents the player from promptly refilling after stalls.
        pacing = []
        if control is not None:
            # AAC and MP3 onsets reached a PipeWire sink monitor about 60 ms
            # beyond the requested buffer when compared to FFmpeg progress.
            control.output_delay_ms = OUTPUT_BUFFER_MS + 60
        stream = control.stream_name if control is not None else APPLICATION_NAME
        output = ("pulse", "-name", APPLICATION_NAME, "-stream_name", stream,
                  "-buffer_duration", str(OUTPUT_BUFFER_MS), *output[1:])
    command = ["ffmpeg", "-nostdin", "-loglevel", "error", "-filter_threads", "1",
               *pacing, "-protocol_whitelist", "pipe",
               "-format_whitelist", "aac,mp3,mov", "-i", "pipe:0", "-map", "0:a:0",
               "-vn", "-stats_period", "0.1", "-progress", "pipe:1", "-nostats", "-f", *output]
    errors = []
    try:
        response = opener.open(media_url(url), timeout=10)
    except HTTPError as error:
        with error:
            if error.code in (401, 403, 410):
                raise AudioUrlExpired("Pandora’s audio link is no longer accepted.") from None
            if error.code == 408 or 500 <= error.code < 600:
                raise ConnectionUnavailable("Pandora could not open the audio stream yet.") from None
        raise PandoraError("Pandora could not open the audio stream.") from None
    except (OSError, HTTPException) as error:
        if isinstance(getattr(error, "reason", error), SSLError):
            raise PandoraError("Could not establish a secure connection to Pandora’s audio server.") from None
        # Only opening is automatically retried. Replaying partially decoded
        # audio from the beginning would repeat music or an ad.
        raise ConnectionUnavailable("Could not reach Pandora’s audio server.") from None
    with response as stream, subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    ) as player:
        if control is not None:
            length = getattr(stream, "length", None)
            if type(length) is int and length > 0:
                control.source_bytes = length
            control.attach(player)

        def write_audio():
            try:
                with player.stdin, closing(buffered_audio(stream)) as blocks:
                    for data in blocks:
                        if control is not None and control.cancelled:
                            break
                        player.stdin.write(data)
            except (OSError, ValueError, HTTPException) as error:
                errors.append(error)

        feeder = Thread(target=write_audio, daemon=True)
        feeder.start()
        try:
            for line in player.stdout:
                key, _, number = line.strip().partition(b"=")
                if key == b"out_time_us" and number.isdigit():
                    progress(int(number) // 1000)
            status = player.wait()
            feeder.join(timeout=1)
            if control is not None and control.cancelled:
                return
            if status or errors or feeder.is_alive():
                raise PandoraError("The audio stream could not finish playing.")
        finally:
            if control is not None:
                control.detach()
            if player.poll() is None:
                player.terminate()
                try:
                    player.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    player.kill()
                    player.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--direct", action="store_true", required=True, help="use Pandora listener sign-in")
    connection = parser.add_mutually_exclusive_group(required=True)
    connection.add_argument("--bridge", action="store_true", help="read player commands on stdin")
    connection.add_argument("--session-fd", type=int, help=argparse.SUPPRESS)
    args = parser.parse_args()

    from native_pandora_bridge import serve
    from native_pandora_rest import DirectPandora
    session = None
    if args.session_fd is not None:
        from native_pandora_link import PlayerSession
        session = PlayerSession(args.session_fd)
    serve(DirectPandora(), sys.stdin, sys.stdout, media_keys=True, session=session)
