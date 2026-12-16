import json
import os
import re
import tempfile
from contextlib import nullcontext
from urllib.request import build_opener

import lyrics
from native_pandora import MediaRedirects, PandoraError, media_url
from native_pandora_art import CoverRedirects, supported_url
from native_pandora_rest import DirectPandora, _station, _https
from native_pandora_session import KeyringError, SavedSession


def thumbnail(row):
    # A 32-unit tile occupies 64 px at 1080p and 128 px at 4K.
    choices = []
    for field in ("art", "stationArt", "artUrl", "stationArtUrl", "albumArt"):
        value = row.get(field)
        for item in value if isinstance(value, list) else [value]:
            size = item.get("size") if isinstance(item, dict) else None
            url = item.get("url") if isinstance(item, dict) else item
            if not isinstance(url, str):
                continue
            try:
                url = media_url(_https(url))
            except PandoraError:
                continue
            if type(size) is not int or size <= 0:
                size = 0
            choices.append((size < 128, size if size >= 128 else -size, url))
        if choices:
            return min(choices)[2]
    return ""


class TVPandora(DirectPandora):
    # Capture artwork before the shared client reduces each page to ID/name pairs.
    def request(self, endpoint, payload):
        result = super().request(endpoint, payload)
        if endpoint == "/v1/station/getStations":
            rows = result.get("stations")
            for row in rows[:50] if isinstance(rows, list) else ():
                station = _station(row)
                if station:
                    self.images[station[0]] = thumbnail(row)
        elif endpoint == "/v1/search/fullSearch":
            for category in ("artists", "songs", "genres", "stations"):
                rows = result.get(category)
                for row in rows[:30] if isinstance(rows, list) else ():
                    if not isinstance(row, dict):
                        continue
                    code = row.get("stationCode")
                    music = row.get("musicId")
                    if (
                        not code
                        and isinstance(music, str)
                        and re.fullmatch("[RSG][0-9]+", music)
                    ):
                        code = "mc" + music
                    if isinstance(code, str):
                        self.images["SF:" + code.strip()] = thumbnail(row)
        return result

    def stations(self):
        self.images = {}
        rows = super().stations()
        return [(key, name, self.images.get(key, "")) for key, name in rows]

    def search_factories(self, text):
        self.images = {}
        rows = super().search_factories(text)
        return [(key, name, self.images.get(key, "")) for key, name in rows]


def station_art(url):
    # Older station records reference retired hosts for public artwork.
    legacy = re.fullmatch(
        r"https://mediaserver-cont-[a-z0-9-]+\.pandora\.com(/images/public/[A-Za-z0-9_./-]+)",
        url,
    )
    if legacy and ".." not in url:
        data = _station_image("https://cont-1.p-cdn.com" + legacy[1])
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
        item = client.after_snooze(current, pos, client.snooze(current, pos))
        if not item:
            return dict(message="Song snoozed.")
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
