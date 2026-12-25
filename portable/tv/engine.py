from http.client import HTTPException
import json
import os
import tempfile
from pathlib import Path
from contextlib import nullcontext
from dataclasses import replace
from subprocess import CompletedProcess
from urllib.request import build_opener

from native_pandora import MediaRedirects, PandoraError, media_url
from cover_art import cover_decoder
from native_pandora_art import CoverRedirects, MAX_COVER_BYTES, supported_url
from native_pandora_rest import DirectPandora, public_thumbnail, thumbnail
from native_pandora_session import KeyringError, KeyringSessionStore
from station_art_cache import StationArtCache, cache_key, fetch_image


class TVPandora(DirectPandora):
    def sync_art(self, *, partial=False):
        if station_cache is not None:
            station_cache.set_library(
                (public_thumbnail(url) for url in self.station_images.values()), partial=partial
            )

    def saved_row(self, key, name):
        url = self.station_images.get(key, "")
        # Keep the original URL for legacy fallback. Android's memory cache
        # follows the exact same identity as the persistent cache.
        if url and station_cache is not None:
            return key, name, url, cache_key(public_thumbnail(url))
        return key, name, url

    def art_rows(self, rows, *, partial=False):
        self.sync_art(partial=partial)
        return [self.saved_row(key, name) for key, name in rows]

    def launch_library(self, preview, *, restore=False):
        if restore:
            rows = self.cached_stations()
            if rows:
                # The local copy can omit signed URLs. Defer the directory
                # scan and pruning until the live response arrives.
                return dict(rows=self.art_rows(rows, partial=True), cached=True)

        # A new account (or an upgrade without a snapshot) can fill the TV's
        # 16-card grid after the first page. Don't prune art for later pages.
        paged = False

        def show_page(rows):
            nonlocal paged
            preview.accept(json.dumps(self.art_rows(rows, partial=True)))
            paged = True

        rows = self.stations(first_page=show_page) if preview is not None else self.stations()
        return dict(rows=self.art_rows(rows), paged=paged)

    def search_factories(self, text):
        rows = super().search_factories(text)
        return [(key, name, self.search_images.get(key, "")) for key, name in rows]


def station_art(url, saved=False, disk_only=False):
    preferred = public_thumbnail(url)
    if disk_only:
        return station_cache.read(preferred) if saved and station_cache is not None else b""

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


def invalid_station_art(url):
    if station_cache is not None:
        station_cache.invalidate(public_thumbnail(url))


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


def run(action, x="", y="", pos=0, preview=None):
    global client, current, station_cache
    if action in ("boot", "restore"):
        if action == "boot":
            if station_cache is None and y:
                station_cache = StationArtCache(Path(y) / "saved-station-art")
            if client is None:
                client = TVPandora(
                    session_store=Store(x),
                    station_cache=Path(y) / "saved-stations" / "library.json" if y else None,
                )
        if client.session is None:
            client.restore()
        if client.session:
            return client.launch_library(preview, restore=True)
        if client.restore_retryable:
            return dict(retryRestore=True)
        return dict(notice=client.session_notice) if client.session_notice else {}
    if action == "check":
        client.check_connection()
        return dict(message="Connected to Pandora. Ready to sign in.")
    if action == "login":
        client.login(x.strip(), y, keep_signed_in=pos == 1)
        return dict(**client.launch_library(preview), saved=client.saved_session)
    if action == "logout":
        current = None
        if station_cache is not None:
            station_cache.set_library(())
        client.sign_out()
        return dict(notice=client.session_notice) if client.session_notice else {}
    if action == "stations":
        return dict(rows=client.art_rows(client.stations()))
    if action == "refresh":
        # Only apply on Player's serialized API worker. A manual refresh,
        # edit or sign-out while the read was in flight supersedes this job.
        rows = x.apply(client)
        return {} if rows is None else dict(rows=client.art_rows(rows))
    if action in ("rename", "remove"):
        if action == "remove" and current and current.source == x:
            raise PandoraError("Play another station before removing this one.")
        return dict(rows=client.art_rows(client.edit_station(x, action, y)))
    if action == "search":
        return dict(results=client.search_factories(x))
    if action == "create":
        image = client.search_images.get(x, "")
        key, name = client.create_station(x)
        # A new station can be displayed immediately, without a library
        # refresh. Admit its artwork only after the server confirms creation.
        if not client.station_images.get(key):
            client.station_images[key] = image
        client.sync_art()
        return dict(created=client.saved_row(key, name))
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


def lyric_rows(lrc):
    """Keep Android's UTF-16 offsets and shift repeated choruses as a unit."""
    import lyrics

    def stamp(tag):
        return round(lyrics.cue_seconds(tag) * 1000)

    def units(text):
        return len(text.encode("utf-16-le")) // 2

    lines = [line[:4096] for line in lrc[:lyrics.MAX_LYRICS].splitlines()[:1200]]
    offset = 0
    for line in lines:
        match = lyrics.OFFSET.fullmatch(line.strip())
        if match:
            offset = int(match[1])

    groups = {}
    count = 0
    for line in lines:
        tags = lyrics.LINE_TAG.findall(line)[:8]
        if not tags:
            continue
        first = stamp(tags[0])
        raw = lyrics.LINE_TAG.sub("", line).strip()
        parts = lyrics.WORDS.split(raw)
        text = "".join(parts[::2]).strip()[:4096]
        spans = []
        stop = None
        cursor = units(parts[0].lstrip())
        if len(parts) <= 257:
            for time, chunk in zip(parts[1::2], parts[2::2]):
                t = stamp(time)
                if t < (spans[-1][0] if spans else first):
                    spans = []
                    break
                clean = chunk.lstrip()
                if cursor:
                    cursor += units(chunk) - units(clean)
                if clean:
                    spans.append([t, cursor, cursor + units(clean.rstrip())])
                cursor += units(clean)
            if spans and not parts[-1].strip() and stamp(parts[-2]) > spans[-1][0]:
                stop = stamp(parts[-2])

        for tag in tags:
            start = max(0, stamp(tag) - offset)
            delta = start - first
            group = groups.setdefault(start, {})
            row = [start, text]
            if spans:
                row.append([[max(0, t + delta), a, b] for t, a, b in spans])
                if stop is not None:
                    row.append(stop + delta)
            if len(row) > len(group.get(text, [])):
                group[text] = row
            count += 1
            if count >= 1200:
                break
        if count >= 1200:
            break

    result = []
    for time in sorted(groups):
        group = groups[time]
        if len(group) > 1:
            group.pop("", None)
        if len(group) > 1:
            result.append([time, " ".join(group)[:4096]])
        else:
            result.extend(group.values())
    return result


def lines(idx, seconds):
    import lyrics

    item = current
    if item and item.index == idx and item.kind == "TrackItem":
        try:
            record = lyrics.lookup(item.artist, item.name, item.album, str(seconds))
            return json.dumps(lyric_rows(record["syncedLyrics"]))
        except Exception:
            pass
    return "[]"
