"""Stream a bundled radio listing through Omarchy's existing FFmpeg/Pulse output."""

import re
import subprocess
from threading import Event
from urllib.parse import urlsplit

from native_pandora import (APPLICATION_NAME, OUTPUT_BUFFER_MS, AudioControl,
                            ConnectionUnavailable, PandoraError, allowed_host)


class RadioControl(AudioControl):
    """A pause closes a live connection. Resume opens a fresh broadcast."""

    def __init__(self):
        super().__init__()
        self.live = False
        self.resume = Event()
        self.resume.set()
        self.tune = 0

    def set_paused(self, paused):
        if not self.live:
            return super().set_paused(paused)
        with self.lock:
            if self.cancelled or self.paused == paused:
                return
            self.paused = paused
            self.last_progress = None
            if paused:
                self.tune += 1
                self.resume.clear()
                if self.process:
                    self.process.kill()
            else:
                self.resume.set()

    def stop(self):
        super().stop()
        with self.lock:
            if self.live and self.process:
                self.process.kill()
        self.resume.set()


# FFmpeg emits changed ICY StreamTitle fields at verbose level. Never
# print, persist or forward diagnostics, headers, or the stream address.
_ICY = re.compile(rb"^\[(?:https?|tls) @ [^\]]{1,32}\] Metadata update for StreamTitle: (.{0,768})$",
                  re.IGNORECASE)


def render_live(url, progress, *, control, metadata=None):
    if not allowed_host(url):
        raise PandoraError("This station has no secure stream.")
    # The catalog supplies the URL. HLS segments must also come over TLS.
    icy = metadata is not None and not urlsplit(url).path.lower().endswith(".m3u8")
    command = ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "verbose" if icy else "error",
               "-filter_threads", "1",
               "-rw_timeout", "15000000", "-tls_verify", "1",
               "-protocol_whitelist", "https,tls,tcp,crypto",
               "-format_whitelist", "hls,aac,mp3,ogg,mov,mpegts,flac,asf,matroska,webm",
               "-i", url, "-map", "0:a:0", "-vn", "-stats_period", "0.25",
               "-progress", "pipe:1", "-nostats", "-f", "pulse", "-name", APPLICATION_NAME,
               "-stream_name", control.stream_name, "-buffer_duration", str(OUTPUT_BUFFER_MS), "default"]
    with control.lock:
        control.live = True
        if control.paused and not control.cancelled:
            control.resume.clear()
    while not control.cancelled:
        control.resume.wait()
        with control.lock:
            if control.cancelled:
                return
            if control.paused:
                continue
            tune = control.tune
        diagnostics = subprocess.STDOUT if icy else subprocess.DEVNULL
        with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=diagnostics) as player:
            with control.lock:
                if control.cancelled or tune != control.tune:
                    player.kill()
                    continue
                control.process = player
            try:
                pending = sent = None
                for line in player.stdout:
                    if tune != control.tune or control.cancelled:
                        continue
                    if icy and line.startswith(b"["):
                        tag = _ICY.fullmatch(line.rstrip(b"\r\n"))
                        if tag:
                            pending = tag[1].decode("utf-8", errors="replace").strip()
                        continue
                    key, _, number = line.strip().partition(b"=")
                    if key == b"out_time_us" and len(number) <= 18 and number.isdigit():
                        progress(int(number) // 1000)
                        # Coalesce changes to a single update per progress tick.
                        if pending != sent and metadata(control, (pending, "")):
                            sent = pending
            finally:
                control.detach()
                if player.poll() is None:
                    player.kill()
        if tune == control.tune and not control.cancelled:
            raise ConnectionUnavailable("Waiting for the radio station to reconnect.")
