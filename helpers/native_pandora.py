#!/usr/bin/env python3
"""Play Pandora stations directly through the local audio service."""

import argparse
from base64 import b64encode
from contextlib import suppress
from dataclasses import dataclass, field, replace
from getpass import getpass
from http.client import HTTPException
import json
import re
import signal
import subprocess
import sys
from threading import Lock, Thread
import time
from urllib.error import HTTPError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import uuid4

from native_pandora_pulse import APPLICATION_NAME
from native_pandora_session import KeyringError, KeyringSessionStore, TOKEN


DEVICE_URL = "https://www.pandora.com/oauth/v1/device"
TOKEN_URL = "https://www.pandora.com/oauth/v1/token"
REVOKE_URL = "https://www.pandora.com/oauth/v1/revoke"
GRAPHQL_URL = "https://ce.pandora.com/api/v1/graphql/graphql"
DEVICE_GRANT = "urn:ietf:params:oauth:grant-type:device_code"
CLIENT_ID = re.compile(r"[A-Za-z0-9_-]{1,128}")
FORM_HEADERS = {"Content-Type": "application/x-www-form-urlencoded"}
JSON_HEADERS = {"Content-Type": "application/json"}
PANDORA_ACTIVATION_HOSTS = ("pandora.com", "www.pandora.com", "pdora.co")
MAX_JSON = 512 * 1024
STATION_ID = re.compile(r"ST(?::[A-Za-z0-9_-]{1,64}){1,4}")
FACTORY_ID = re.compile(r"SF(?::[A-Za-z0-9_-]{1,64}){1,4}")
TRACK_ID = re.compile(r"TR(?::[A-Za-z0-9_-]{1,64}){1,4}")
PAGE_SIZE = 50
ITEM_FIELDS = """
      __typename
      ... on TrackItem {
        index audioUrl progressFrequency trackToken interactions feedbackValue
        track { id name duration artist { name } album { name } art { url(size: WIDTH_640) } }
      }
      ... on AudioAdItem { index audioUrl }
      ... on IdleTimeoutItem { errorDescription }
      ... on SimStreamViolationItem { errorDescription }
"""
PLAYBACK_INTERRUPTION_MESSAGES = {
    "IdleTimeoutItem": "Pandora stopped playback after a period of inactivity.",
    "SimStreamViolationItem": "Pandora is already playing on another device.",
}


class PandoraError(Exception):
    """An error we can safely display without exposing a response or token."""


class AudioUrlExpired(PandoraError):
    """The media server rejected the short-lived URL before decoding began."""


class PlaybackInterrupted(PandoraError):
    """Pandora has marked the stream inactive pending listener interaction."""


def allowed_host(url):
    if (not isinstance(url, str) or len(url) > 8192 or
            any(ord(char) < 32 or 127 <= ord(char) <= 159 or char.isspace() for char in url)):
        return None
    try:
        uri = urlsplit(url)
        if (uri.scheme != "https" or uri.username is not None or uri.password is not None
                or uri.port not in (None, 443)):
            return None
    except ValueError:
        return None
    return uri.hostname


def sign_in_origin(url):
    host = allowed_host(url)
    if not host:
        raise PandoraError("The Pandora sign-in service must use HTTPS.")
    match = re.fullmatch(r"https://([a-z0-9.-]+)(?::443)?/?", url, re.ASCII | re.IGNORECASE)
    if (not match or len(host) > 253 or not all(
            re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in host.split("."))):
        raise PandoraError("Specify the HTTPS origin of the Pandora sign-in service using its DNS name.")
    return f"https://{host}"


def basic_auth(client_id, secret):
    return "Basic " + b64encode(f"{client_id}:{secret}".encode()).decode("ascii")


def pairing_details(pending):
    url, code = pending.get("verification_uri"), pending.get("user_code")
    device_code = pending.get("device_code")
    lifetime, interval = pending.get("expires_in"), pending.get("interval", 5)
    if (allowed_host(url) not in PANDORA_ACTIVATION_HOSTS
            or not isinstance(code, str) or not re.fullmatch(r"[A-Za-z0-9-]{4,16}", code)
            or not isinstance(device_code, str) or not 0 < len(device_code) <= 8192
            or type(lifetime) is not int or type(interval) is not int
            or not 1 <= interval <= lifetime <= 1800):
        raise PandoraError("Pandora did not create a valid pairing session.")
    return url, code, device_code, lifetime, interval


def token_details(result, *, previous_refresh=None):
    token = result.get("access_token", result.get("authToken") if previous_refresh is not None else None)
    kind = result.get("token_type")
    refresh = result.get("refresh_token", previous_refresh)
    lifetime = result.get("expires_in")
    if (not isinstance(kind, str) or kind.lower() != "bearer"
            or not isinstance(token, str) or not TOKEN.fullmatch(token)
            or not isinstance(refresh, str) or not TOKEN.fullmatch(refresh)
            or type(lifetime) is not int or lifetime < 1):
        raise PandoraError("Pandora returned an invalid token session.")
    return token, refresh, lifetime


def media_url(url):
    host = allowed_host(url)
    if not host or not (host == "pandora.com" or host.endswith((".pandora.com", ".p-cdn.com", ".p-cdn.us"))):
        raise PandoraError("Pandora returned an unsupported audio host.")
    return url


class NoRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return None


class MediaRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return super().redirect_request(request, fp, code, message, headers, media_url(newurl))


def post(url, data, headers):
    request = Request(url, data=data, headers=headers, method="POST")
    opener = build_opener(NoRedirects())
    try:
        response = opener.open(request, timeout=8)
    except HTTPError as error:
        response = error
    with response:
        status = response.code
        if url == REVOKE_URL and status == 200:
            return status, {}
        raw = response.read(MAX_JSON + 1)
    if len(raw) > MAX_JSON:
        raise PandoraError("Pandora’s response exceeded the size limit.")
    try:
        value = json.loads(raw)
    except (ValueError, UnicodeError):
        if status == 401:
            return status, {}
        raise PandoraError("Pandora returned an unreadable response.") from None
    if not isinstance(value, dict):
        raise PandoraError("Pandora returned an unexpected response.")
    return status, value


@dataclass(frozen=True)
class Item:
    source: str
    index: int
    url: str = field(repr=False)
    name: str
    progress_every: int
    kind: str
    track_token: str = field(repr=False)
    artist: str
    length_ms: int
    can_skip: bool
    catalog_id: str = ""
    can_rate: bool = False
    rating: str = ""
    album: str = ""
    cover_url: str = field(default="", repr=False)

    @property
    def identity(self):
        return self.source, self.index, self.kind, self.track_token


def read_item(reply):
    source, current = reply.get("id"), reply.get("current")
    if not isinstance(current, dict):
        raise PandoraError("Pandora did not return a playable station.")
    kind = current.get("__typename")
    if isinstance(kind, str) and kind in PLAYBACK_INTERRUPTION_MESSAGES:
        description = current.get("errorDescription")
        message = " ".join(description.split())[:512] if isinstance(description, str) else ""
        raise PlaybackInterrupted(message or PLAYBACK_INTERRUPTION_MESSAGES[kind])
    if not isinstance(source, str) or not STATION_ID.fullmatch(source):
        raise PandoraError("Pandora did not return a playable station.")
    if kind not in ("TrackItem", "AudioAdItem"):
        raise PandoraError("This playback item is unavailable in Micro-Pandora.")
    index = current.get("index")
    if type(index) is not int or not 0 <= index < 2**31:
        raise PandoraError("Pandora returned an invalid playback index.")
    track = current.get("track")
    track = track if isinstance(track, dict) else {}
    name = track.get("name") or ("Pandora ad" if kind == "AudioAdItem" else "Pandora track")
    artist = track.get("artist")
    seconds = track.get("duration")
    length_ms = round(seconds * 1000) if type(seconds) in (int, float) and 0 < seconds < 86400 else 0
    frequency = current.get("progressFrequency")
    if type(frequency) is not int or frequency < 1:
        frequency = 60
    token = current.get("trackToken", "")
    if kind == "TrackItem" and (not isinstance(token, str) or not 0 < len(token) <= 2048
                                or any(ord(char) < 32 for char in token)):
        raise PandoraError("Pandora returned an invalid track identifier.")
    interactions = current.get("interactions")
    if kind != "TrackItem" or not isinstance(interactions, list):
        interactions = []
    catalog_id = track.get("id")
    if kind != "TrackItem" or not isinstance(catalog_id, str) or not TRACK_ID.fullmatch(catalog_id):
        catalog_id = ""
    rating = current.get("feedbackValue")
    album = track.get("album")
    album_name = album.get("name") if isinstance(album, dict) else None
    art = track.get("art")
    cover_url = art.get("url") if isinstance(art, dict) else None
    return Item(source, index, media_url(current.get("audioUrl")), str(name)[:512], frequency,
                kind, token if kind == "TrackItem" else "",
                str(artist.get("name") or "")[:512] if isinstance(artist, dict) else "",
                length_ms, "SKIP" in interactions, catalog_id, bool(catalog_id and "THUMB" in interactions),
                rating if catalog_id and rating in ("UP", "DOWN") else "",
                album_name[:512] if isinstance(album_name, str) else "",
                cover_url if isinstance(cover_url, str) and len(cover_url) <= 8192 else "")


class Pandora:
    def __init__(self, client_id=None, request=post, *, clock=time.monotonic, sign_in_url=None, session_store=None):
        self.client_id = client_id
        self.sign_in_url = sign_in_origin(sign_in_url) if sign_in_url is not None else None
        self.request = request
        self.clock = clock
        self.session_store = session_store
        self.saved_session = False
        self.session_notice = ""
        self.session = None
        self.refresh_token = None
        self.refresh_auth = None
        self.expires_at = None
        self.device = str(uuid4())

    def _clear_session(self):
        self.session = self.refresh_token = self.refresh_auth = self.expires_at = None
        self.saved_session = False

    def _accept_tokens(self, result, *, renewing=False):
        token, refresh, lifetime = token_details(result, previous_refresh=self.refresh_token if renewing else None)
        self.session = token
        self.refresh_token = refresh
        self.expires_at = self.clock() + lifetime

    def pair(self, secret, show, *, sleep=time.sleep):
        self._clear_session()
        self.session_notice = ""
        authorization = None
        client_id = self.client_id
        if self.sign_in_url:
            if secret is not None:
                raise PandoraError("This Pandora sign-in uses the configured sign-in service.")
            status, pending = self.request(self.sign_in_url + "/v1/device", b"{}", JSON_HEADERS)
            if status != 200:
                raise PandoraError("The Pandora sign-in service could not start pairing. Try again shortly.")
            issued_client = pending.get("client_id")
            if (not isinstance(issued_client, str) or not CLIENT_ID.fullmatch(issued_client)
                    or (client_id and issued_client != client_id)):
                raise PandoraError("The sign-in service did not identify the approved Pandora application.")
            client_id = issued_client
        else:
            if not client_id or not isinstance(secret, str) or not 0 < len(secret) <= 4096:
                raise PandoraError("Provide an approved Pandora application ID and secret.")
            authorization = basic_auth(client_id, secret)
            status, pending = self.request(DEVICE_URL, b"scope=webapi", {**FORM_HEADERS, "Authorization": authorization})
        if status != 200:
            raise PandoraError("Pandora did not create a valid pairing session.")
        url, code, device_code, lifetime, interval = pairing_details(pending)
        expires = self.clock() + lifetime
        show(url, code)
        payload = urlencode({"grant_type": DEVICE_GRANT, "device_code": device_code,
                             "client_id": client_id}).encode()
        while expires - self.clock() > interval:
            sleep(interval)
            if self.clock() >= expires:
                break
            status, result = self.request(TOKEN_URL, payload, FORM_HEADERS)
            if status == 200:
                self._accept_tokens(result)
                self.device = str(uuid4())
                self.refresh_auth = authorization
                if self.session_store:
                    try:
                        with self.session_store.transaction():
                            self._save_session()
                    except KeyringError:
                        self.session_notice = "Signed in for this session. The desktop keyring could not save it."
                return
            issue = result.get("error")
            if issue == "authorization_pending":
                continue
            if status == 429 or issue == "slow_down":
                interval += 5
                continue
            if issue == "expired_token":
                break
            raise PandoraError("Pandora did not approve this pairing request.")
        raise PandoraError("The Pandora pairing code expired.")

    def _save_session(self):
        try:
            self.session_store.save(self.device, self.refresh_token)
            self.saved_session = True
        except KeyringError:
            self.saved_session = False
            self.session_notice = "Signed in for this session. The desktop keyring could not save it."

    def restore(self):
        if not self.sign_in_url or not self.session_store or self.session is not None:
            return False
        self.session_notice = ""
        try:
            with self.session_store.transaction():
                saved = self.session_store.load()
                if saved is None:
                    return False
                self.device, self.refresh_token = saved.device, saved.refresh_token
                self.saved_session = True
                self._renew()
        except KeyringError as error:
            raise PandoraError(str(error)) from None
        return True

    def refresh_session(self):
        if not self.saved_session:
            self._renew()
            return
        try:
            with self.session_store.transaction():
                saved = self.session_store.load()
                if saved is None or saved.device != self.device:
                    self._clear_session()
                    raise PandoraError("The saved Pandora session changed. Sign in again.")
                self.refresh_token = saved.refresh_token
                self._renew()
        except KeyringError as error:
            raise PandoraError(str(error)) from None

    def _renew(self):
        if not self.refresh_token or not (self.refresh_auth or self.sign_in_url):
            raise PandoraError("The Pandora session expired. Pair the account again.")
        previous_refresh = self.refresh_token
        if self.sign_in_url:
            payload = json.dumps({"refresh_token": self.refresh_token}).encode()
            status, reply = self.request(self.sign_in_url + "/v1/refresh", payload, JSON_HEADERS)
        else:
            payload = urlencode({"grant_type": "refresh_token", "refresh_token": self.refresh_token}).encode()
            status, reply = self.request(TOKEN_URL, payload, {**FORM_HEADERS, "Authorization": self.refresh_auth})
        if status != 200:
            if status in (400, 401, 403):
                if self.saved_session:
                    try:
                        self.session_store.clear(expect_saved=True)
                    except KeyringError:
                        self.session_notice = "The desktop keyring could not remove the expired session."
                self._clear_session()
                raise PandoraError("Pandora declined the renewal. Pair the account again.")
            raise PandoraError("Pandora could not renew the session.")
        self._accept_tokens(reply, renewing=True)
        if self.saved_session and self.refresh_token != previous_refresh:
            self._save_session()

    def sign_out(self):
        """Sign out this player and report whether another device's session is saved."""
        token, authorization = self.refresh_token, self.refresh_auth
        device, expect_saved = self.device, self.saved_session
        self._clear_session()
        self.device = str(uuid4())
        problems = []
        other_session_saved = False
        if self.session_store and (token or expect_saved):
            try:
                with self.session_store.transaction():
                    saved = self.session_store.load()
                    if saved is None and expect_saved:
                        raise KeyringError("The saved session could not be found.")
                    if saved and saved.device == device:
                        token = saved.refresh_token
                        self.session_store.clear(expect_saved=True)
                    elif saved:
                        other_session_saved = True
                        if saved.refresh_token == token:
                            token = None  # A newer sign-in is using this credential.
            except KeyringError:
                problems.append("The desktop keyring could not remove the saved session.")
        if token and (self.sign_in_url or authorization):
            try:
                if self.sign_in_url:
                    data = json.dumps({"refresh_token": token}).encode()
                    status, _ = self.request(self.sign_in_url + "/v1/revoke", data, JSON_HEADERS)
                else:
                    data = urlencode({"token": token}).encode()
                    status, _ = self.request(REVOKE_URL, data, {**FORM_HEADERS, "Authorization": authorization})
                if status != 200:
                    raise PandoraError("Pandora did not confirm sign-out.")
            except (PandoraError, OSError, ValueError, HTTPException):
                problems.append("Pandora did not confirm remote sign-out.")
        self.session_notice = " ".join(problems)
        return other_session_saved

    def query(self, query):
        if self.session is None:
            raise PandoraError("Pair with a Pandora account first.")
        renewed = self.expires_at is not None and self.clock() >= self.expires_at - 10
        if renewed:
            self.refresh_session()
        payload = json.dumps({"query": query}).encode()
        headers = {"Content-Type": "application/json", "Authorization": "Bearer " + self.session}
        status, reply = self.request(GRAPHQL_URL, payload, headers)
        if status == 401 and not renewed:
            self.refresh_session()
            retry_headers = {**headers, "Authorization": "Bearer " + self.session}
            status, reply = self.request(GRAPHQL_URL, payload, retry_headers)
        errors = reply.get("errors")
        if isinstance(errors, list) and any(isinstance(error, dict) and isinstance(error.get("message"), str)
                and "(SKIP_LIMIT_REACHED)" in error["message"] for error in errors):
            raise PandoraError("Pandora’s skip limit has been reached.")
        if status != 200 or errors or not isinstance(reply.get("data"), dict):
            raise PandoraError("Pandora rejected the requested operation.")
        return reply["data"]

    def stations(self):
        stations = {}
        for offset in (0, PAGE_SIZE):
            query = (f"query NativeStations {{ collection(types:[ST],pagination:{{limit:{PAGE_SIZE},offset:{offset}}}) "
                     "{ items { id ... on Station { name } } } }")
            rows = self._items(query, "collection")
            for identifier, name in self._station_names(rows, STATION_ID):
                stations.setdefault(identifier, name)
            if len(rows) < PAGE_SIZE:
                break
        return list(stations.items())

    def search_factories(self, text):
        needle = text.strip()[:128]
        if not needle:
            return []
        query = (f"query NativeSearch {{ search(types:[SF],query:{json.dumps(needle)},pagination:{{limit:{PAGE_SIZE}}}) "
                 "{ items { id ... on StationFactory { name } } } }")
        return self._station_names(self._items(query, "search"), FACTORY_ID)

    def _items(self, query, collection):
        result = self.query(query).get(collection)
        rows = result.get("items") if isinstance(result, dict) else None
        if not isinstance(rows, list):
            raise PandoraError("Pandora did not return a station list.")
        return rows[:PAGE_SIZE]

    @staticmethod
    def _station_names(rows, expected_id):
        return [(row["id"], row["name"].strip()[:256]) for row in rows
                if isinstance(row, dict) and isinstance(row.get("id"), str)
                and expected_id.fullmatch(row["id"]) and isinstance(row.get("name"), str)
                and row["name"].strip()]

    def playback(self, method, arguments, fields):
        args = ",".join(f"{key}:{json.dumps(value)}" for key, value in arguments.items())
        if method == "setEnded":
            args += ",reason:NORMAL"
        query = f"mutation NativePlayback {{ playback {{ {method}({args}) {{ {fields} }} }} }}"
        playback = self.query(query).get("playback")
        reply = playback.get(method) if isinstance(playback, dict) else None
        if not isinstance(reply, dict):
            raise PandoraError("Pandora did not confirm the playback operation.")
        return reply

    def select(self, station, *, create=False):
        pattern = FACTORY_ID if create else STATION_ID
        if not pattern.fullmatch(station):
            raise PandoraError("Choose a Pandora station ID for this operation.")
        item = read_item(self.playback("setSource", {"deviceUuid": self.device, "sourceId": station},
                                       f"id current {{ {ITEM_FIELDS} }}"))
        if not create and item.source != station:
            raise PandoraError("Pandora returned a different station.")
        return item

    def renew_audio(self, item):
        device = json.dumps(self.device)
        data = self.query(f"query NativeAudio {{ playback {{ current(deviceUuid:{device}) {{ sourceId {ITEM_FIELDS} }} }} }}")
        playback = data.get("playback")
        current = playback.get("current") if isinstance(playback, dict) else None
        source = current.get("sourceId") if isinstance(current, dict) else None
        renewed = read_item({"id": source, "current": current})
        if renewed.identity != item.identity or renewed.url == item.url:
            raise PandoraError("Pandora did not renew the current audio item.")
        return renewed

    def event(self, event, item, milliseconds):
        if event == "skip" and not item.can_skip:
            raise PandoraError("Pandora is not allowing this item to be skipped.")
        args = {"deviceUuid": self.device, "sourceId": item.source,
                "index": item.index, "elapsedTime": milliseconds // 1000}
        method = {"started": "setStarted", "progress": "setProgress",
                  "paused": "pause", "ended": "setEnded", "skip": "skip"}[event]
        advance = event in ("ended", "skip")
        fields = f"status current {{ {ITEM_FIELDS} }}" if advance else "status"
        result = self.playback(method, args, fields)
        if result.get("status") != "OK":
            raise PandoraError("Pandora did not accept the playback event.")
        if advance and result.get("current") is not None:
            following = read_item({"id": item.source, "current": result["current"]})
            if following.identity == item.identity:
                raise PandoraError("Pandora did not advance the station queue.")
            return following
        return None

    def rate(self, item, rating, milliseconds):
        if not item.can_rate or rating not in ("UP", "DOWN", ""):
            raise PandoraError("Pandora is not allowing feedback on this track.")
        args = {"targetId": item.catalog_id, "sourceContextId": item.source,
                "trackToken": item.track_token, "deviceUuid": self.device, "elapsedTime": milliseconds // 1000}
        arguments = ",".join(f"{key}:{json.dumps(value)}" for key, value in args.items())
        if rating:
            method, fields = "setFeedback", f"status current {{ sourceId {ITEM_FIELDS} }}"
            arguments += f",value:{rating}"
        else:
            method, fields = "removeFeedback", "status"
        result = self.query(f"mutation NativeFeedback {{ feedback {{ {method}({arguments}) {{ {fields} }} }} }}")
        feedback = result.get("feedback")
        reply = feedback.get(method) if isinstance(feedback, dict) else None
        if not isinstance(reply, dict) or reply.get("status") != "OK":
            raise PandoraError("Pandora did not accept the rating.")
        current = reply.get("current")
        if current is not None:
            if not isinstance(current, dict) or current.get("sourceId", item.source) != item.source:
                raise PandoraError("Pandora returned a different station after rating.")
            following = read_item({"id": item.source, "current": current})
            if following.index > item.index:
                return following
            if following.index != item.index or following.catalog_id != item.catalog_id:
                raise PandoraError("Pandora returned an unexpected track after rating.")
            return replace(item, rating=rating, track_token=following.track_token,
                           can_rate=following.can_rate, can_skip=following.can_skip)
        return replace(item, rating=rating)


class AudioControl:
    """Signal only the FFmpeg process that owns this playback item."""

    def __init__(self):
        self.lock = Lock()
        self.stream_name = f"{APPLICATION_NAME} {uuid4().hex}"
        self.process = None
        self.paused = False
        self.cancelled = False

    def _signal(self, value):
        if self.process is not None and self.process.poll() is None:
            with suppress(ProcessLookupError):
                self.process.send_signal(value)

    def attach(self, process):
        with self.lock:
            self.process = process
            if self.cancelled:
                self._signal(signal.SIGTERM)
            elif self.paused:
                self._signal(signal.SIGSTOP)

    def detach(self):
        with self.lock:
            self.process = None

    def set_paused(self, paused):
        with self.lock:
            if self.paused != paused and not self.cancelled:
                self.paused = paused
                self._signal(signal.SIGSTOP if paused else signal.SIGCONT)

    def stop(self):
        with self.lock:
            if not self.cancelled:
                self.cancelled = True
                if self.paused:
                    self._signal(signal.SIGCONT)
                self._signal(signal.SIGTERM)


def render_audio(url, progress, *, opener=None, output=("pulse", "default"), control=None):
    opener = opener or build_opener(MediaRedirects())
    if output[0] == "pulse":
        stream = control.stream_name if control is not None else APPLICATION_NAME
        output = ("pulse", "-name", APPLICATION_NAME, "-stream_name", stream, "-buffer_duration", "80", *output[1:])
    command = ["ffmpeg", "-nostdin", "-loglevel", "error", "-filter_threads", "1",
               "-re", "-protocol_whitelist", "pipe",
               "-format_whitelist", "aac,mp3,mov", "-i", "pipe:0", "-map", "0:a:0",
               "-vn", "-stats_period", "0.1", "-progress", "pipe:1", "-nostats", "-f", *output]
    errors = []
    try:
        response = opener.open(media_url(url), timeout=10)
    except HTTPError as error:
        with error:
            if error.code in (401, 403, 410):
                raise AudioUrlExpired("Pandora’s audio link is no longer accepted.") from None
        raise PandoraError("Pandora could not open the audio stream.") from None
    with response as stream, subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    ) as player:
        if control is not None:
            control.attach(player)

        def write_audio():
            try:
                with player.stdin:
                    while data := stream.read(16384):
                        player.stdin.write(data)
            except (OSError, ValueError, HTTPException) as error:
                errors.append(error)

        feeder = Thread(target=write_audio, daemon=True)
        feeder.start()
        try:
            for line in player.stdout:
                key, _, number = line.strip().partition(b"=")
                if key == b"out_time_us" and number.isdigit():
                    progress(int(number) // 1000)
            status = player.wait()
            feeder.join(timeout=1)
            if control is not None and control.cancelled:
                return
            if status or errors or feeder.is_alive():
                raise PandoraError("The audio stream could not finish playing.")
        finally:
            if control is not None:
                control.detach()
            if player.poll() is None:
                player.terminate()
                try:
                    player.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    player.kill()
                    player.wait()


def play_one(client, item, render=render_audio):
    started, position, next_report = False, 0, item.progress_every * 1000

    def progress(milliseconds):
        nonlocal started, position, next_report
        position = max(position, milliseconds)
        if not started and position:
            client.event("started", item, position)
            started = True
        if started and position >= next_report:
            client.event("progress", item, position)
            next_report = position + item.progress_every * 1000

    try:
        try:
            render(item.url, progress)
        except AudioUrlExpired:
            if started:
                raise
            item = client.renew_audio(item)
            next_report = item.progress_every * 1000
            render(item.url, progress)
    except (KeyboardInterrupt, OSError, PandoraError):
        if started:
            with suppress(OSError, PandoraError):
                client.event("paused", item, position)
        raise
    if not started:
        raise PandoraError("No audio frames were played.")
    return client.event("ended", item, position)


def play_station(client, station, *, create=False, limit=None, render=render_audio):
    item = client.select(station, create=create)
    while item is not None:
        item = play_one(client, item, render)
        if limit is not None:
            limit -= 1
            if limit == 0:
                break


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("client_id", nargs="?", metavar="APP_ID", help="approved Pandora application client ID")
    parser.add_argument("--direct", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--sign-in-url", metavar="HTTPS_ORIGIN", help="approved application’s sign-in service")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--station", help="play this Pandora station until stopped")
    action.add_argument("--search", help="find a station to create")
    action.add_argument("--create-station", metavar="FACTORY_ID", help="create and play a station from a search result")
    action.add_argument("--bridge", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--limit", type=int, help="stop after this many audio items")
    args = parser.parse_args()
    if args.limit is not None and (args.limit < 1 or not (args.station or args.create_station)):
        parser.error("--limit needs a positive count and a station to play")
    if args.search is not None and not args.search.strip():
        parser.error("--search needs a nonempty query")
    if args.direct:
        if not args.bridge or args.client_id or args.sign_in_url:
            parser.error("direct login requires a standalone player bridge")
        from native_pandora_bridge import serve
        from native_pandora_rest import DirectPandora
        serve(DirectPandora(), sys.stdin, sys.stdout)
        return
    if not args.client_id and not args.sign_in_url:
        parser.error("provide an approved APP_ID or --sign-in-url")
    client = Pandora(args.client_id, sign_in_url=args.sign_in_url)
    if args.bridge:
        from native_pandora_bridge import serve
        if client.sign_in_url:
            client.session_store = KeyringSessionStore(client.sign_in_url)
        serve(client, sys.stdin, sys.stdout)
        return
    if not sys.stdin.isatty():
        raise PandoraError("Open this Pandora partner test in an interactive terminal.")
    secret = None if args.sign_in_url else getpass("Pandora application secret: ")
    client.pair(secret,
                lambda url, code: print(f"Open {url} and enter {code} to sign in.", flush=True))
    if args.search is not None:
        for factory, name in client.search_factories(args.search):
            print(factory, json.dumps(name))
        return
    if args.create_station is not None:
        play_station(client, args.create_station, create=True, limit=args.limit)
        return
    library = dict(client.stations())
    if args.station is None:
        for station, name in library.items():
            print(station, json.dumps(name))
        return
    if args.station not in library:
        raise PandoraError("The chosen station is outside the current collection listing.")
    play_station(client, args.station, limit=args.limit)
