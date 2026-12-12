"""Direct listener playback using Pandora's unofficial REST interface.

Protocol reference: https://6xq.net/pandora-apidoc/rest/
Only the helper handles station tokens, signed stream URLs and playback receipts.
"""

from collections import deque
from dataclasses import replace
from http.client import HTTPException
import re
from urllib.error import HTTPError
from urllib.request import build_opener

from native_pandora import Item, MediaRedirects, PandoraError, STATION_ID, media_url
from native_pandora_art import supported_url as supported_art_url
from native_pandora_rest_session import RestSession


def _text(value, limit=512):
    return value.strip()[:limit] if isinstance(value, str) else ""


def _station(row):
    if not isinstance(row, dict):
        return None
    number = str(row.get("stationId", ""))
    if not re.fullmatch(r"[0-9]{1,32}", number):
        return None
    key = row.get("pandoraId")
    if not isinstance(key, str) or not STATION_ID.fullmatch(key):
        key = "ST:" + number
    return key, number, _text(row.get("name"), 256) or "Pandora station"


def _cover(row):
    art = row.get("albumArt")
    if not isinstance(art, list):
        return ""
    # Sizes can come from different hosts. Rank only covers the loader accepts.
    sizes = []
    for entry in art:
        if not isinstance(entry, dict) or type(entry.get("size")) is not int or entry["size"] <= 0:
            continue
        try:
            url = supported_art_url(entry.get("url"))
        except ValueError:
            continue
        sizes.append((abs(entry["size"] - 640), url))
    return min(sizes)[1] if sizes else ""


def _enabled(value):
    # Some playlist fields are encoded as 0/1 or strings rather than booleans.
    return (value is True or (type(value) is int and value == 1)
            or (isinstance(value, str) and value.strip().lower() in ("true", "1")))


def _skip_url(row):
    return row.get("audioSkipUrl") or row.get("audioSkipURL")


def _can_skip(row):
    # An explicit restriction always wins. Never infer permission from
    # "allowSkipAfterLimit", ad rewards or the presence of another song.
    flags = [row[key] for key in ("allowSkip", "canSkip") if key in row]
    if flags:
        return all(_enabled(flag) for flag in flags)
    if _enabled(row.get("allowSkipTrackWithoutLimit")):
        return True
    # If the response only offers an audio skip URL, the server must
    # acknowledge that request before the local queue can advance.
    try:
        return bool(media_url(_skip_url(row)))
    except PandoraError:
        return False


def _track(source, index, row):
    if not isinstance(row, dict):
        raise PandoraError("Pandora returned an invalid playlist entry.")
    kind = row.get("trackType")
    ad = kind in ("Ad", "AudioAd", "Advertisement") or _enabled(row.get("isAd"))
    if not ad and kind not in ("Track", "Song"):
        raise PandoraError("Pandora requested a playback item this player cannot handle.")
    url = media_url(row.get("audioURL") or row.get("audioUrl"))
    token = row.get("trackToken", "")
    if not isinstance(token, str) or len(token) > 4096 or (not ad and not token):
        raise PandoraError("Pandora returned an invalid track identifier.")
    seconds = row.get("trackLength")
    length = round(seconds * 1000) if type(seconds) in (int, float) and 0 < seconds < 86400 else 0
    rating = row.get("rating")
    return Item(source, index, url, "Pandora ad" if ad else _text(row.get("songTitle")) or "Pandora track",
                "AudioAdItem" if ad else "TrackItem", token, _text(row.get("artistName")), length,
                not ad and _can_skip(row),
                can_rate=not ad and _enabled(row.get("allowFeedback")),
                rating="UP" if rating == 1 else "DOWN" if rating == -1 else "",
                album=_text(row.get("albumTitle")), cover_url=_cover(row))


def _receipt(url):
    # Receipts go to signed media URLs, with no API cookies or listener headers.
    # Follow the same HTTPS-only, Pandora-host redirects as audio playback.
    try:
        with build_opener(MediaRedirects()).open(media_url(url), timeout=5) as response:
            if not 200 <= response.status < 300:
                raise PandoraError("Pandora did not confirm the playback event.")
    except HTTPError as error:
        error.close()
        if error.code == 429:
            raise PandoraError("Pandora’s playback request limit has been reached.") from None
        raise PandoraError(f"Pandora declined the playback request (HTTP {error.code}).") from None
    except (OSError, HTTPException):
        raise PandoraError("Could not reach Pandora to confirm playback. Check your connection.") from None


class DirectPandora(RestSession):
    def __init__(self, *, receipt=_receipt, **kwargs):
        super().__init__(**kwargs)
        self.receipt = receipt
        self.station_ids = {}
        self.seeds = {}
        self.queue = deque()
        self.index = 0
        self.current = {}
        self.started = False

    def _forget(self):
        self.station_ids.clear()
        self.seeds.clear()
        self.queue.clear()
        self.current = {}
        self.started = False
        return super()._forget()

    def stations(self):
        ids, names = {}, {}
        for offset in range(0, 500, 50):
            result = self.request("/v1/station/getStations", {"pageSize": 50, "startIndex": offset})
            rows = result.get("stations")
            if not isinstance(rows, list):
                raise PandoraError("Pandora did not return a station list.")
            before = len(ids)
            for row in rows[:50]:
                station = _station(row)
                if station:
                    key, number, name = station
                    ids[key], names[key] = number, name
            if rows and not ids:
                raise PandoraError("Pandora returned an unsupported station list.")
            total = result.get("totalStations")
            if len(rows) < 50 or len(ids) == before or (type(total) is int and len(ids) >= total):
                break
        self.station_ids.update(ids)
        return list(names.items())

    def search_factories(self, text):
        self.seeds.clear()
        query = text.strip()[:128]
        if not query:
            return []
        result = self.request("/v1/search/fullSearch", {"searchText": query})
        names = {}
        for category in ("artists", "songs", "genres", "stations"):
            rows = result.get(category)
            if not isinstance(rows, list):
                continue
            for row in rows[:30]:
                if not isinstance(row, dict):
                    continue
                code = _text(row.get("stationCode"), 100)
                music_id = _text(row.get("musicId"), 64)
                if not code and re.fullmatch(r"[RSG][0-9]+", music_id):
                    code = "mc" + music_id
                title = _text(row.get("name") or row.get("songTitle") or row.get("artistName"), 200)
                if not title or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", code):
                    continue
                if category == "songs" and _text(row.get("artistName")):
                    title += " — " + _text(row["artistName"], 100)
                key = "SF:" + code
                self.seeds[key] = (code, query)
                names[key] = title
        return list(names.items())[:50]

    def _fragment(self, station, start):
        if station not in self.station_ids:
            raise PandoraError("Choose a station from your Pandora library.")
        result = self.request("/v1/playlist/getFragment", {
            "stationId": self.station_ids[station], "isStationStart": start,
            "fragmentRequestReason": "Normal", "audioFormat": "aacplus",
            "startingAtTrackId": None, "onDemandArtistMessageArtistUidHex": None,
            "onDemandArtistMessageIdHex": None,
        })
        rows = result.get("tracks")
        if not isinstance(rows, list) or not 0 < len(rows) <= 100:
            raise PandoraError("Pandora did not return any playable audio for this station.")
        return deque(rows)

    def _advance(self, station, *, start=False):
        # Preserve the current queue if changing stations fails. Never filter out
        # or silently skip unknown items in a playlist.
        queue = self._fragment(station, start) if start or not self.queue else self.queue
        item = _track(station, self.index + 1, queue[0])
        self.index = item.index
        self.current = queue.popleft()
        self.queue = queue
        self.started = False
        return item

    def select(self, station, *, create=False):
        if create:
            if station not in self.seeds:
                raise PandoraError("Choose a station from the current results.")
            code, query = self.seeds[station]
            result = self.request("/v1/station/createStation", {
                "stationCode": code, "stationName": "", "searchQuery": query, "pandoraId": None,
            })
            created = _station(result)
            if not created:
                raise PandoraError("Pandora did not confirm the new station.")
            station, number, _ = created
            self.station_ids[station] = number
        return self._advance(station, start=True)

    def event(self, event, item, milliseconds):
        if item.index != self.index:
            raise PandoraError("This track is no longer current.")
        if event == "started":
            if self.started:
                self.request("/v1/station/playbackResumed", {"sync": False})
            elif item.track_token:
                self.request("/v1/station/trackStarted", {"trackToken": item.track_token})
            self.started = True
        elif event == "paused":
            self.request("/v1/station/playbackPaused", {"sync": False})
        elif event in ("ended", "skip"):
            if event == "skip" and not item.can_skip:
                raise PandoraError("Pandora does not allow skipping this item.")
            url = (_skip_url(self.current) if event == "skip" else
                   self.current.get("audioReceiptURL") or self.current.get("audioReceiptUrl"))
            if url:
                self.receipt(media_url(url))
            return self._advance(item.source)
        return None

    def rate(self, item, rating, milliseconds):
        if item.index != self.index or not item.can_rate or rating not in ("UP", "DOWN", ""):
            raise PandoraError("Pandora does not allow feedback on this item.")
        if rating:
            result = self.request("/v1/station/addFeedback",
                                  {"trackToken": item.track_token, "isPositive": rating == "UP"})
            self.current["feedbackId"] = result.get("feedbackId")
        else:
            feedback_id = str(self.current.get("feedbackId", ""))
            if not re.fullmatch(r"[0-9]{1,32}", feedback_id):
                raise PandoraError("Pandora did not supply an ID to remove this rating.")
            self.request("/v1/station/deleteFeedback", {"feedbackId": feedback_id})
            self.current.pop("feedbackId", None)
        return replace(item, rating=rating)
