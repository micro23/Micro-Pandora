"""Rebuild the offline U.S. radio catalog from a local Radio Browser JSON snapshot.

Radio Browser publishes its directory metadata in the public domain:
https://www.radio-browser.info/
Snapshot endpoint (metadata only):
https://de1.api.radio-browser.info/json/stations/search?countrycode=US&hidebroken=true&order=clickcount&reverse=true&limit=30000

Run python3 scripts/build-radio-directory.py /path/to/stations.json
The generator does not contact stations or download audio.
"""

import argparse
from collections import Counter
from html import unescape
import json
from pathlib import Path
import re
import sys
from urllib.parse import parse_qsl, urlsplit
from uuid import UUID


ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "helpers"), str(ROOT / "portable/runtime")]
from live_radio import allowed_logo

OUTPUT = ROOT / "helpers/radio_stations.json"

# Keep these stable IDs and the first two Hudson Valley presets across refreshes.
# KEXP and New York Public Radio publish their player URLs at:
# https://kexp.org/streaming-urls/ and https://wnyc.org/audio-other-formats
FEATURED = [
    ("wpdh", "101.5 WPDH", "Poughkeepsie, NY", "Classic Rock Hudson Valley New York FM",
     "https://live.amperwave.net/manifest/townsquare-wpdhfmaac-hlsc3.m3u8"),
    ("wrrv", "92.7 / 96.9 WRRV", "Hudson Valley, NY", "Poughkeepsie Middletown New York Alternative Rock WRRB FM",
     "https://live.amperwave.net/manifest/townsquare-wrrvfmaac-hlsc3.m3u8"),
    ("npr", "NPR 24 Hour Program Stream", "United States", "National Public Radio news talk",
     "https://npr-ice.streamguys1.com/live.mp3"),
    ("wnyc", "93.9 WNYC", "New York, NY", "New York City NPR public radio news talk FM",
     "https://fm939.wnyc.org/wnycfm"),
    ("kexp", "90.3 KEXP", "Seattle, WA", "Washington alternative indie rock electronic public radio FM",
     "https://kexp.streamguys1.com/kexp160.aac"),
    ("kqed", "88.5 KQED", "San Francisco, CA", "California Bay Area NPR public radio news talk FM",
     "https://hls.kqed.org/hls/kqed_app/playlist.m3u8"),
    ("kiis", "102.7 KIIS-FM", "Los Angeles, CA", "California iHeartRadio pop top 40 hits",
     "https://stream.revma.ihrhls.com/zc185/hls.m3u8"),
    ("kcrw", "89.9 KCRW", "Santa Monica, CA", "California Los Angeles NPR public radio eclectic music FM",
     "https://streams.kcrw.com/kcrw_aac"),
    ("wbez", "91.5 WBEZ", "Chicago, IL", "Illinois NPR public radio news talk FM",
     "https://stream.wbez.org/wbez64-web.aac"),
    ("wbur", "90.9 WBUR", "Boston, MA", "Massachusetts NPR public radio news talk FM",
     "https://fm909.wbur.org/wbur_www"),
    ("wqxr", "105.9 WQXR", "New York, NY", "New York City classical public radio FM",
     "https://stream.wqxr.org/wqxr"),
    ("whud", "100.7 WHUD", "Hudson Valley, NY", "New York Westchester adult contemporary FM",
     "https://ais-sa1.streamon.fm/7833_128k.aac"),
    ("wspk", "K104.7 WSPK", "Hudson Valley, NY", "New York Poughkeepsie K104 pop hits top 40 FM",
     "https://ais-sa1.streamon.fm/7835_128k.aac"),
    ("wdst", "Radio Woodstock 100.1 WDST", "Woodstock, NY", "New York Hudson Valley iHeartRadio alternative rock FM",
     "https://stream.revma.ihrhls.com/zc7332/hls.m3u8"),
    ("wrnq", "Q92 WRNQ 92.1", "Poughkeepsie, NY", "New York Hudson Valley iHeartRadio hits adult contemporary FM",
     "https://stream.revma.ihrhls.com/zc1489/hls.m3u8"),
    ("wrwd", "Country 107.3 WRWD", "Hudson Valley, NY", "New York Poughkeepsie iHeartRadio FM",
     "https://stream.revma.ihrhls.com/zc1497"),
    ("z93", "Z93 Hudson Valley", "Hudson Valley, NY", "New York Poughkeepsie iHeartRadio FM",
     "https://stream.revma.ihrhls.com/zc1493/hls.m3u8"),
    ("kut", "90.5 KUT", "Austin, TX", "Texas NPR public radio news talk FM",
     "https://streams.kut.org/4426_128.mp3"),
    ("kutx", "98.9 KUTX", "Austin, TX", "Texas public radio indie rock music FM",
     "https://streams.kut.org/4428_192.mp3"),
    ("wxpn", "88.5 WXPN", "Philadelphia, PA", "Pennsylvania public radio alternative music FM",
     "https://wxpnhi.xpn.org/xpnhi"),
    ("wfmu", "91.1 WFMU", "Jersey City, NJ", "New Jersey freeform community independent music FM",
     "https://stream0.wfmu.org/freeform-extrahigh-primary.aac"),
]

# Reviewed station artwork from the official App Store listings, iHeart and TuneIn.
FEATURED_LOGOS = {
    "wpdh": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/13/72/f8/1372f89b-e8ea-657b-90a4-4c9bb2b21cb8/AppIcon-0-0-1x_U007emarketing-0-7-0-85-220.jpeg/512x512bb.jpg",
    "wrrv": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/bd/a9/3e/bda93e5d-8af3-2e25-c80a-976b8a94226c/AppIcon-0-0-1x_U007emarketing-0-7-0-85-220.jpeg/512x512bb.jpg",
    "wspk": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/87/aa/fa/87aaface-437a-8677-55ad-c5a84bbe1586/AppIcon-0-0-1x_U007emarketing-0-8-0-85-220.png/512x512bb.jpg",
    "whud": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/1c/1c/28/1c1c28a6-68ed-b2df-7d76-3f84a5187d11/AppIcon-0-0-1x_U007emarketing-0-8-0-85-220.png/512x512bb.jpg",
    "kexp": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/a9/6a/53/a96a532f-ee54-a323-1760-6706a3190b78/AppIcon-0-0-1x_U007emarketing-0-11-0-85-220.png/512x512bb.jpg",
    "kqed": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/1f/04/be/1f04be18-bcfb-1fa2-fa00-4d5de3667ab5/AppIcon-0-0-1x_U007emarketing-0-8-0-85-220.png/512x512bb.jpg",
    "kcrw": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/b0/7f/8e/b07f8ec5-bf8a-965f-3cd9-4b0f150a9136/production_icon-0-0-1x_U007epad-0-1-sRGB-85-220.png/512x512bb.jpg",
    "wbez": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/5a/b2/ea/5ab2ea5a-8bd5-5bfd-b5f1-d8796d5b886a/AppIcon-0-0-1x_U007epad-0-10-0-85-220.png/512x512bb.jpg",
    "wbur": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/43/5c/a4/435ca4c7-2290-660c-93ac-8eaa56bc5590/AppIcon-0-0-1x_U007emarketing-0-8-0-85-220.png/512x512bb.jpg",
    "wnyc": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/46/96/d1/4696d19d-6c20-040a-d6f0-124d1a5500aa/AppIcon-0-0-1x_U007epad-0-1-85-220.png/512x512bb.jpg",
    "wqxr": "https://is1-ssl.mzstatic.com/image/thumb/Purple113/v4/27/a6/a6/27a6a636-4c62-282e-031e-56334221dd50/AppIcon-Release-0-1x_U007emarketing-0-0-GLES2_U002c0-512MB-sRGB-0-0-0-85-220-0-0-0-6.png/512x512bb.jpg",
    "npr": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/3c/63/b6/3c63b6d7-9712-4d95-42e8-d8a798328475/AppIcon-0-0-1x_U007epad-0-1-0-85-220.jpeg/512x512bb.jpg",
    "kut": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/2c/b5/28/2cb52841-0fe9-d8bf-ffe1-2384de4017e5/AppIcon-0-0-1x_U007emarketing-0-7-0-85-220.png/512x512bb.jpg",
    "kutx": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/e3/88/c9/e388c986-c926-5951-e3ef-9c9075a4ee3a/AppIcon-0-0-1x_U007emarketing-0-8-0-85-220.png/512x512bb.jpg",
    "wxpn": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/e6/b9/79/e6b9795c-9b9a-d3db-70a4-e5fbe949bf41/AppIcon-0-0-1x_U007epad-0-1-0-85-220.png/512x512bb.jpg",
    "wfmu": "https://is1-ssl.mzstatic.com/image/thumb/Purple126/v4/12/46/a8/1246a8d2-9aac-c896-868b-c9f78c278c6e/AppIcon-0-0-1x_U007emarketing-0-7-0-0-85-220.jpeg/512x512bb.jpg",
    "kiis": "https://i.iheart.com/v3/re/assets.streams/6903ee2a2e523eccb69723ba",
    "wdst": "https://i.iheart.com/v3/re/new_assets/5e07da6e-bf3c-4ef3-82dc-e8d1bb9809aa",
    "wrnq": "https://cdn-profiles.tunein.com/s22516/images/logog.jpg",
    "wrwd": "https://i.iheart.com/v3/re/assets.streams/68b72fb293ad2f2a0408242e",
    "z93": "https://cdn-profiles.tunein.com/s27677/images/logog.jpg"
}

# A station's catchment is independent of where its stream is hosted.
# Never assume that a missing city means a national network.
HUDSON = {"wpdh", "wrrv", "whud", "wspk", "wdst", "wrnq", "wrwd", "z93"}
VALLEY_STATIONS = {
    "rb-809523454448498883729f4623864bf4": ("WKXP", "94.3", "Hudson Valley, NY"),
    "rb-1223b3073f30486690f14c68ba3b933f": ("WBPM", "92.9 / 96.5", "Hudson Valley, NY"),
    "rb-cd64055ffb0849ca803ae2163aa03522": ("WGHQ", "92.5", "Kingston, NY"),
    "rb-3b774b1c5dc34afb9ef5c1efebd138b1": ("WKZE", "98.1", "Red Hook, NY"),
    "rb-f884898034a448b0ae9a9f3be8fecf41": ("WVKR", "91.3", "Poughkeepsie, NY"),
}
FEATURED_LOGOS.update({
    "rb-809523454448498883729f4623864bf4": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/26/6f/22/266f22a8-759b-9ba1-a722-8a3143f5d6e7/AppIcon-0-0-1x_U007emarketing-0-7-0-85-220.jpeg/512x512bb.jpg",
    "rb-3b774b1c5dc34afb9ef5c1efebd138b1": "https://wkze.com/wp-content/uploads/2023/05/KZE_Logo-clean-200.png",
    "rb-f884898034a448b0ae9a9f3be8fecf41": "https://www.wvkr.org/wp-content/uploads/new-wvkr-logo-768x393.png",
})
NATIONAL = {"NPR 24 Hour Program Stream", "C-SPAN", "CNN International", "CNN Español",
            "Fox News Radio", "NBC News Radio", "VCY America (national)", "Radio Paradise Main Mix",
            "Radio Paradise Rock Mix", "Radio Paradise World/Etc Mix", "Radio Paradise Mellow Mix"}
# This reviewed snapshot maps provider IDs to station logos. It contains no
# track metadata. Regeneration is offline and never follows a stream URL.
BRANDING = json.loads(Path(__file__).with_name("radio-branding.json").read_bytes())


def describe(station):
    name, key = station["name"], station["id"]
    endpoint = urlsplit(station["url"])
    if endpoint.hostname.endswith(".somafm.com"):
        channel = endpoint.path[1:].split("-")[0]
        title = BRANDING["somafmTitles"].get(channel)
        if title and not name.startswith("SomaFM"):
            station["keywords"] += " " + name
            station["name"] = name = "SomaFM " + title
    station["scope"] = "live"
    if key in HUDSON or key in VALLEY_STATIONS:
        station["scope"] = "local"
        if "Hudson Valley" not in station["keywords"]:
            station["keywords"] += " Hudson Valley New York"
    elif name in NATIONAL:
        station["scope"] = "national"
    if key in VALLEY_STATIONS:
        call, dial, station["location"] = VALLEY_STATIONS[key]
    else:
        call = callsign(station["url"])
        if not key.startswith("rb-"):
            call = key.upper() if key != "z93" else ""
        if not call:
            candidates = re.findall(r"\b([WK][A-Z]{3})(?:[- ]?(?:FM|AM|HD[0-9]))?\b", name)
            brands = {"KISS", "WILD", "KIDS", "WEST", "WORD", "WORK", "KEEP", "KING", "WITH"}
            call = next((word for word in candidates if word not in brands), "")
        fm = re.findall(r"(?<![0-9])(?:8[89]|9[0-9]|10[0-7])\.[0-9](?![0-9])", name)
        am = re.search(r"\b(?:AM\s*)?([5-9][0-9]0|1[0-6][0-9]0|1700)\s*AM\b", name, re.I)
        dial = " / ".join(dict.fromkeys(fm)) if fm else am[1] + " AM" if am else ""
    if call:
        station["callSign"] = call
    if dial and len(dial) <= 20:
        station["frequency"] = dial


# Explicit broadcaster and CDN endpoints. Only station-specific paths survive.
HOSTS = re.compile(r"""(?:
    live\.amperwave\.net | playerservices\.streamtheworld\.com | stream\.revma\.ihrhls\.com |
    [a-z0-9-]+\.streamguys1\.com | ice\d+\.securenetsystems\.net | us\d+\.maindigitalstream\.com |
    [a-z0-9-]+\.cdnstream1?\.com | ais-sa\d+\.streamon\.fm | streaming\.live365\.com |
    (?:s\d+|stream|streaming|streamer|streams)\.radio\.co | listen\.radioking\.com |
    ice\d+\.somafm\.com | listen\.181fm\.com | stream\.radiojar\.com | streams\.radiomast\.io |
    stream\.rcs\.revma\.com | [a-z0-9-]+\.stream\.publicradio\.org |
    stream\.radioparadise\.com | streams\.kcrw\.com | hls\.kqed\.org | streams\.kut\.org |
    fm909\.wbur\.org | stream\.wbez\.org | stream0\.wfmu\.org | onair\.wfuv\.org |
    wxpn(?:hi)?\.xpn\.org | fm939\.wnyc\.org | stream\.wqxr\.org | icecast\.starradiogroup\.com
)""", re.VERBOSE)


def endpoint(address):
    if not isinstance(address, str):
        return None
    try:
        u = urlsplit(address)
        host = u.hostname
        if (u.scheme != "https" or not host or not HOSTS.fullmatch(host) or u.port not in (None, 443)
                or u.username is not None or u.password is not None):
            return None
    except (TypeError, ValueError):
        return None
    if any(key.lower() in {"signature", "token", "auth", "access_token"} for key, _ in parse_qsl(u.query)):
        return None
    # Do not ship analytics parameters, listener tokens, signed links, edge
    # sessions or playlist wrappers. The app receives only the public route.
    path = u.path.rstrip("/")
    if (not re.fullmatch(r"/[a-zA-Z0-9_./-]{1,140}", path) or ".." in path or "//" in path
            or re.search(r"\.(?:m3u|pls|asx|xspf|php|html?|mp4|ts|flac|ogg)$", path, re.I)
            or re.search(r"(?:session|token|signature|auth|access_key)", path, re.I)):
        return None
    if host == "stream.revma.ihrhls.com" and not re.fullmatch(r"/zc\d+(?:/hls\.m3u8)?", path):
        return None
    if host == "live.amperwave.net" and not path.startswith(("/direct/", "/manifest/")):
        return None
    if host == "playerservices.streamtheworld.com" and not path.startswith("/api/livestream-redirect/"):
        return None
    return "https://" + host + path


def feed(url):
    """Match alternate bitrates, mirror hosts and formats without merging HD subchannels."""
    u = urlsplit(url.lower())
    host, path = u.hostname, u.path
    path = re.sub(r"/(?:hls|playlist)\.m3u8$", "", path)
    if host.endswith(".somafm.com"):
        return "somafm" + re.sub(r"-\d+-(?:aac|mp3)$", "", path)
    if host == "live.amperwave.net":
        return "amperwave" + re.sub(r"(?:aac|mp3)-[a-z0-9]+(?:\.m3u8)?$", "", path.split("/")[-1])
    if host == "playerservices.streamtheworld.com":
        return "streamtheworld" + re.sub(r"(?:(?:aac|mp)\d*)?(?:_sc|\.aac|\.mp3)$", "", path)
    if host.endswith(".radio.co"):
        return "radio.co" + path
    if host.endswith(".streamon.fm"):
        return "streamon" + path.split("_")[0]
    if host == "streams.kut.org":
        return host + path.split("_")[0]
    if host in ("fm939.wnyc.org", "stream.wqxr.org"):
        return host + path.removesuffix("-web")
    if host == "stream0.wfmu.org" and path.startswith("/freeform-"):
        return "wfmu-freeform"
    if host.endswith(".xpn.org") and path in ("/xpnhi", "/xpnmp3hi"):
        return "wxpn"
    return host + re.sub(r"(?:\.aac|\.mp3|_aac|_mp3)$", "", path)


def clean(value):
    return " ".join(unescape(value or "").replace("\ufffd", "").split()).strip(" -|")


def callsign(url):
    # Many song-format brands omit their broadcast call sign from the title.
    # The public mount usually includes the four-letter FCC identifier.
    slug = url.rsplit("/", 1)[1]
    match = re.search(r"(?:^|-)([WK][A-Z]{3})(?:FM|AM|HD\d|AAC|MP3|\.|$)", slug.upper())
    return match[1] if match else ""


def station_logo(identifier, url, favicon):
    if identifier in FEATURED_LOGOS:
        return FEATURED_LOGOS[identifier]
    # iHeart's public catalog uses the same station number as the broadcast
    # endpoint. Resolve the station's brand, not a stale album or show image.
    channel = re.fullmatch(r"https://stream\.revma\.ihrhls\.com/zc(\d+)(?:/hls\.m3u8)?", url)
    if channel:
        return "https://i.iheart.com/v3/catalog/live/" + channel[1]
    parsed = urlsplit(url)
    mount = parsed.path.split("/")[1]
    if parsed.hostname == "streaming.live365.com":
        result = BRANDING["live365"].get(mount)
    elif parsed.hostname.endswith(".radio.co"):
        result = BRANDING["radio.co"].get(mount)
    elif parsed.hostname.endswith(".securenetsystems.net") and mount in BRANDING["securenet"]:
        result = f"https://cdnrf.securenetsystems.net/file_radio/stations_large/{mount}/v5/logo.png"
    elif parsed.hostname.endswith(".somafm.com"):
        result = BRANDING["somafm"].get(mount.split("-")[0])
    else:
        result = None
    if result and allowed_logo(result):
        return result
    if not isinstance(favicon, str):
        return ""
    # Omit generic avatars, shared favicons and dynamic image proxies.
    # On known static paths discard only rendering and cache parameters.
    base, _, query = favicon.partition("?")
    if query and any(key not in {"ops", "quality", "mergeOps", "cacheable", "t", "cb", "v"}
                     for key, _ in parse_qsl(query, keep_blank_values=True)):
        return ""
    if not allowed_logo(base):
        return ""
    if "upload.wikimedia.org/" in base and "logo" not in base.lower():
        return ""
    return base


def build(rows):
    result, feeds, labels, ids = [], set(), set(), set()

    def add(identifier, name, location, keywords, url, favicon=None):
        key = feed(url)
        label = (re.sub(r"\W+", "", name.casefold()), location.casefold())
        if key in feeds or label in labels or identifier in ids:
            return
        ids.add(identifier)
        feeds.add(key)
        labels.add(label)
        station = dict(id=identifier, name=name, location=location, keywords=keywords, url=url)
        logo = station_logo(identifier, url, favicon)
        if logo and allowed_logo(logo):
            station["logo"] = logo
        describe(station)
        result.append(station)

    for preset in FEATURED:
        add(*preset)
    # Prefer a higher-quality variant. Public directory IDs, instead of the
    # visitor-dependent click order, break ties and identify saved stations.
    for row in sorted(rows, key=lambda r: (-r.get("bitrate", 0), r["stationuuid"])):
        if (row.get("countrycode") != "US" or row.get("lastcheckok") != 1 or row.get("ssl_error")
                or row.get("codec") not in ("AAC", "AAC+", "MP3")):
            continue
        url = endpoint(row.get("url_resolved") or row.get("url"))
        if not url or row.get("hls") and not url.endswith(".m3u8"):
            continue
        name = clean(row["name"])
        name = re.sub(r" \(https\) \(works on \d{4}-\d{2}-\d{2}\)$", "", name, flags=re.I)
        name = re.sub(r"\s*[(\[][^()\[\]]*(?:aac|mp3|\d{2,3}\s*k(?:b|\b))[^()\[\]]*[)\]]$",
                      "", name, flags=re.I)
        name = re.sub(r"(?:\s+(?:\d{2,3}\s*k(?:bps)?|(?:aac\+?|mp3)(?:\s*\d+k?)?))+$",
                      "", name, flags=re.I).strip(" -")
        location = clean(row.get("state")) or "United States"
        if (not 2 <= len(name) <= 140 or not name.isprintable() or not location.isprintable()
                or name.count("(") != name.count(")")
                or re.search(r"(?i)https?://|[<>{}]|\b(?:wpdh|wrrv|wrrb|kexp)\b", name)):
            continue
        region = (row.get("iso_3166_2") or "").removeprefix("US-")
        tags = clean(row.get("tags")).replace(",", " ")
        call = callsign(url)
        if call and call not in name.upper():
            tags = call + " " + tags
        if "ihrhls.com/" in url:
            tags = "iHeartRadio " + tags
        if re.search(r"(?<!\d)(?:8[89]|9\d|10[0-7])\.\d(?!\d)", name):
            tags = "FM " + tags
        # Keep short discovery terms only, never HTML, links or arbitrary fields.
        words = re.findall(r"\b[^\W_]{1,24}\b", region + " " + tags)
        keywords = " ".join(dict.fromkeys(words))[:180].strip()
        add("rb-" + UUID(row["stationuuid"]).hex, name, location, keywords, url, row.get("favicon"))
    # The same network image assigned to unrelated channels isn't a station
    # logo. Leave those tiles on their individual call-sign art.
    counts = Counter(row.get("logo") for row in result)
    for row in result:
        if "logo" not in row or counts[row["logo"]] == 1 or row["id"] in FEATURED_LOGOS:
            continue
        # The low-bandwidth and standard feeds of one Radio.co station
        # have the same public station ID and deliberately share its mark.
        feed_url = urlsplit(row["url"])
        if (feed_url.hostname.endswith(".radio.co") and
                BRANDING["radio.co"].get(feed_url.path.split("/")[1]) == row["logo"]):
            continue
        del row["logo"]
    result[len(FEATURED):] = sorted(result[len(FEATURED):], key=lambda row: (row["name"].casefold(), row["id"]))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    stations = build(json.loads(args.snapshot.read_bytes()))
    lines = [json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in stations]
    args.output.write_text("[\n" + ",\n".join(lines) + "\n]\n", encoding="utf-8")
    print(f"Wrote {len(stations)} stations to {args.output}")
