"""Personal desktop library; the live backend never sends its contents to Pandora."""
from dataclasses import replace
from contextlib import suppress
from io import BufferedReader, FileIO
import json
import os
from pathlib import Path
import re
import tempfile
from urllib.parse import urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener, url2pathname
from uuid import uuid4

from tinytag import TinyTag, TinyTagException

from native_pandora import Item, PandoraError

PREFIX = "ST:personal:"
FAVORITES = PREFIX + "favorites"
LOOSE = PREFIX + "picked"
AUDIO = frozenset(".aac .aif .aiff .alac .amr .flac .m4a .mp3 .oga .ogg .opus .wav .wma".split())
LISTS = frozenset((".m3u", ".m3u8"))
MAX_TRACKS = 10000
MAX_INPUTS = 1024
MAX_BYTES = 128 * 1024 * 1024


class _TagReader(BufferedReader):
    """Allow seeks past media and cover art, but bound work on malformed headers."""
    remaining = 1024 * 1024
    reads = 4096

    def read(self, size=-1):
        if size < 0 or size > self.remaining or not self.reads:
            raise OSError("Tag scan limit reached")
        self.reads -= 1
        data = super().read(size)
        self.remaining -= len(data)
        return data


def local_credits(path):
    """Read text only, on the catalog worker. Unsupported files keep their filename."""
    try:
        with _TagReader(FileIO(path, "r")) as stream:
            tags = TinyTag.get(filename=path, file_obj=stream, duration=False, image=False)
    except (OSError, ValueError, TinyTagException):
        return ""
    credits = []
    for field in (tags.title, tags.artist, tags.albumartist, tags.album):
        text = " ".join((field or "").split())[:160]
        if text and text not in credits and "://" not in text and not os.path.isabs(text):
            credits.append(text)
    return " · ".join(credits)


def validated_https(address):
    try:
        u = urlsplit(address)
        if (len(address) > 4096 or any(ord(c) <= 32 for c in address)
                or u.scheme != "https" or not u.hostname or u.username is not None
                or u.password is not None or u.fragment or u.port == 0):
            raise ValueError
    except (TypeError, ValueError):
        raise PandoraError("Enter an HTTPS audio or playlist address without embedded credentials.") from None
    return u


def media_suffix(address):
    return Path(validated_https(address).path).suffix.lower()


class PersonalRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if validated_https(newurl).netloc != validated_https(req.full_url).netloc:
            raise PandoraError("Network music must stay on its configured HTTPS server.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def open_https(address, *, headers=None):
    validated_https(address)
    return build_opener(PersonalRedirect()).open(Request(address, headers=headers or {}), timeout=7)


def network_music(address, control):
    if media_suffix(address) not in AUDIO:
        raise PandoraError("The HTTPS source must link directly to an audio file.")
    with open_https(address) as response:
        data = bytearray()
        while not control.cancelled:
            packet = response.read(128 * 1024)
            if not packet:
                if response.length:
                    raise PandoraError("The source ended before the complete track arrived.")
                return bytes(data)
            data.extend(packet)
            if len(data) > MAX_BYTES:
                raise PandoraError("Track exceeds the 128 MiB network playback limit.")
    return b""


def parse_playlist(base, text):
    server = validated_https(base).netloc
    if any(line.strip().startswith("#EXT-X-") for line in text.splitlines()):
        raise PandoraError("HLS streams are not a music-file playlist.")
    tracks, seen = [], set()
    for raw in text.lstrip("\ufeff").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        address = urljoin(base, line)
        try:
            if validated_https(address).netloc != server or media_suffix(address) not in AUDIO:
                continue
        except PandoraError:
            continue
        if address not in seen:
            seen.add(address)
            tracks.append(address)
        if len(tracks) >= MAX_TRACKS:
            break
    return tracks


def network_playlist(address):
    suffix = media_suffix(address)
    if suffix in AUDIO:
        return [address]
    if suffix not in LISTS:
        raise PandoraError("Use a direct audio link or a standard HTTPS M3U playlist.")
    with open_https(address) as response:
        data = response.read(1024 * 1024 + 1)
    if len(data) > 1024 * 1024:
        raise PandoraError("This playlist exceeds the 1 MiB size limit.")
    try:
        return parse_playlist(address, data.decode("utf-8-sig"))
    except UnicodeError:
        raise PandoraError("The M3U playlist must be UTF-8.") from None


def chosen_path(location):
    u = urlsplit(str(location))
    if u.scheme != "file" or u.username is not None or u.password is not None or u.query or u.fragment:
        raise PandoraError("Choose the source using your system file picker.")
    # A user explicitly selecting a Windows network share can access it like a file.
    if os.name == "nt":
        raw = ("//" + u.netloc if u.netloc and u.netloc != "localhost" else "") + u.path
    else:
        if u.netloc not in ("", "localhost"):
            raise PandoraError("This computer's file picker did not grant a local file path.")
        raw = u.path
    path = Path(url2pathname(raw))
    if not path.is_absolute():
        raise PandoraError("Choose an absolute folder or audio path.")
    return path


def local_audio(path):
    return path.suffix.lower() in AUDIO and path.is_file()


def folder_music(folder, *, current=lambda: True):
    root = Path(folder)
    if not root.is_dir():
        raise PandoraError("This music folder is missing. Reconnect the drive or add it again.")
    songs = []
    walked = 0
    def scan_error(error):
        if walked == 0:
            raise PandoraError("This music folder cannot be read.") from None
    for directory, folders, files in os.walk(root, onerror=scan_error, followlinks=False):
        if not current():
            return []
        walked += 1
        here = Path(directory)
        if len(here.relative_to(root).parts) >= 16:
            folders.clear()
        folders.sort(key=str.casefold)
        for file in sorted(files, key=str.casefold):
            if not current():
                return []
            path = here / file
            if path.suffix.lower() in AUDIO and not path.is_symlink() and path.is_file():
                songs.append(str(path))
            if len(songs) >= MAX_TRACKS:
                return songs
        if walked >= 1500:
            break
    return songs


class PersonalLibrary:
    """Qt selects explicitly authorized local paths; this runs on the bridge thread."""
    session = object()
    session_notice = ""
    station_images = {}
    restore_retryable = False
    saved_session = True

    def __init__(self, path):
        self.path = path
        self.problem = False
        self.data = {"active": False, "groups": {}, "picked": [], "favorites": []}
        try:
            with path.open(encoding="utf-8") as source:
                raw = source.read(2 * 1024 * 1024 + 1)
            saved = json.loads(raw)
            if (isinstance(saved, dict) and isinstance(saved.get("groups"), dict)
                    and isinstance(saved.get("picked"), list) and isinstance(saved.get("favorites"), list)
                    and len(raw) <= 2 * 1024 * 1024):
                self.data.update(saved)
                # Isolate broken entries so one bad record cannot block healthy sources.
                self.data["groups"] = {
                    key: row for key, row in saved["groups"].items()
                    if isinstance(row, dict) and row.get("kind") in ("folder", "https")
                    and all(isinstance(row.get(k), str) and row[k] for k in ("source", "name"))
                }
                for field in ("picked", "favorites"):
                    self.data[field] = [u for u in saved[field] if isinstance(u, str) and u]
            else:
                raise ValueError
        except FileNotFoundError:
            pass
        except (OSError, ValueError, RecursionError):
            self.problem = True
        self.queue = []
        self.cursor = -1
        self.sequence = 0

    @property
    def active(self):
        return self.data.get("active") is True and not self.problem

    def transact(self, data):
        if self.problem:
            raise PandoraError("The personal library could not be read, so it was not replaced.")
        raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
        if len(raw) > 2 * 1024 * 1024:
            raise PandoraError("The personal library exceeds its saved-size limit.")
        fd, tmp = tempfile.mkstemp(prefix=".music-sources-", dir=self.path.parent)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(raw)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, self.path)
        finally:
            with suppress(FileNotFoundError):
                os.unlink(tmp)
        self.data = data

    def set_active(self, active):
        self.transact({**self.data, "active": active})

    def stations(self):
        rows = {}
        if self.data["favorites"]:
            rows[FAVORITES] = "Music Favorites"
        if self.data["picked"]:
            rows[LOOSE] = "Picked songs"
        rows.update((id, group["name"]) for id, group in self.data["groups"].items()
                    if isinstance(group, dict) and isinstance(group.get("name"), str))
        return rows

    def add(self, value):
        station, catalog = self.prepare_add(value)
        self.transact(catalog)
        return station

    def prepare_add(self, value):
        """Validate a source on a worker, leaving the live catalog untouched."""
        if not isinstance(value, dict):
            raise PandoraError("Choose a music source.")
        kind, locations = value.get("kind"), value.get("locations")
        if not isinstance(locations, list) or not 1 <= len(locations) <= MAX_INPUTS:
            raise PandoraError("Choose up to 1,024 tracks at a time.")
        catalog = {**self.data, "active": True}
        if kind == "files":
            songs = [str(p) for a in locations if local_audio(p := chosen_path(a))]
            if not songs:
                raise PandoraError("No supported audio files were selected.")
            catalog["picked"] = list(dict.fromkeys(self.data["picked"] + songs))
            return LOOSE, catalog
        if len(locations) != 1:
            raise PandoraError("Choose one folder or playlist at a time.")
        if kind == "folder":
            folder = chosen_path(locations[0])
            if not folder.is_dir():
                raise PandoraError("This folder is unavailable.")
            source, name = str(folder), folder.name or folder.anchor
        elif kind == "https":
            source = str(locations[0]).strip()
            tracks = network_playlist(source)
            if not tracks:
                raise PandoraError("No supported same-server HTTPS tracks were found.")
            if media_suffix(source) in AUDIO:
                with open_https(source, headers={"Range": "bytes=0-0"}):
                    pass
            name = Path(validated_https(source).path).stem or "Network music"
        else:
            raise PandoraError("Choose a folder, audio files, or a trusted HTTPS source.")
        id = next((k for k, v in self.data["groups"].items() if v.get("source") == source
                   and v.get("kind") == kind), PREFIX + uuid4().hex)
        catalog["groups"] = {**self.data["groups"], id: {"kind": kind, "source": source, "name": name}}
        return id, catalog

    def edit_station(self, key, action, name):
        catalog = {**self.data, "groups": dict(self.data["groups"])}
        if key == FAVORITES and action == "remove":
            catalog["favorites"] = []
        elif key == LOOSE and action == "remove":
            catalog["picked"] = []
        elif key not in catalog["groups"]:
            raise PandoraError("This built-in music list cannot be renamed.")
        elif action == "remove":
            catalog["groups"].pop(key)
        elif action == "rename" and isinstance(name, str) and 0 < len(name.strip()) <= 100:
            catalog["groups"][key] = {**catalog["groups"][key], "name": name.strip()}
        else:
            raise PandoraError("Enter a valid playlist name.")
        self.transact(catalog)
        return self.stations()

    def search_factories(self, query):
        q = query.strip().casefold()
        return {key: name for key, name in self.stations().items() if q in name.casefold()}

    def select(self, station, create=False):
        return self.begin(station, self.resolve(station))

    def resolve(self, station):
        """Read sources without modifying the active queue or cursor."""
        if station == LOOSE or station == FAVORITES:
            key = "picked" if station == LOOSE else "favorites"
            tracks = [u for u in self.data[key] if isinstance(u,str)
                      and (u.startswith("https://") or local_audio(Path(u)))]
        else:
            group = self.data["groups"].get(station)
            if not group:
                raise PandoraError("Choose a folder or playlist in your Personal Library.")
            tracks = folder_music(group["source"], current=getattr(self, "scan_current", lambda: True)) if group["kind"] == "folder" else network_playlist(group["source"])
        if not tracks:
            raise PandoraError("This source has no reachable audio tracks.")
        return tracks

    def local_index(self, known, current):
        """Index only user-selected local sources, with no network or decoder activity."""
        locations, rows, seen = [], [], set()
        skipped = 0
        for station, source in self.stations().items():
            if not current():
                return [], [], 0
            group = self.data["groups"].get(station, {})
            try:
                if station in (LOOSE, FAVORITES):
                    tracks = [track for track in self.resolve(station) if not track.startswith("https://")]
                elif group.get("kind") == "folder":
                    tracks = folder_music(group["source"], current=current)
                else:
                    continue
            except (OSError, PandoraError, ValueError, KeyError):
                skipped += 1
                continue
            for path, row in zip(tracks, self.describe(station, tracks)):
                if not current():
                    return [], [], 0
                if path in seen:
                    continue
                seen.add(path)
                credits = local_credits(path) or known.get(path, "")
                label = row["label"]
                if credits and credits != label:
                    label = credits + "\n" + label
                rows.append({"index": len(rows), "label": label + "\n" + source})
                locations.append((station, path))
                if len(rows) == MAX_TRACKS:
                    return locations, rows, skipped
        return locations, rows, skipped

    def describe(self, station, tracks):
        group = self.data["groups"].get(station, {})
        base = Path(group["source"]) if group.get("kind") == "folder" else None
        rows = []
        for index, location in enumerate(tracks):
            path = Path(urlsplit(location).path if location.startswith("https://") else location)
            # Never send absolute paths, hosts, queries or credentials into QML.
            folder = str(path.parent.relative_to(base)) if base else ""
            label = path.stem or "Audio"
            if folder and folder != ".":
                label += "\n" + folder
            rows.append({"index": index, "label": label})
        return rows

    def begin(self, station, tracks):
        self.queue = tracks
        self.cursor = 0
        return self.track(station)

    def track(self, station):
        location = self.queue[self.cursor]
        title = Path(urlsplit(location).path if location.startswith("https://") else location).stem
        self.sequence += 1
        return Item(station, self.sequence, location, title or "Audio", "PersonalMusic", "",
                    "", 0, self.cursor+1 < len(self.queue), can_rate=True,
                    rating="UP" if location in self.data["favorites"] else "")

    def event(self, name, item, position):
        if name not in ("skip", "ended") or self.cursor + 1 >= len(self.queue):
            return None
        self.cursor += 1
        return self.track(item.source)

    def rate(self, item, rating, position):
        songs = list(self.data["favorites"])
        if rating == "UP" and item.url not in songs:
            songs.append(item.url)
        elif rating != "UP" and item.url in songs:
            songs.remove(item.url)
        self.transact({**self.data, "favorites": songs})
        return replace(item, rating="UP" if rating == "UP" else "")
