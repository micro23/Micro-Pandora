"""Read public radio text metadata. Never open an audio URL or forward account headers."""
from datetime import datetime
from http.client import HTTPException, HTTPSConnection
import json
import re
from time import time
from urllib.parse import urlsplit

# wo_recent_api_url published on the broadcasters' playlist pages.
AMPERWAVE = {"FM:wpdh": 3684, "FM:wrrv": 3683}
MAX_BYTES = 128 * 1024
MAX_AGE = 8 * 60


def feed(station, url):
    if station in AMPERWAVE:
        return "nowplaying.amperwave.net", f"/prt/nowplaying/2/10/{AMPERWAVE[station]}/nowplaying.json"
    parts = urlsplit(url)
    if re.fullmatch(r"ice[0-9]+[.]somafm[.]com", parts.hostname or ""):
        match = re.fullmatch(r"/([a-z0-9]{1,40})-[0-9]+-(?:aac|mp3)", parts.path)
        if match:
            return "somafm.com", "/songs/" + match[1] + ".json"
    if parts.hostname in ("stream.radioparadise.com", "stream-uk1.radioparadise.com"):
        channel = {"ti-main": 0, "aac": 0, "mellow": 1, "rock": 2, "world-etc": 3}.get(
            parts.path.lstrip("/").rsplit("-", 1)[0])
        if channel is not None:
            return "api.radioparadise.com", f"/api/now_playing?chan={channel}"
    return None


def clean(title, artist, station=""):
    if not isinstance(title, str) or not isinstance(artist, str):
        return None
    title, artist = title.strip(), artist.strip()
    # ICY commonly places "Artist - Title" in just one field.
    if not artist and title.count(" - ") == 1:
        artist, title = (s.strip() for s in title.split(" - ", 1))
    for value in (title, artist):
        if (not 1 <= len(value) <= 180 or not value.isprintable()
                or value.casefold() in ("unknown", "unknown artist", "unknown title", "live", "advertisement",
                                       "ad break", "station id", "commercial break", "various artists", station.casefold())
                or re.search(r"https?://|www[.]|[<>]|(?:^|\s)(?:adwtag|adbreak|adtype)=", value, re.I)):
            return None
    return (title, artist) if title.casefold() != artist.casefold() else None


def parse(host, data, now):
    if not isinstance(data, dict):
        return None
    if host == "api.radioparadise.com":
        entry = data
    else:
        recent = data.get("performances" if host == "nowplaying.amperwave.net" else "songs")
        if not isinstance(recent, list) or not recent or not isinstance(recent[0], dict):
            return None
        entry = recent[0]
        try:
            started = (datetime.strptime(entry["time"], "%Y-%m-%dT%H:%M:%S%z").timestamp()
                       if "performances" in data else int(entry["date"]))
        except (KeyError, TypeError, ValueError, OverflowError):
            return None
        if not -30 <= now - started < MAX_AGE:
            return None
    return clean(entry.get("title"), entry.get("artist"))


def now_playing(station, url):
    endpoint = feed(station, url)
    if not endpoint:
        return None
    host, path = endpoint
    connection = HTTPSConnection(host, timeout=4)
    try:
        connection.request("GET", path, headers={"Accept": "application/json", "User-Agent": "Micro-Pandora",
                                                  "Cache-Control": "no-cache"})
        with connection.getresponse() as response:
            if response.status != 200 or int(response.getheader("Age", "0")) > 90:
                return None
            raw = response.read(MAX_BYTES + 1)
            if len(raw) > MAX_BYTES:
                return None
            return parse(host, json.loads(raw), time())
    except (OSError, ValueError, HTTPException, RecursionError):
        return None
    finally:
        connection.close()
