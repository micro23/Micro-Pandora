"""Deliver local, normalized cover artwork for the native Pandora backend."""

import hashlib
from http.client import HTTPException
import subprocess
from urllib.request import HTTPRedirectHandler, build_opener

from cover_art import (cache_image, cover_backdrop_url, cover_cache_dir, cover_decoder,
                       extract_art_palette, magick, prune_cache)
from native_pandora import allowed_host


MAX_COVER_BYTES = 4 * 1024 * 1024


def supported_url(url):
    host = allowed_host(url)
    if not host or not host.endswith((".p-cdn.com", ".p-cdn.us")):
        raise ValueError("Unsupported Pandora artwork host.")
    return url


class CoverRedirects(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return super().redirect_request(request, fp, code, message, headers, supported_url(newurl))


def load_artwork(url, *, opener=None):
    try:
        url = supported_url(url)
        cache = cover_cache_dir()
        if cache is None:
            return {}
        key = hashlib.sha256(url.encode("utf-8")).hexdigest()
        target = cache / (key + ".cover.png")
        if not target.is_file():
            opener = opener or build_opener(CoverRedirects())
            with opener.open(url, timeout=5) as response:
                data = response.read(MAX_COVER_BYTES + 1)
            if len(data) > MAX_COVER_BYTES:
                return {}
            rendered = magick(data, cover_decoder(data), "-auto-orient", "-colorspace", "sRGB",
                              "-thumbnail", "960x960>", "-strip", "PNG32:-").stdout
            if not rendered:
                return {}
            cache_image(rendered, target)
            prune_cache(cache, ".cover.png", 23, exclude=target)
        local_url = target.as_uri()
        return {"artUrl": local_url, "artPalette": extract_art_palette(local_url),
                "backdropUrl": cover_backdrop_url(local_url)}
    except (OSError, ValueError, HTTPException, subprocess.SubprocessError):
        return {}
