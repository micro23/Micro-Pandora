"""Direct listener playback using Pandora's unofficial REST interface.

Protocol reference: https://6xq.net/pandora-apidoc/rest/
Only the helper handles station tokens, signed stream URLs and playback receipts.
"""

from collections import deque
from dataclasses import replace
from http.client import HTTPException
import re
from ssl import SSLCertVerificationError
from urllib.error import HTTPError
from urllib.request import build_opener

from native_pandora import ConnectionUnavailable, Item, MediaRedirects, PandoraError, STATION_ID, media_url
from native_pandora_art import supported_url as supported_art_url
from native_pandora_rest_session import FormatUnavailable, RestSession, SessionExpired, SourceUnavailable
import station_library


def _text(value, limit=None):
    # The REST reader bounds the entire response. Keep human-readable
    # credits intact and apply field limits only to protocol identifiers.
    if not isinstance(value, str):
        return ""
    text = value.strip()
    return text[:limit] if limit is not None else text


def thumbnail(row):
    # Use the same high-resolution source for cards and station menus. Prefer the closest adequate
    # image, falling back to the largest available smaller size.
    choices = []
    for field in ("art", "stationArt", "artUrl", "stationArtUrl", "albumArt"):
        # A tiny generic thumbnail can accompany larger station-specific
        # variants. Album art is only a fallback for a missing station image.
        if field == "albumArt" and choices:
            break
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
            choices.append((size < 500, size if size >= 500 else -size, url))
    return min(choices, key=lambda choice: choice[:2])[2] if choices else ""


def public_thumbnail(url):
    # Older station records reference retired hosts for public artwork.
    legacy = re.fullmatch(
        r"https://mediaserver-cont-[a-z0-9-]+\.pandora\.com(/images/public/[A-Za-z0-9_./-]+)",
        url,
    )
    if legacy and ".." not in url:
        return "https://cont-1.p-cdn.com" + legacy[1]
    return url


def _station(row):
    if not isinstance(row, dict):
        return None
    number = str(row.get("stationId", ""))
    if not re.fullmatch(r"[0-9]{1,32}", number):
        return None
    key = row.get("pandoraId")
    if not isinstance(key, str) or not STATION_ID.fullmatch(key):
        key = "ST:" + number
    else:
        short = re.fullmatch(r"ST:([0-9]{1,32})", key)
        # Our legacy two-part key is specifically an alias of stationId.
        # Leave explicit subtype/source IDs alone: their identity may differ
        # from the numeric route the legacy endpoint expects.
        if short and int(short[1]) != int(number):
            raise PandoraError("Pandora returned conflicting station identities. Refresh your stations.")
    return key, number, _text(row.get("name")) or "Pandora station"


def _album_covers(row):
    # Prefer sized art over the unsized playback thumbnail, and retain at
    # most two same-track alternatives if the preferred size never arrives.
    sizes, unsized = [], []
    for field in ("albumArt", "artUrl", "albumArtUrl", "art"):
        value = row.get(field)
        for entry in value if isinstance(value, list) else [value]:
            size = None
            if isinstance(entry, dict):
                size = entry.get("size")
                if "size" in entry and (type(size) is not int or size <= 0):
                    continue
                entry = entry.get("url")
            if not isinstance(entry, str):
                continue
            try:
                url = supported_art_url(public_thumbnail(_https(entry) if field == "artUrl" else entry))
            except ValueError:
                continue
            if size is None:
                unsized.append(url)
            else:
                sizes.append((size < 960, size if size >= 960 else -size, url))
    urls = [url for _, _, url in sorted(sizes)] + unsized
    return tuple(dict.fromkeys(urls))[:3]


def _album_fields(row):
    covers = _album_covers(row)
    return dict(cover_url=covers[0], cover_fallbacks=covers[1:]) if covers else {}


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


def _bitrate(row):
    rate = str(row.get("bitrate") or row.get("bitRate") or "")
    if not re.fullmatch("[0-9]{1,6}", rate):
        return 0
    value = int(rate)
    if value >= 10000:
        value = round(value / 1000)
    return value if 8 <= value <= 999 else 0


def _audio_source(row, ad):
    # Use only signed URLs offered for this item. Ads keep their original URL.
    variants = row.get("audioUrlMap")
    high = variants.get("highQuality") if isinstance(variants, dict) and not ad else None
    rate = _bitrate(row)
    if isinstance(high, dict):
        high_rate = _bitrate(high)
        if not rate or not high_rate or high_rate >= rate:
            try:
                return media_url(_https(high.get("audioUrl") or high.get("audioURL"))), high_rate
            except PandoraError:
                pass
    return media_url(_https(row.get("audioURL") or row.get("audioUrl"))), rate


def _reported_rating(row, *, playback):
    """Return Pandora's track rating, or None when the server response has no rating."""
    fields = ("feedbackValue", "rating") if playback else ("rating", "feedbackValue")
    for field in fields:
        value = row.get(field)
        # bool is a subclass of int in Python; a flag must not thumb a song.
        if type(value) is int and value in (-1, 0, 1):
            return {-1: "DOWN", 0: "", 1: "UP"}[value]
        if isinstance(value, str) and value in ("", "UP", "DOWN"):
            return value
    return None


def _track(source, index, row):
    if not isinstance(row, dict):
        raise PandoraError("Pandora returned an invalid playlist entry.")
    kind = row.get("trackType")
    ad = kind in ("Ad", "AudioAd", "Advertisement") or _enabled(row.get("isAd"))
    if not ad and kind not in ("Track", "Song"):
        raise PandoraError("Pandora requested a playback item this player cannot handle.")
    url, bitrate = _audio_source(row, ad)
    token = row.get("trackToken", "")
    if not isinstance(token, str) or len(token) > 4096 or (not ad and not token):
        raise PandoraError("Pandora returned an invalid track identifier.")
    seconds = row.get("trackLength")
    length = round(seconds * 1000) if type(seconds) in (int, float) and 0 < seconds < 86400 else 0
    return Item(source, index, url, "Pandora ad" if ad else _text(row.get("songTitle")) or "Pandora track",
                "AudioAdItem" if ad else "TrackItem", token, _text(row.get("artistName")), length,
                not ad and _can_skip(row),
                can_rate=not ad and _enabled(row.get("allowFeedback")),
                can_snooze=not ad and _enabled(row.get("allowTiredOfTrack")),
                rating=(_reported_rating(row, playback=False) or "") if not ad else "",
                album=_text(row.get("albumTitle")), bitrate_kbps=bitrate, **_album_fields(row))


def _https(url):
    # Some playback items still name an HTTP CDN. Only attempt HTTPS, and
    # pass the result through the same host checks as every other media URL.
    if isinstance(url, str) and url.startswith("http://"):
        return "https://" + url[7:]
    return url


def _playback_item(station, generation, row):
    kind = row.get("type")
    if kind == "SimStreamViolation":
        raise PandoraError("Pandora is playing on another device. Pause it there first.")
    if type(row.get("index")) is not int or row["index"] < 0:
        raise PandoraError("Pandora did not identify the current playback item.")
    actions = row.get("interactions")
    if not isinstance(actions, list):
        actions = []
    ad = kind in ("AudioAdItem", "AudioAd", "Ad", "Advertisement") or _enabled(row.get("isAd"))
    if not ad and kind not in ("Track", "TrackItem", "Song"):
        raise PandoraError("Pandora requested a playback item this player cannot handle.")
    token = row.get("trackToken") or ""
    if not isinstance(token, str) or len(token) > 4096:
        raise PandoraError("Pandora returned an invalid track identifier.")
    duration = row.get("duration")
    length = round(duration * 1000) if type(duration) in (int, float) and 0 < duration < 86400 else 0
    skip = "SKIP" in actions and all(_enabled(row[k]) for k in ("allowSkip", "canSkip") if k in row)
    rate = (_enabled(row.get("allowFeedback", True))
            and any(key in actions for key in ("THUMB", "THUMB_UP", "THUMB_DOWN")))
    snooze = _enabled(row.get("allowTiredOfTrack", "SNOOZE" in actions or (rate and skip)))
    url, bitrate = _audio_source(row, ad)
    return Item(station, generation, url,
                "Pandora ad" if ad else _text(row.get("songName") or row.get("name")) or "Pandora track",
                "AudioAdItem" if ad else "TrackItem", token, _text(row.get("artistName")), length,
                can_skip=not ad and skip,
                can_rate=not ad and rate and bool(token and _text(row.get("pandoraId"))),
                can_snooze=not ad and bool(token) and snooze,
                rating=(_reported_rating(row, playback=True) or "") if not ad else "",
                album=_text(row.get("albumName")), bitrate_kbps=bitrate, **_album_fields(row))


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
        if error.code == 408 or 500 <= error.code < 600:
            raise ConnectionUnavailable("Pandora could not confirm playback yet.") from None
        raise PandoraError(f"Pandora declined the playback request (HTTP {error.code}).") from None
    except (OSError, HTTPException) as error:
        if isinstance(getattr(error, "reason", error), SSLCertVerificationError):
            raise PandoraError("Could not verify Pandora’s playback server.") from None
        raise ConnectionUnavailable("Could not reach Pandora to confirm playback. Check your connection.") from None


class _StationPreview(list):
    """Selectable rows plus the count needed to validate a deferred next page."""

    def __init__(self, rows, total):
        super().__init__(rows)
        self.total = total


class StationRefresh:
    """A read-only refresh. Only the owner thread may commit it or renew login."""

    def __init__(self, client, page=None, *, required_station=None):
        self.required_station = required_station
        self.page = None
        if page:
            keys = [key for key, _ in page]
            self.page = (dict(page), {k: client.station_ids[k] for k in keys},
                         client.station_images.copy(), client.locked_stations.copy(),
                         getattr(page, "total", None))
        self.identity = (client._device, client.session, client._library_version)
        self.reader = DirectPandora(session_store=None, connection=client.connection)
        self.reader.session = client.session
        self.reader._csrf = client._csrf
        self.error = None

    def fetch(self):
        # No keyring, cache writes, playback queue or shared HTTP connection
        # on this thread. A stale worker cannot sign the active listener out.
        try:
            self.rows = self.reader.stations(resume=self.page) if self.page else self.reader.stations()
        except (PandoraError, OSError, ValueError, HTTPException) as error:
            self.error = error

    def apply(self, client):
        if self.identity != (client._device, client.session, client._library_version):
            return None
        if self.required_station is not None:
            # This optional post-creation refresh must neither renew a session
            # nor erase a confirmed addition when a replica is lagging.
            number = client.station_ids.get(self.required_station)
            if self.error or not number or self.reader.station_ids.get(self.required_station) != number:
                return None
        if isinstance(self.error, SessionExpired):
            # Revalidate and renew only on the owner, using normal auth rules.
            return client.stations()
        if self.error:
            raise self.error
        reader = self.reader
        if client._csrf is None:
            client._csrf = reader._csrf
        return client._accept_library(self.rows, reader.station_ids,
                                      reader.station_images, reader.locked_stations)


class DirectPandora(RestSession):
    _SOURCE = "/v1/playback/source"
    _FRAGMENT = "/v1/playlist/getFragment"
    def __init__(self, *, receipt=_receipt, station_cache=None, **kwargs):
        super().__init__(**kwargs)
        self.receipt = receipt
        self.station_cache = station_cache
        self._reset_state()

    def _reset_state(self):
        self._library_version = 0
        self._library_names = None
        self._confirming_edit = None
        self._standard_only_routes = set()
        self.station_ids = {}
        self.locked_stations = set()
        self.station_images = {}
        self.search_images = {}
        self.search_details = {}
        self.seeds = {}
        self.queue = deque()
        self.index = 0
        self.receipted_index = None
        self.current = {}
        self.playback_source = ""
        self.started = False

    def _forget(self):
        if self.station_cache and self._device:
            station_library.clear(self.station_cache, self._device)
        self._library_version += 1
        self._library_names = None
        self._standard_only_routes.clear()
        self.station_ids.clear()
        self.locked_stations.clear()
        self.station_images.clear()
        self.search_images.clear()
        self.search_details.clear()
        self.seeds.clear()
        self.queue.clear()
        self.current = {}
        self.playback_source = ""
        self.started = False
        return super()._forget()

    def cached_stations(self):
        if not (self.station_cache and self.session and self.saved_session and self._device):
            return None
        records = station_library.read(self.station_cache, self._device)
        if not records:
            return None
        ids, images, locked, rows = {}, {}, set(), []
        for key, number, name, image, protected in records:
            ids[key] = number
            images[key] = image
            if protected:
                locked.add(key)
            rows.append((key, name))
        self._library_names = dict(rows)
        self.station_ids.update(ids)
        self.station_images, self.locked_stations = images, locked
        return rows

    def station_refresh(self, page=None, *, required_station=None):
        return StationRefresh(self, page, required_station=required_station)

    def _accept_library(self, rows, ids, images, locked):
        names = dict(rows)
        if self._confirming_edit is not None:
            # A lagging replica can return the pre-edit list. Reject it before
            # replacing either the saved preview or the live station metadata.
            key, expected = self._confirming_edit
            if names.get(key) != expected:
                raise PandoraError("Pandora has not confirmed this change. Refresh your stations.")
        self._library_version += 1
        self._library_names = names
        self.station_ids.update(ids)
        self.station_images, self.locked_stations = images, locked
        self._save_library()
        return rows

    def _save_library(self):
        if self.station_cache and self.saved_session and self._device and self._library_names is not None:
            station_library.save(self.station_cache, self._device, list(self._library_names.items()),
                                 self.station_ids, self.station_images, self.locked_stations)

    def stations(self, *, first_page=None, resume=None):
        # The first page is a transient preview. Only a complete, owner-validated
        # collection can replace the last good snapshot.
        names, ids, images, locked, total = resume or ({}, {}, {}, set(), None)
        for offset in range(50 if resume else 0, station_library.MAX_STATIONS, 50):
            result = self.request("/v1/station/getStations", {"pageSize": 50, "startIndex": offset})
            rows = result.get("stations")
            if not isinstance(rows, list):
                raise PandoraError("Pandora did not return a station list.")
            before = len(ids)
            for row in rows[:50]:
                station = _station(row)
                if station:
                    key, number, name = station
                    if key in ids and ids[key] != number:
                        raise PandoraError("Pandora returned conflicting station identities. Refresh your stations.")
                    if offset and key in ids:
                        # The server's page boundary moved during the read.
                        # A partial overlap still displaces a station.
                        raise PandoraError("Pandora returned an incomplete station list. Refresh your stations.")
                    ids[key], names[key] = number, name
                    images[key] = thumbnail(row)
                    if name.casefold() in ("quickmix", "shuffle", "shuffle stations") or row.get("isQuickMix") or row.get("isShuffle"):
                        locked.add(key)
            if rows and not ids:
                raise PandoraError("Pandora returned an unsupported station list.")
            reported = result.get("totalStations")
            if type(reported) is int and reported >= 0:
                # An empty final page may itself report zero.
                total = max(total or 0, reported)
            # Short or repeated pages can arrive without an HTTP error. Count
            # raw positions (including unsupported rows) against the reported
            # total, and never replace the saved library with a broken prefix.
            received = offset + min(len(rows), 50)
            last_page = len(rows) < 50 or received >= station_library.MAX_STATIONS
            if (rows and len(ids) == before) or (last_page and total is not None and received < total):
                raise PandoraError("Pandora returned an incomplete station list. Refresh your stations.")
            if len(rows) < 50 or (total is not None and received >= total):
                break
            if not offset and first_page is not None:
                # Only the first page may be visible until the remaining
                # requests finish. Never persist an incomplete collection.
                self.station_ids.update(ids)
                self.station_images = images.copy()
                self.locked_stations = locked.copy()
                if first_page(_StationPreview(names.items(), total)) is True:
                    return None
        return self._accept_library(list(names.items()), ids, images, locked)

    def edit_station(self, key, action, name):
        if not isinstance(key, str) or key not in self.station_ids:
            raise PandoraError("Choose a station from your library.")
        if key in self.locked_stations:
            raise PandoraError("QuickMix and Shuffle cannot be changed.")
        number = self.station_ids[key]
        if action == "rename" and isinstance(name, str):
            name = name.strip()
            if not name or len(name) > 128 or not name.isprintable():
                raise PandoraError("Enter a station name of 1 to 128 printable characters.")
            reply = self.request("/v1/station/updateStation", {"stationId": number, "name": name})
        elif action == "remove" and name == "":
            reply = self.request("/v1/station/removeStation", {"stationId": number})
        else:
            raise PandoraError("Invalid station edit.")
        if reply.get("success") is False:
            raise PandoraError("Pandora declined this station change.")
        # Once an edit is accepted an older in-flight read must never put
        # the old row back, even if the confirmation request goes offline.
        self._library_version += 1
        if self._library_names is not None and key in self._library_names:
            if action == "remove":
                self._library_names.pop(key)
            else:
                self._library_names[key] = name
            self._save_library()
        self._confirming_edit = (key, name if action == "rename" else None)
        try:
            rows = self.stations()
        finally:
            self._confirming_edit = None
        if action == "remove":
            self.station_ids.pop(key, None)
        return rows

    def catalog_reader(self):
        # A search may outlive this listener. Isolate mutable results, cookies
        # and auth failures. Only the real session may read or write credentials.
        from copy import copy
        reader = copy(self)
        reader.session_store = reader.station_cache = None
        reader.saved_session = reader.keep_signed_in = False
        # _forget() can run inside request() before the owner sees the result.
        # Isolate every mutable playback collection, including the track queue.
        reader._reset_state()
        return reader

    def album_covers(self, artist, album):
        """Look up the release, never the first loose song or artist hit."""
        def key(text):
            return " ".join(re.findall(r"\w+", _text(text).casefold().replace("&", " and ")))

        wanted = key(artist), key(album)
        if not all(wanted):
            return ()
        result = self.request("/v1/search/fullSearch", {"query": f"{artist} {album}"[:128]})
        urls = {}
        for group, default in (("items", ""), ("albums", "album"), ("songs", "track")):
            rows = result.get(group)
            for row in rows[:100] if isinstance(rows, list) else ():
                if not isinstance(row, dict):
                    continue
                kind = _text(row.get("type", default)).lower()
                if kind not in ("album", "track", "song"):
                    continue
                title = row.get("albumName") or row.get("albumTitle")
                if kind == "album":
                    title = title or row.get("name")
                if (key(row.get("artistName")), key(title)) == wanted:
                    urls.update(dict.fromkeys(_album_covers(row)))
        return tuple(urls)[:5]

    def adopt_catalog(self, reader):
        self.seeds = reader.seeds
        self.search_details = reader.search_details
        self.search_images = reader.search_images

    def search_factories(self, text):
        self.seeds.clear()
        self.search_images.clear()
        self.search_details.clear()
        query = text.strip()[:128]
        if not query:
            return []
        result = self.request("/v1/search/fullSearch", {"query": query})
        # The live catalog returns one ranked list. Older servers used buckets.
        items = result.get("items")
        if items is None:
            items = [dict(row, type=kind)
                     for group, kind in (("artists", "artist"), ("songs", "track"),
                                         ("genres", "genre"), ("stations", "station"))
                     if isinstance(result.get(group), list)
                     for row in result[group][:50] if isinstance(row, dict)]
        if not isinstance(items, list):
            raise PandoraError("Pandora did not return catalog results.")
        names = {}
        for row in items[:150]:
            if not isinstance(row, dict):
                continue
            kind = _text(row.get("type")).lower()
            if kind not in ("artist", "track", "song", "genre", "station"):
                continue
            code = _text(row.get("stationCode"), 100)
            music_id = _text(row.get("musicId"), 100)
            if not code and re.fullmatch(r"[RSG][0-9]{1,32}", music_id):
                code = "mc" + music_id
            if kind == "track":
                kind = "song"
            title = _text(row.get("name") or row.get("songTitle") or row.get("songName"))
            if kind == "artist" and not title:
                title = _text(row.get("artistName"))
            if not title or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", code):
                continue
            key = "SF:" + code
            if key in names:
                continue
            subtitle = _text(row.get("artistName")) if kind == "song" else ""
            names[key] = title + (" — " + subtitle if subtitle else "")
            self.seeds[key] = (code, query)
            self.search_details[key] = (kind, title, subtitle)
            self.search_images[key] = thumbnail(row)
            if len(names) == 50:
                break
        return list(names.items())

    def create_station(self, factory):
        """Save the selected result without touching the listener's active queue."""
        if not isinstance(factory, str) or factory not in self.seeds:
            raise PandoraError("Choose a station from the current results.")
        code, query = self.seeds[factory]
        result = self.request("/v1/station/createStation", {
            "stationCode": code, "stationName": "", "searchQuery": query, "pandoraId": None,
        })
        created = _station(result)
        if not created or result.get("success") is False:
            raise PandoraError("Pandora did not confirm the station. Refresh your stations before retrying.")
        station, number, name = created
        self._library_version += 1
        self.station_ids[station] = number
        self.station_images[station] = thumbnail(result) or self.search_images.get(factory, "")
        self.seeds.pop(factory)
        if self._library_names is not None:
            self._library_names[station] = name
            self._save_library()
        return station, name

    def _station_audio(self, endpoint, payload):
        # The account capability and one endpoint's format support are separate.
        # Keep an explicit format refusal scoped to that endpoint for this
        # session; another established playback path can still offer High.
        if self.high_quality_available is not False and endpoint not in self._standard_only_routes:
            try:
                return self.request(endpoint, {**payload, "audioFormat": "mp3-hifi"})
            except FormatUnavailable:
                self._standard_only_routes.add(endpoint)
        return self.request(endpoint, payload)

    def _verify_station(self, station, source, result, row=None):
        # Numeric station IDs and canonical ST source IDs are distinct
        # namespaces. Compare only recognizable identities in the same one.
        # Some valid songs/ads omit identity metadata; never infer identity
        # from genre, title, track ID, or an opaque station/track token.
        number = self.station_ids.get(station)
        accepted_sources = {station, source}
        if number is not None:
            accepted_sources.add("ST:" + number)
        envelope_source = result.get("source")
        info = envelope_source if isinstance(envelope_source, dict) else {}
        row = row if isinstance(row, dict) else {}
        for fields in (result, info, row):
            reported = fields.get("stationId")
            if type(reported) in (str, int) and number is not None:
                text = str(reported)
                if re.fullmatch(r"[0-9]{1,32}", text) and int(text) != int(number):
                    raise PandoraError("Pandora returned an item from a different station.")
            reported = fields.get("sourceId")
            if isinstance(reported, str) and STATION_ID.fullmatch(reported) and reported not in accepted_sources:
                raise PandoraError("Pandora returned an item from a different station.")
        for reported in (envelope_source, info.get("pandoraId")):
            if isinstance(reported, str) and STATION_ID.fullmatch(reported) and reported not in accepted_sources:
                raise PandoraError("Pandora returned an item from a different station.")

    def _source_id(self, station):
        # The collection may have only a numeric station ID. Preserve any
        # explicit Pandora source subtype, otherwise use the known fallback.
        return station if station.count(":") >= 2 else "ST:0:" + self.station_ids[station]

    def _fragment(self, station, start):
        if station not in self.station_ids:
            raise PandoraError("Choose a station from your Pandora library.")
        result = self._station_audio(self._FRAGMENT, {
            "stationId": self.station_ids[station], "isStationStart": start,
            "fragmentRequestReason": "Normal", "audioFormat": "aacplus",
            "startingAtTrackId": None, "onDemandArtistMessageArtistUidHex": None,
            "onDemandArtistMessageIdHex": None,
        })
        self._verify_station(station, self._source_id(station), result)
        rows = result.get("tracks")
        if not isinstance(rows, list) or not 0 < len(rows) <= 100:
            raise PandoraError("Pandora did not return any playable audio for this station.")
        return deque(rows)

    def _advance(self, station, *, start=False):
        # Preserve the current queue if changing stations fails. Never filter out
        # or silently skip unknown items in a playlist.
        queue = self._fragment(station, start) if start or not self.queue else self.queue
        self._verify_station(station, self._source_id(station), {}, queue[0])
        item = _track(station, self.index + 1, queue[0])
        self.index = item.index
        self.current = queue.popleft()
        self.playback_source = ""
        self.queue = queue
        self.started = False
        return item

    def _current_playback(self, source):
        return self._station_audio("/v1/playback/current", {
            "sourceId": source, "deviceUuid": self._device, "includeItem": True, "includeSource": True,
        })

    def _accept_playback(self, station, source, result, *, advancing=False):
        # A mutation may return only an acknowledgement. Read the current
        # server position once. Repeating the skip could consume two songs.
        if result.get("item") is None:
            result = self._current_playback(source)
        row = result.get("item")
        if not isinstance(row, dict):
            raise PandoraError("Pandora did not return a playable item.")
        self._verify_station(station, source, result, row)
        item = _playback_item(station, self.index + 1, row)
        if advancing and row["index"] == self.current["index"] and (
                row.get("trackToken") == self.current.get("trackToken")
                or row.get("pandoraId") and row.get("pandoraId") == self.current.get("pandoraId")):
            raise PandoraError("Pandora still reports the same song. No track change was confirmed.")
        self.index = item.index
        self.current = row
        self.playback_source = source
        self.started = False
        self.queue.clear()
        return item

    def _playback_fields(self, milliseconds):
        return {"sourceId": self.playback_source, "deviceUuid": self._device,
                "index": self.current["index"], "elapsedTime": max(0, int(milliseconds // 1000))}

    def _playback_event(self, event, item, milliseconds):
        fields = self._playback_fields(milliseconds)
        if event == "started":
            self.request("/v1/event/started", fields)
            self.started = True
        elif event == "paused":
            self.request("/v1/action/pause", {**fields, "pandoraId": self.current.get("pandoraId"), "sync": False})
        elif event in ("skip", "ended"):
            fields.update(includeItem=True, includeSource=True)
            if event == "skip":
                if not item.can_skip or item.kind != "TrackItem":
                    raise PandoraError("Pandora does not allow skipping this item.")
                fields["checkOnly"] = False
                result = self.request("/v1/action/skip", fields)
            else:
                fields["reason"] = "NORMAL"
                result = self.request("/v1/event/ended", fields)
            return self._accept_playback(item.source, self.playback_source, result, advancing=True)
        return None

    def select(self, station, *, create=False):
        if create:
            station, _ = self.create_station(station)
        if station not in self.station_ids:
            raise PandoraError("Choose a station from your Pandora library.")
        source = self._source_id(station)
        try:
            result = self._station_audio(self._SOURCE, {
                "sourceId": source, "deviceUuid": self._device, "index": 0,
                "includeItem": True, "includeSource": True,
            })
        except SourceUnavailable:
            # Older deployments only offer fragments. Never change playback
            # protocols in response to a denied action or a skip limit.
            return self._advance(station, start=True)
        return self._accept_playback(station, source, result)

    def recover_end(self, item, milliseconds):
        # If the response was lost after the server advanced, take that item
        # instead of submitting a second end event against the new song.
        if self.playback_source:
            result = self._current_playback(self.playback_source)
            row = result.get("item")
            if not isinstance(row, dict) or "index" not in row:
                raise PandoraError("Pandora did not confirm the current track.")
            self._verify_station(item.source, self.playback_source, result, row)
            if (row["index"] != self.current["index"] or
                    any(row.get(key) and row[key] != self.current.get(key)
                        for key in ("sourceId", "trackToken", "pandoraId"))):
                return self._accept_playback(item.source, self.playback_source, result, advancing=True)
        return self.event("ended", item, milliseconds)

    def event(self, event, item, milliseconds):
        if item.index != self.index:
            raise PandoraError("This track is no longer current.")
        if self.playback_source:
            return self._playback_event(event, item, milliseconds)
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
            if url and (event != "ended" or self.receipted_index != item.index):
                self.receipt(media_url(url))
                if event == "ended":
                    self.receipted_index = item.index
            return self._advance(item.source)
        return None

    def _feedback(self, endpoint, payload):
        result = self.request(endpoint, payload)
        if any(field in result and not _enabled(result[field]) for field in ("success", "allowed")):
            raise PandoraError("Pandora declined this song feedback.")
        return result

    def snooze(self, item, milliseconds):
        if item.index != self.index or not item.can_snooze or item.kind != "TrackItem":
            raise PandoraError("Pandora does not allow snoozing this item.")
        if self.playback_source:
            return self._feedback("/v1/action/snooze", {
                **self._playback_fields(milliseconds), "trackToken": item.track_token,
            })
        return self._feedback("/v3/station/addTiredSong", {"trackToken": {"value": item.track_token}})

    def after_snooze(self, item, milliseconds, result):
        # The playback service advances on snooze. A second skip would lose a song.
        if self.playback_source:
            return self._accept_playback(item.source, self.playback_source, result, advancing=True)
        if item.can_skip:
            return self.event("skip", item, milliseconds)
        return None

    def _rating_for_current_playback_item(self, item, result):
        row = result.get("item")
        if (not isinstance(row, dict) or type(row.get("index")) is not int
                or row["index"] != self.current.get("index")):
            return None
        # An index alone can be reused. Require a matching original identifier
        # and reject any contradictory identifier supplied for the same index.
        identifiers = ("trackToken", "pandoraId")
        supplied = [field for field in identifiers if row.get(field)]
        if not supplied or any(row[field] != self.current.get(field) for field in supplied):
            return None
        try:
            self._verify_station(item.source, self.playback_source, result, row)
        except PandoraError:
            return None
        return _reported_rating(row, playback=True)

    def rate(self, item, rating, milliseconds):
        if item.index != self.index or not item.can_rate or rating not in ("UP", "DOWN", ""):
            raise PandoraError("Pandora does not allow feedback on this item.")
        if self.playback_source:
            action = {"UP": "thumbUp", "DOWN": "thumbDown", "": "removeThumb"}[rating]
            result = self._feedback("/v1/action/" + action, {
                **self._playback_fields(milliseconds), "pandoraId": self.current["pandoraId"],
                "trackToken": item.track_token, "deviceProperties": {},
            })
            # A dislike can advance playback with only an acknowledgement.
            # Ask for the current item once, never issue a second skip.
            if rating == "DOWN" and result.get("item") is None:
                try:
                    result = self._current_playback(self.playback_source)
                except ConnectionUnavailable:
                    # The rating was accepted before the read failed.
                    return replace(item, rating=rating)
            row = result.get("item")
            if isinstance(row, dict) and type(row.get("index")) is int and row["index"] != self.current["index"]:
                return self._accept_playback(item.source, self.playback_source, result, advancing=True)
            confirmed_rating = self._rating_for_current_playback_item(item, result)
            if rating == "UP" and confirmed_rating is None:
                # A 2xx acknowledgement may omit the updated item. Read it
                # once, never resubmit a rating or follow a different song.
                try:
                    current = self._current_playback(self.playback_source)
                except PandoraError:
                    pass  # The original write was accepted; future items carry their own rating.
                else:
                    confirmed_rating = self._rating_for_current_playback_item(item, current)
            return replace(item, rating=rating if confirmed_rating is None else confirmed_rating)
        if rating:
            result = self._feedback("/v1/station/addFeedback",
                                    {"trackToken": item.track_token, "isPositive": rating == "UP"})
            self.current["feedbackId"] = result.get("feedbackId")
            if rating == "DOWN" and item.can_skip:
                return self.event("skip", item, milliseconds)
        else:
            feedback_id = str(self.current.get("feedbackId", ""))
            if not re.fullmatch(r"[0-9]{1,32}", feedback_id):
                raise PandoraError("Pandora did not supply an ID to remove this rating.")
            self._feedback("/v1/station/deleteFeedback", {"feedbackId": feedback_id})
            self.current.pop("feedbackId", None)
        return replace(item, rating=rating)
