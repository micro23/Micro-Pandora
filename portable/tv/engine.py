from http.client import HTTPException
from hashlib import sha256
from functools import lru_cache
from pkgutil import get_data
import json
import os
import tempfile
from pathlib import Path
from contextlib import nullcontext, suppress
from dataclasses import replace
from subprocess import CompletedProcess
from urllib.request import build_opener

from native_pandora import Item, MediaRedirects, PandoraError, media_url
from cover_art import cover_decoder
from native_pandora_art import CoverRedirects, MAX_COVER_BYTES, supported_url
from native_pandora_rest import DirectPandora, public_thumbnail, thumbnail
from native_pandora_session import KeyringError, KeyringSessionStore
from station_art_cache import StationArtCache, cache_key, fetch_image
from live_radio import allowed_logo, radio_library
from radio_logos import RadioLogos, packaged_mark


@lru_cache(maxsize=1)
def radio_groups():
    # Always read through the packaged loader, including inside app.imy.
    return json.loads(get_data("live_radio", "radio_groups.json"))


def radio_row(row):
    logo = row.get("logo", "")
    return (row["path"], row["name"], logo, sha256(logo.encode()).hexdigest() if logo else "",
            row["location"], row.get("scope", "live"), row.get("callSign", ""), row.get("frequency", ""))


class TVPandora(DirectPandora):
    radio = None
    radio_scope = ""

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.visible_pandora = {}
        self.broadcasts = {}
        self.outgoing = None

    def bind_radio(self):
        self.radio = None
        self.radio_scope = ""
        self.visible_pandora = {}
        self.broadcasts.clear()
        self.outgoing = None
        if self.station_cache:
            directory = self.station_cache.parent.parent
            self.radio, self.radio_scope = radio_library(directory, self)

    def saved_radio(self):
        self.broadcasts.clear()
        if self.session and self.radio:
            with suppress(PandoraError):
                return self.replace_radio(self.radio.stations(include_renamed=True))
        return []

    def replace_radio(self, stations):
        self.broadcasts = {row["path"]: row for row in stations}
        # Older builds auto-saved every play. Keep a listener's renamed rows
        # distinguishable from those implicit saves without rewriting the file.
        return [radio_row(row) + ((True,) if row.get("renamed") else ())
                for row in self.broadcasts.values()]

    def merged_rows(self, broadcasts):
        return [self.saved_row(key, name) for key, name in self.visible_pandora.items()] + broadcasts

    def search_both(self, text, local_only, limit=30, preview=None):
        broadcasts = []
        if self.session and self.radio and 0 < len(text.strip()) <= 128:
            try:
                # Keep the catalog copy canonical. The TV overlays any saved
                # alias by ID so an old search cannot revive a removed name.
                if local_only and (text == "nationwide" or text.startswith("metro:")):
                    metro = text.startswith("metro:")
                    group = text[6:] if metro else text
                    keys = radio_groups().get(group, ())
                    return [radio_row(dict(self.radio.catalog_row("FM:" + key),
                                           scope="local" if metro else "national"))
                            for key in keys[:limit]]
                broadcasts = [radio_row(row) for row in self.radio.search(text, limit=limit)]
            except PandoraError:
                if local_only:
                    raise
        if local_only:
            return broadcasts
        query = text.strip().casefold()
        if broadcasts:
            first = broadcasts[0]
            exact = {first[0][3:].casefold(), first[6].casefold(),
                     *(number.strip() for number in first[7].split("/"))}
        area = query.split(" ", 1)[0] in ("local", "national", "nationwide")
        if broadcasts and (query in exact or query.removesuffix(" radio") in exact
                           or area and not query.startswith("national public")):
            self.seeds.clear()
            return broadcasts
        if broadcasts and preview is not None:
            preview.accept(json.dumps(broadcasts))
        try:
            return broadcasts + self.search_factories(text)
        except PandoraError:
            if not broadcasts or not self.session:
                raise
            return broadcasts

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
        self.visible_pandora = dict(rows)
        return self.merged_rows(self.saved_radio())

    def launch_library(self, preview, *, restore=False):
        self.bind_radio()
        if restore:
            # The local copy can omit signed URLs. Defer the directory
            # scan and pruning until the live response arrives.
            rows = self.art_rows(self.cached_stations() or (), partial=True)
            if rows:
                return dict(rows=rows, cached=True)

        # A new account (or an upgrade without a snapshot) can fill the TV's
        # 16-card grid after the first page. Don't prune art for later pages.
        paged = False

        def show_page(rows):
            nonlocal paged
            preview.accept(json.dumps(dict(rows=self.art_rows(rows, partial=True), radioScope=self.radio_scope)))
            paged = True
            self.next_page = self.station_refresh(rows)
            return True

        self.next_page = None
        rows = self.stations(first_page=show_page) if preview is not None else self.stations()
        if paged:
            return dict(rows=self.merged_rows(self.saved_radio()), paged=True)
        return dict(rows=self.art_rows(rows), paged=False)

    def launch_refresh(self, paged):
        if not paged:
            return self.station_refresh()
        job, self.next_page = self.next_page, None
        return job

    def search_factories(self, text):
        rows = super().search_factories(text)
        return [(key, name, self.search_images.get(key, "")) for key, name in rows]


class CatalogLookup:
    """Prepare and apply on the API queue. Only the isolated reader waits for Pandora."""
    def __init__(self, text):
        self.query = text
        self.owner = client
        self.reader = client.catalog_reader()
        client.pending_catalog = self
        client.seeds.clear()
        self.result = {}

    def fetch(self, preview):
        if not self.current():
            return
        try:
            self.result = dict(results=self.reader.search_both(self.query, False, preview=preview))
        except PandoraError as error:
            self.result = dict(error=str(error))
        except (ValueError, OSError, HTTPException, RecursionError):
            self.result = dict(error="Could not search Pandora. Try again.")

    def current(self):
        return bool(client is self.owner and client.session and client.pending_catalog is self
                    and client.session == self.reader.session and client.radio is self.reader.radio)

    def finish(self):
        if not self.current():
            return json.dumps(dict(error="The station library changed. Search again."))
        client.pending_catalog = None
        if "results" in self.result:
            client.adopt_catalog(self.reader)
        return json.dumps(self.result)


def station_art(url, saved=False, disk_only=False):
    if allowed_logo(url):
        # Cold search tiles, saved stations and the playing cover all use
        # the same verified public mark, even on the first offline launch.
        if logos is not None and logos.bundled:
            from pkgutil import get_data
            with suppress(OSError, ImportError):
                mark = packaged_mark(url)
                if mark:
                    data = get_data("radio_logos", mark)
                    if data:
                        return data
        if logos is not None:
            with suppress(OSError):
                path = logos.local(url) if disk_only else logos.fetch(url)
                if path:
                    return path.read_bytes()
        return b""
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
    if allowed_logo(url):
        if logos is not None:
            logos.invalidate(url)
        return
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
logos = None
# The Java personal music source and Pandora each own separate index ranges.
radio_index = 1500000000


def run(action, x="", y="", pos=0, preview=None):
    global client, current, station_cache, logos, radio_index
    if action in ("boot", "restore"):
        if action == "boot":
            # Activity recreation and returning from Personal both tear
            # down the native stream, even if Python stayed resident.
            if current and current.kind == "live":
                current = None
            if station_cache is None and y:
                station_cache = StationArtCache(Path(y) / "saved-station-art")
            if client is None:
                logos = RadioLogos(Path(y) / "radio-logos", bundled=True) if y else None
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
        current = None
        return dict(**client.launch_library(preview), saved=client.saved_session)
    if action == "logout":
        current = None
        if station_cache is not None:
            station_cache.set_library(())
        client.sign_out()
        client.bind_radio()
        return dict(notice=client.session_notice) if client.session_notice else {}
    if action == "stations":
        return dict(rows=client.art_rows(client.stations()))
    if action == "refresh":
        # Only apply on Player's serialized API worker. A manual refresh,
        # edit or sign-out while the read was in flight supersedes this job.
        rows = x.apply(client)
        return {} if rows is None else dict(rows=client.art_rows(rows))
    if action == "pause-previous":
        # The selected live station has already been handed to Android. Keep
        # the outgoing Pandora event serialized with all other API mutations.
        previous, client.outgoing = client.outgoing, None
        if previous and client.session and str(previous.index) == x:
            client.event("paused", previous, pos)
        return {}
    if action in ("create", "play", "rename", "remove") and isinstance(x, str) and x.startswith("FM:"):
        if not client.session or not client.radio:
            raise PandoraError("Sign in before using live radio.")
        if action in ("rename", "remove"):
            if action == "remove" and current and current.source == x:
                raise PandoraError("Play another station before removing this one.")
            saved = client.radio.edit_station(x, action, y, include_renamed=True)
            if current and current.source == x:
                current = replace(current, name=y.strip())
            return dict(rows=client.merged_rows(client.replace_radio(saved)))
        if action == "play" and current and current.kind != "live" and y == str(current.index):
            client.outgoing = current
        # The API executor owns this session's saved rows. A repeat tune
        # does not need a directory lock, file read or redundant save.
        row = client.broadcasts.get(x)
        if action == "create":
            if row is None:
                row = client.broadcasts[x] = client.radio.save(x)
            return dict(created=radio_row(row))
        if row is None:
            row = client.radio.catalog_row(x)
        radio_index += 1
        current = Item(x, radio_index, client.radio.url(x), row["name"], "live", "",
                       row["location"], 0, False, cover_url=row.get("logo", ""))
        result = track_result(current)
        result["track"]["mark"] = row.get("callSign") or row.get("frequency", "")
        # A tune is transient. Only an explicit create can add a library row.
        result["track"]["logoKey"] = radio_row(row)[3]
        return result
    if action in ("rename", "remove"):
        if action == "remove" and current and current.source == x:
            raise PandoraError("Play another station before removing this one.")
        return dict(rows=client.art_rows(client.edit_station(x, action, y)))
    if action == "radio-areas":
        return dict(areas=sorted(key for key in radio_groups() if key != "nationwide"))
    if action in ("search", "radio-search"):
        limit = pos if type(pos) is int and 0 < pos <= 10000 else 30
        return dict(results=client.search_both(x, action == "radio-search", limit))
    if action == "create":
        image = client.search_images.get(x, "")
        key, name = client.create_station(x)
        # A new station can be displayed immediately, without a library
        # refresh. Admit its artwork only after the server confirms creation.
        if not client.station_images.get(key):
            client.station_images[key] = image
        client.visible_pandora[key] = name
        client.sync_art()
        return dict(created=client.saved_row(key, name))
    if action == "play":
        if current and current.kind == "live":
            current = None
        item = client.select(x)
    elif current is None or current.kind == "live" or current.index != int(x):
        return {}
    elif action == "recover-end":
        item = client.recover_end(current, pos)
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
    return track_result(item)


def track_result(item):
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
    if result["signed"] and client.radio_scope and ("rows" in result or args[0] in ("login", "boot", "restore")):
        result["radioScope"] = client.radio_scope
    return json.dumps(result)


def radio_now_playing(idx):
    from radio_metadata import now_playing
    item = current
    if not item or item.kind != "live" or item.index != idx:
        return "{}"
    song = now_playing(item.source, item.url)
    if not song or current is not item:
        return "{}"
    return json.dumps(dict(title=song[0], artist=song[1]))


def radio_lines(idx, title, artist):
    import lyrics
    item = current
    if not item or item.kind != "live" or item.index != idx:
        return "[]"
    text = lyrics.radio_text(artist, title)
    return json.dumps(text.splitlines() if current is item else [])


def live_stream(idx):
    item = current
    if client and client.session and item and item.kind == "live" and item.index == idx:
        return item.url
    return ""


def _same_track(item):
    latest = current
    # A rating may replace the item while keeping the same song. An index
    # alone can be reused after changing stations or signing in again.
    if latest is item:
        return True
    return latest is not None and (
        latest.source, latest.index, latest.track_token
    ) == (item.source, item.index, item.track_token)


def audio(idx, folder):
    item = current
    if not item or item.kind == "live" or item.index != idx:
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
            limit = 64 * 1024 * 1024
            expected = getattr(response, "headers", {}).get("Content-Length")
            if expected is not None:
                expected = int(expected)
                if not 0 < expected <= limit:
                    raise ValueError()
            while True:
                buf = response.read(65536)
                if not _same_track(item):
                    raise ValueError()
                if not buf:
                    # Bounded HTTP reads can reach EOF without raising on a
                    # truncated body. Never let that look like a song ending.
                    if not out.tell() or (expected is not None and out.tell() != expected):
                        raise ValueError()
                    break
                if out.tell() + len(buf) > limit:
                    raise ValueError()
                out.write(buf)
        return path
    except Exception:
        if path and os.path.exists(path):
            os.unlink(path)
        return ""


def _cover_sources(item, owner):
    urls = (item.cover_url, *item.cover_fallbacks) if item.cover_url else ()
    yield from urls
    if (item.kind != "TrackItem" or not item.artist or not item.album or not owner
            or owner is not client or not owner.session or not _same_track(item)):
        return
    reader = owner.catalog_reader()
    with suppress(PandoraError, OSError, ValueError, HTTPException):
        if owner is client and _same_track(item):
            matches = reader.album_covers(item.artist, item.album)
            yield from [url for url in matches if url not in urls][:2]


def art(idx):
    item = current
    if not item or item.index != idx:
        return b""

    if item.kind == "live":
        image = station_art(item.cover_url, saved=True) if item.cover_url else b""
        return image if _same_track(item) else b""

    for url in _cover_sources(item, client):
        if not url or not _same_track(item):
            break
        try:
            with build_opener(CoverRedirects()).open(supported_url(url), timeout=6) as r:
                data = r.read(MAX_COVER_BYTES + 1)
            if len(data) <= MAX_COVER_BYTES:
                cover_decoder(data)
                return data if _same_track(item) else b""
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
