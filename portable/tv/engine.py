from http.client import HTTPException
import json
import os
import tempfile
from pathlib import Path
from contextlib import nullcontext
from dataclasses import replace
from subprocess import CompletedProcess
from urllib.request import build_opener

import lyrics
from native_pandora import MediaRedirects, PandoraError, media_url
from cover_art import cover_decoder
from native_pandora_art import CoverRedirects, MAX_COVER_BYTES, supported_url
from native_pandora_rest import DirectPandora, public_thumbnail, thumbnail
from native_pandora_session import KeyringError, KeyringSessionStore
from station_art_cache import StationArtCache, fetch_image


class TVPandora(DirectPandora):
    def stations(self):
        rows = super().stations()
        if station_cache is not None:
            station_cache.set_library(public_thumbnail(self.station_images.get(key, "")) for key, _ in rows)
        return [(key, name, self.station_images.get(key, "")) for key, name in rows]

    def search_factories(self, text):
        rows = super().search_factories(text)
        return [(key, name, self.search_images.get(key, "")) for key, name in rows]


def station_art(url, saved=False):
    preferred = public_thumbnail(url)

    def download(wanted):
        image = _station_image(wanted)
        if not image and preferred != url:
            image = _station_image(url)
        return image

    if saved and station_cache is not None:
        data = station_cache.get(preferred, download=download)
        if data:
            return data
        # Missing or invalid images are retried only on the UI's normal schedule.
        return b""
    return download(preferred)


def _station_image(url):
    return fetch_image(url)


class Store(KeyringSessionStore):
    def __init__(self, vault):
        self.vault = vault

    def transaction(self):
        # Calls from Player are serialized on a single executor.
        return nullcontext()

    def _command(self, command, *, data=b""):
        action = command[0]
        if action == "lookup":
            value = self.vault.load()
            if value is None:
                raise KeyringError("Android secure storage is unavailable.")
            if not value:
                return CompletedProcess(command, 1, b"", b"")
            raw = str(value).encode()
            # Before this version TV releases stored a token-only JSON pair.
            # Keep valid sessions without inventing any missing credentials.
            if raw.lstrip().startswith(b"["):
                try:
                    prior = json.loads(raw)
                    if isinstance(prior, list) and len(prior) == 2:
                        raw = json.dumps({"device": prior[0], "token": prior[1]}).encode()
                except (ValueError, RecursionError):
                    pass  # The common parser reports malformed data without logging it.
            return CompletedProcess(command, 0, raw, b"")
        ok = self.vault.save(data.decode()) if action == "store" else self.vault.clear()
        return CompletedProcess(command, int(not ok), b"", b"")

client = None
current = None
station_cache = None


def run(action, x="", y="", pos=0):
    global client, current, station_cache
    if action in ("boot", "restore"):
        if action == "boot":
            if station_cache is None and y:
                station_cache = StationArtCache(Path(y) / "saved-station-art")
            if client is None:
                client = TVPandora(session_store=Store(x))
        if client.session is None:
            client.restore()
        if client.session:
            return dict(rows=client.stations())
        if client.restore_retryable:
            return dict(retryRestore=True)
        return dict(notice=client.session_notice) if client.session_notice else {}
    if action == "check":
        client.check_connection()
        return dict(message="Connected to Pandora. Ready to sign in.")
    if action == "login":
        client.login(x.strip(), y, keep_signed_in=pos == 1)
        return dict(rows=client.stations(), saved=client.saved_session)
    if action == "logout":
        current = None
        if station_cache is not None:
            station_cache.set_library(())
        client.sign_out()
        return dict(notice=client.session_notice) if client.session_notice else {}
    if action == "stations":
        return dict(rows=client.stations())
    if action in ("rename", "remove"):
        if action == "remove" and current and current.source == x:
            raise PandoraError("Play another station before removing this one.")
        return dict(rows=client.edit_station(x, action, y))
    if action == "search":
        return dict(results=client.search_factories(x))
    if action == "create":
        image = client.search_images.get(x, "")
        key, name = client.create_station(x)
        return dict(created=[key, name, client.station_images.get(key) or image])
    if action == "play":
        item = client.select(x)
    elif current is None or current.index != int(x):
        return {}
    elif action == "rate":
        item = client.rate(current, "" if y == current.rating else y, pos)
        if item.index == current.index:
            current = item
            return dict(rating=item.rating)
    elif action == "snooze":
        song = current
        result = client.snooze(song, pos)
        # The action is already saved, even if fetching the next song fails.
        current = replace(song, can_snooze=False)
        try:
            item = client.after_snooze(song, pos, result)
        except PandoraError as error:
            return dict(error=str(error), index=song.index, snoozed=True)
        if not item:
            return dict(message="Song snoozed.", index=song.index, snoozed=True)
    else:
        item = client.event(action, current, pos)
    if not item:
        return {}
    current = item
    return dict(
        track={
            k: getattr(item, k)
            for k in (
                "name",
                "source",
                "artist",
                "album",
                "length_ms",
                "index",
                "can_skip",
                "can_rate",
                "can_snooze",
                "bitrate_kbps",
                "rating",
                "kind",
            )
        }
    )


def dispatch(*args):
    try:
        result = run(*args)
    except PandoraError as e:
        result = dict(error=str(e))
    except Exception:
        result = dict(error="Could not complete the request. Please try again.")
    result["signed"] = bool(client and client.session)
    return json.dumps(result)


def audio(idx, folder):
    item = current
    if not item or item.index != idx:
        return ""
    path = None
    try:
        with (
            build_opener(MediaRedirects()).open(
                media_url(item.url), timeout=15
            ) as response,
            tempfile.NamedTemporaryFile(
                dir=folder, prefix="track-", delete=False
            ) as out,
        ):
            path = out.name
            while True:
                buf = response.read(65536)
                if not buf:
                    break
                if current is not item and (not current or current.index != idx):
                    raise ValueError()
                if out.tell() + len(buf) > 64 * 1024 * 1024:
                    raise ValueError()
                out.write(buf)
        return path
    except Exception:
        if path and os.path.exists(path):
            os.unlink(path)
        return ""


def art(idx):
    item = current
    if not item or item.index != idx:
        return b""

    def current_song():
        latest = current
        return latest and (latest.source, latest.index, latest.track_token) == (item.source, idx, item.track_token)

    for url in (item.cover_url, *item.cover_fallbacks):
        if not url or not current_song():
            break
        try:
            with build_opener(CoverRedirects()).open(supported_url(url), timeout=6) as r:
                data = r.read(MAX_COVER_BYTES + 1)
            if len(data) <= MAX_COVER_BYTES:
                cover_decoder(data)
                return data if current_song() else b""
        except (OSError, ValueError, HTTPException):
            pass
    return b""


def lines(idx, seconds):
    item = current
    pairs = []
    if item and item.index == idx and item.kind == "TrackItem":
        try:
            record = lyrics.lookup(item.artist, item.name, item.album, str(seconds))
            offset = 0
            for line in record["syncedLyrics"].splitlines():
                m = lyrics.OFFSET.match(line.strip())
                if m:
                    offset = int(m[1])
                raw = lyrics.LINE_TAG.sub("", line).strip()
                text = lyrics.WORDS.sub("", raw).strip()
                spans = []
                tags = list(lyrics.WORDS.finditer(raw))
                for i, word in enumerate(tags):
                    mins, secs = word[1].split(":", 1)
                    prefix = lyrics.WORDS.sub("", raw[: word.start()]).lstrip()
                    part = raw[
                        word.end() : tags[i + 1].start()
                        if i + 1 < len(tags)
                        else len(raw)
                    ]
                    a = len(prefix.encode("utf-16-le")) // 2
                    b = a + len(part.rstrip().encode("utf-16-le")) // 2
                    if b > a:
                        spans.append(
                            [
                                int(
                                    (int(mins) * 60 + float(secs.replace(":", ".")))
                                    * 1000
                                ),
                                a,
                                b,
                            ]
                        )
                for tag in lyrics.LINE_TAG.findall(line):
                    minutes, sec = tag.split(":", 1)
                    pairs.append(
                        [
                            int(
                                (int(minutes) * 60 + float(sec.replace(":", ".")))
                                * 1000
                            ),
                            text,
                            spans,
                        ]
                    )
            return json.dumps(
                [
                    [t - offset, s]
                    + ([[[v - offset, a, b] for v, a, b in spans]] if spans else [])
                    for t, s, spans in sorted(pairs)
                ]
            )
        except Exception:
            pass
    return "[]"
