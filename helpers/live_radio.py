"""Search the bundled radio directory and store only station IDs and local names."""

from contextlib import suppress
from functools import cached_property, lru_cache
from hashlib import sha256
from heapq import nsmallest
from itertools import islice
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import unicodedata
from urllib.parse import parse_qsl, urlsplit

from native_pandora import PandoraError, allowed_host
from pins_store import locked


CATALOG = Path(__file__).with_name("assets") / "radio_stations.json"
if not CATALOG.is_file():
    CATALOG = Path(__file__).with_name("radio_stations.json")
STATION = re.compile(r"FM:[A-Za-z0-9][A-Za-z0-9_-]{0,60}")
PUBLIC_STREAM = re.compile(
    r"https://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+"
    r"(?!localhost\b|local\b)[a-z]{2,63}(?::443)?(?:/[^\s#\\]*)?", re.ASCII | re.I)
MAX_LIBRARY = 1024 * 1024
DECIMAL = re.compile(r"(?<=\d)[.,](?=\d)")
WORDS = re.compile(r"[^\W_]+")

# Raster assets on reviewed station and image CDN routes. No open proxies,
# website favicon services, query parameters or arbitrary catalog hosts.
LOGO_ROUTES = {
    "is1-ssl.mzstatic.com": "/image/thumb/Purple",
    "townsquare.media": "/site/",
    "somafm.com": "/img3/",
    "api.somafm.com": "/logos/512/",
    "www.wvkr.org": "/wp-content/uploads/new-wvkr-logo",
    "wkze.com": "/wp-content/uploads/2023/05/KZE_Logo-clean-",
    "static.wixstatic.com": "/media/",
    "images.squarespace-cdn.com": "/content/v1/",
    "image.live365.com": "/download/",
    "media.live365.com": "/download/",
    "dehayf5mhw1h7.cloudfront.net": "/wp-content/uploads/",
    "cdnrf.securenetsystems.net": "/file_radio/stations_large/",
    "radiostationusa.fm": "/assets/image/radio/",
    "cdn.onlineradiobox.com": "/img/l/",
    "upload.wikimedia.org": "/wikipedia/",
    "cdn-profiles.tunein.com": "/s",
    "cdn-radiotime-logos.tunein.com": "/s",
    "media-cdn.socastsrm.com": "/wordpress/wp-content/",
    "dashradio-files.s3.amazonaws.com": "/development/icon_logos/",
    "mmo.aiircdn.com": "/",
    "images.radio.co": "/station_logos/",
    "img.apmcdn.org": "/",
    "media.ruralradio.co": "/nrr/uploads/",
    "cdn.bonneville.cloud": "/i/",
    "wsmradio.com": "/wp-content/uploads/",
    "static2.mytuner.mobi": "/media/tvos_radios/",
    "media.wnyc.org": "/i/",
    "www.wbez.org": "/apple-touch-icon.png",
    "www.kcrw.com": "/++theme++kcrw.theme/icons/",
    "www.radio.net": "/",
}
LOGO_PATH = re.compile(r"/(?:[A-Za-z0-9./_~+,()-]|%(?:20|28|29|2[Dd]))+\.(?:png|jpe?g|webp)", re.I | re.ASCII)
IHEART_LOGO = re.compile(r"/v3/(?:catalog/live/[0-9]{1,9}|re/(?:assets\.brands|assets\.streams|new_assets)/[0-9a-f-]{24,36})")


def allowed_logo(url):
    """URL eligibility for both catalog entries and each redirected request."""
    if not isinstance(url, str) or len(url) > 1024 or not url.startswith("https://"):
        return False
    if not url.isascii() or not url.isprintable() or any(c in url for c in " ?#@\\"):
        return False
    try:
        parts = urlsplit(url)
    except ValueError:
        return False
    host, path = parts.hostname, parts.path
    if parts.netloc not in (host, f"{host}:443") or ".." in path or "//" in path:
        return False
    if host == "i.iheart.com":
        return bool(IHEART_LOGO.fullmatch(path))
    prefix = LOGO_ROUTES.get(host)
    return bool(prefix and path.startswith(prefix) and LOGO_PATH.fullmatch(path)
                and not re.search(r"favicon|placeholder|default|no[-_]?image", path, re.I))


def allowed_logo_redirect(origin, url):
    """Allow only iHeart's transient same-host image hop, never a saved URL."""
    if (not isinstance(origin, str) or not isinstance(url, str) or len(url) > 1024
            or not re.fullmatch(r"https://i\.iheart\.com/v3/catalog/live/[0-9]{1,9}", origin)
            or not re.fullmatch(r"https://i\.iheart\.com/v3/surl/[A-Za-z0-9_-]{32,256}\?[A-Za-z0-9%&=_-]+", url)):
        return False
    fields = parse_qsl(urlsplit(url).query, keep_blank_values=True)
    params = dict(fields)
    if len(params) != len(fields):
        return False
    if set(params) == {"sn", "surrogate", "ops", "cacheable"}:
        if params.pop("ops") != "ratio(1,1),scale(498,0)" or params.pop("cacheable") != "true":
            return False
    return set(params) == {"sn", "surrogate"} and all(
        re.fullmatch(r"[A-Za-z0-9_-]{16,512}={0,2}", value) for value in params.values())


def _normalize(text):
    # Keep frequencies together: 101.5, 101,5 and 1015 match the same station.
    text = text.casefold()
    if not text.isascii():
        text = "".join(c for c in unicodedata.normalize("NFKD", text) if not unicodedata.combining(c))
    if "." in text or "," in text:
        text = DECIMAL.sub("", text)
    return " ".join(WORDS.findall(text))


class _Directory(dict):
    @cached_property
    def search_terms(self):
        # Restoring saved rows doesn't need the full-text index.
        terms = []
        for path, (name, location, _, keywords, _, details) in self.items():
            label = _normalize(name)
            place = _normalize(location)
            # Radio Browser IDs contain random digit sequences that would
            # otherwise show up as false positives on frequency searches.
            call = "" if path.startswith("FM:rb-") else _normalize(path[3:])
            call = details.get("callSign", call).casefold()
            dial = _normalize(details.get("frequency", ""))
            text = f" {label} {call} {dial} {place} {_normalize(keywords)} "
            terms.append((path, label, call, dial, place, text, details.get("scope", "live")))
        return terms


@lru_cache(maxsize=2)
def _index(file, version, selected=None):
    # The same packaged catalog serves all listeners. Never put a saved name
    # or other listener-specific value in this index.
    if file is None:
        # Chaquopy ships this sibling inside app.imy. Its loader exposes
        # package data directly without unpacking a writable catalog.
        from pkgutil import get_data
        raw = get_data(__name__, "radio_stations.json")
        if raw is None:
            raise ValueError
    else:
        raw = file.read_bytes()
    # The packaged directory is one compact object per line, ID first.
    # Restore only the saved public records. Full search and other JSON
    # layouts still use the ordinary parser. Both paths validate identically.
    if selected and raw.startswith(b'[\n{"id":"'):
        ids = {b'{"id":"' + path[3:].encode("ascii") + b'"' for path in selected}
        rows = [json.loads(line.rstrip(b",")) for line in raw.splitlines()
                if line.partition(b",")[0] in ids]
    else:
        rows = json.loads(raw)
    if not isinstance(rows, list):
        raise ValueError
    stations = _Directory()
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("id"), str):
            continue
        path = "FM:" + row["id"]
        name, location, keywords = row.get("name"), row.get("location"), row.get("keywords", "")
        url = row.get("url")
        if (not STATION.fullmatch(path) or not isinstance(url, str) or len(url) > 8192
                or not url.isascii() or not url.isprintable() or not PUBLIC_STREAM.fullmatch(url)
                or not all(isinstance(v, str) and v.strip() and v.isprintable() for v in (name, location))
                or not isinstance(keywords, str)):
            continue
        if path in stations:
            raise ValueError  # An ID must never point to two different streams.
        logo = row.get("logo")
        # Only these public presentation fields may reach station tiles.
        details = {}
        if row.get("scope") in ("local", "national", "live"):
            details["scope"] = row["scope"]
        for key in ("callSign", "frequency"):
            value = row.get(key)
            if isinstance(value, str) and 0 < len(value) <= 20 and value.isprintable():
                details[key] = value
        stations[path] = name, location, url, keywords, logo if allowed_logo(logo) else "", details
    return stations


def radio_library(directory, client):
    """Only a validated listener session may open that listener's local collection."""
    device = getattr(client, "_device", None)
    if not client.session or not isinstance(device, str) or not device:
        return None, ""
    directory = Path(directory)
    key = sha256(("radio-device:" + device).encode()).hexdigest()
    owner = getattr(client, "library_owner", None)
    # Token-only sessions can restore without an email. The random device
    # ID changes on fresh login, so another listener cannot inherit the link.
    link = directory / "radio-account"
    with suppress(OSError, UnicodeError):
        if owner and client.saved_session and not client.keep_signed_in:
            directory.mkdir(mode=0o700, parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=directory, delete=False) as output:
                temporary = Path(output.name)
                output.write((key + " " + owner).encode("ascii"))
            try:
                temporary.replace(link)
            finally:
                temporary.unlink(missing_ok=True)
        elif not owner and link.is_file():
            stored, _, previous = link.read_text(encoding="ascii").partition(" ")
            if stored == key and re.fullmatch("[a-f0-9]{64}", previous):
                owner = previous
    scope = sha256(("radio-pins:" + (owner or key)).encode()).hexdigest()[:24]
    return LiveRadio(directory, owner or key), scope


class LiveRadio:
    def __init__(self, directory, account, catalog=None):
        if not isinstance(account, str) or not account.strip():
            raise PandoraError("Sign in before saving live radio stations.")
        self._owner = sha256(b"live-radio-v1\0" + account.encode()).hexdigest()
        self._file = Path(directory) / "live-radio" / (self._owner + ".json")
        self._catalog = Path(catalog) if catalog is not None else CATALOG
        self._restored = frozenset()

    def _directory(self, selected=None):
        try:
            if self._catalog == CATALOG and not self._catalog.is_file():
                return _index(None, None, selected)
            info = self._catalog.stat()
            return _index(self._catalog, (info.st_ino, info.st_mtime_ns, info.st_size), selected)
        except (OSError, ValueError, RecursionError):
            raise PandoraError("The live radio directory is unavailable.") from None

    @staticmethod
    def _row(path, entry, alias=""):
        row = dict(id=path, path=path, name=alias or entry[0], location=entry[1], live=True, **entry[5])
        if entry[4]:
            row["logo"] = entry[4]
        return row

    def _entry(self, path):
        return self._directory(self._restored if path in self._restored else None).get(path)

    def catalog_row(self, path):
        """Resolve one public station without reading or changing listener preferences."""
        entry = self._entry(path)
        if not entry:
            raise PandoraError("Choose a station from the live radio directory.")
        return self._row(path, entry)

    def logo(self, path):
        """Resolve a saved or prospective station without trusting a caller's URL."""
        if not isinstance(path, str) or not STATION.fullmatch(path):
            return ""
        try:
            entry = self._entry(path)
        except PandoraError:
            return ""
        return entry[4] if entry else ""

    def search(self, query, limit=30):
        if not isinstance(query, str) or type(limit) is not int or limit <= 0:
            return []
        index = self._directory()
        phrase = _normalize(query[:128])
        if not phrase:
            return [self._row(path, index[path]) for path in islice(index, limit)]
        # Local is a curated Hudson Valley group. A named city can also
        # identify its local results without asking for a device location.
        area = {"local": "local", "nationwide": "national", "national": "national"}
        words = phrase.split()
        scope = area.get(words[0])
        if scope and not phrase.startswith("national public"):
            words = [w for w in words[1:] if w not in ("stations", "radio", "station")]
            phrase = " ".join(words)
        else:
            scope = None
        # Broadcaster suffixes are optional in a call-sign search. Keep
        # "National Public Radio" and branded names intact for ranking.
        if len(words) > 1 and words[-1] in ("radio", "station", "fm", "am"):
            if re.fullmatch(r"[wk][a-z]{2,4}|[0-9]{2,4}", words[0]):
                words = [w for w in words if w not in ("radio", "station", "fm", "am")]
                phrase = " ".join(words)
        first, *others = sorted(words or [""], key=len, reverse=True)
        exact = f" {phrase} "

        def matches():
            for position, (path, label, call, dial, place, text, group) in enumerate(index.search_terms):
                if scope and group != scope:
                    continue
                if first not in text or (others and not all(word in text for word in others)):
                    continue
                # Exact call signs, station titles and dial numbers come
                # before matches on city or genre. Keep ties deterministic.
                if phrase and phrase in (call, path[3:].casefold(), label):
                    score = 0
                elif phrase and (exact in f" {dial} " or exact in f" {place} "
                                 and "," in index[path][1]):
                    score = 1
                elif phrase and (exact in f" {label} " or exact in f" {place} "):
                    score = 2
                elif all(" " + word in text for word in words):
                    score = 3
                else:
                    score = 4
                yield score, position, path

        result = []
        for _, _, path in nsmallest(limit, matches()):
            row = self._row(path, index[path])
            city, comma, _ = row["location"].partition(",")
            if (row.get("scope") == "live" and comma and len(city) >= 3
                    and f" {_normalize(city)} " in exact):
                row["scope"] = "local"
            result.append(row)
        return result

    def search_tiles(self, query, logos=None, *, limit=30):
        """Typing may reuse a cached station mark. Never fetch artwork here."""
        rows = self.search(query, limit=limit)
        for row in rows:
            logo = row.pop("logo", None)
            if logo and logos:
                path = logos.local(logo)
                if path:
                    row.update(thumbnail=row["path"], cachedThumbnail=path.as_uri())
        return rows

    def url(self, path):
        entry = self._entry(path) if isinstance(path, str) else None
        if not entry or not allowed_host(entry[2]):
            raise PandoraError("Choose a station from the live radio directory.")
        return entry[2]

    def _check_directory(self):
        info = self._file.parent.lstat()
        if not stat.S_ISDIR(info.st_mode) or (
                os.name == "posix" and (info.st_uid != os.getuid() or info.st_mode & 0o077)):
            raise OSError

    def _read(self):
        try:
            self._check_directory()
            info = self._file.lstat()
            if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_LIBRARY:
                raise ValueError
            data = json.loads(self._file.read_bytes())
        except FileNotFoundError:
            return {}
        if not isinstance(data, dict) or data.get("owner") != self._owner:
            raise ValueError
        saved = data.get("stations")
        if not isinstance(saved, dict) or any(
                not STATION.fullmatch(path) or not isinstance(alias, str)
                or len(alias) > 128 or not alias.isprintable() for path, alias in saved.items()):
            raise ValueError
        return saved

    def _saved(self):
        # A damaged radio file must not block sign-in or the Pandora library.
        # Writes always require a fresh, valid read under the file lock.
        try:
            return self._read()
        except (OSError, ValueError, RecursionError):
            return {}

    def stations(self, *, include_renamed=False):
        saved = self._saved()
        if not saved:
            return []
        if self._catalog == CATALOG:
            self._restored = frozenset(saved)
        index = self._directory(self._restored or None)
        rows = []
        for path, alias in saved.items():
            if path in index:
                row = self._row(path, index[path], alias)
                if include_renamed and alias:
                    row["renamed"] = True
                rows.append(row)
        return rows

    def get(self, path):
        if not isinstance(path, str):
            return None
        alias = self._saved().get(path)
        if alias is not None:
            entry = self._entry(path)
            if entry:
                return self._row(path, entry, alias)
        return None

    def _write(self, saved):
        raw = json.dumps(dict(owner=self._owner, stations=saved), ensure_ascii=False).encode()
        if len(raw) > MAX_LIBRARY:
            raise PandoraError("Remove a saved radio station before adding another.")
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(dir=self._file.parent, delete=False) as output:
                temporary = Path(output.name)
                output.write(raw)
                output.flush()
                os.fsync(output.fileno())
            os.replace(temporary, self._file)
        finally:
            if temporary:
                with suppress(OSError):
                    temporary.unlink()

    def _change(self, path, action, name=""):
        self.url(path)  # Only bundled IDs are eligible, never a caller-provided URL.
        try:
            self._file.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            self._check_directory()
            with locked(self._file):
                saved = self._read()
                if action == "save":
                    if path in saved:
                        return saved[path]
                    saved[path] = ""
                elif path not in saved:
                    raise PandoraError("Choose a saved live radio station.")
                elif action == "remove":
                    del saved[path]
                else:
                    saved[path] = name
                self._write(saved)
                return saved.get(path)
        except (OSError, ValueError, RecursionError):
            raise PandoraError("Couldn’t update saved radio stations on this device.") from None

    def save(self, path):
        alias = self._change(path, "save")
        return self._row(path, self._directory()[path], alias)

    def edit_station(self, path, action, name="", *, include_renamed=False):
        if action == "rename" and isinstance(name, str):
            name = name.strip()
            if not name or len(name) > 128 or not name.isprintable():
                raise PandoraError("Enter a station name of 1 to 128 printable characters.")
        elif action != "remove" or name != "":
            raise PandoraError("Invalid live radio station change.")
        self._change(path, action, name)
        return self.stations(include_renamed=include_renamed)
