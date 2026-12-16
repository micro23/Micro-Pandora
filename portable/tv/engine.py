import json
import os
import tempfile
from contextlib import nullcontext
from dataclasses import replace
from urllib.request import build_opener

import lyrics
from native_pandora import MediaRedirects, PandoraError, media_url
from native_pandora_art import CoverRedirects, supported_url
from native_pandora_rest import DirectPandora, public_thumbnail, thumbnail
from native_pandora_session import KeyringError, SavedSession


class TVPandora(DirectPandora):
    def stations(self):
        rows = super().stations()
        return [(key, name, self.station_images.get(key, "")) for key, name in rows]

    def search_factories(self, text):
        rows = super().search_factories(text)
        return [(key, name, self.search_images.get(key, "")) for key, name in rows]


def station_art(url):
    preferred = public_thumbnail(url)
    if preferred != url:
        data = _station_image(preferred)
        if data:
            return data
    return _station_image(url)


def _station_image(url):
    # Separate opener, no listener headers or session cookies.
    try:
        with build_opener(MediaRedirects()).open(media_url(url), timeout=5) as response:
            data = response.read(1048577)
            if len(data) <= 1048576:
                return data
    except Exception:
        pass
    return b""


class Store:
    def __init__(self, vault):
        self.vault = vault

    def transaction(self):
        return nullcontext()

    def save(self, device, token, login=None):
        if not self.vault.save(json.dumps([device, token])):
            raise KeyringError()

    def load(self):
        value = self.vault.load()
        return SavedSession(*json.loads(str(value))) if value else None

    def clear(self, **kwargs):
        self.vault.clear()


client = None
current = None


def run(action, x="", y="", pos=0):
    global client, current
    if action == "boot":
        if client is None:
            client = TVPandora(session_store=Store(x))
            client.restore()
        if client.session:
            return dict(rows=client.stations())
        return {}
    if action == "check":
        client.check_connection()
        return dict(message="Connected to Pandora. Ready to sign in.")
    if action == "login":
        client.login(x.strip(), y)
        return dict(rows=client.stations(), saved=client.saved_session)
    if action == "logout":
        current = None
        client.sign_out()
        return {}
    if action == "stations":
        return dict(rows=client.stations())
    if action in ("rename", "remove"):
        if action == "remove" and current and current.source == x:
            raise PandoraError("Play another station before removing this one.")
        return dict(rows=client.edit_station(x, action, y))
    if action == "search":
        return dict(results=client.search_factories(x))
    if action == "play":
        item = client.select(x, create=x.startswith("SF:"))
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
    if item and item.index == idx and item.cover_url:
        try:
            with build_opener(CoverRedirects()).open(
                supported_url(item.cover_url), timeout=6
            ) as r:
                data = r.read(4194305)
                if len(data) <= 4194304:
                    return data
        except Exception:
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
