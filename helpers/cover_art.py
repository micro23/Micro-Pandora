"""Shared palette and backdrop rendering for local album covers."""

import colorsys
from collections import Counter
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
from urllib.parse import unquote, urlsplit


def tint(rgb, lightness, saturation_limit):
    hue, _, saturation = colorsys.rgb_to_hls(*(channel / 255 for channel in rgb))
    return tuple(
        round(channel * 255)
        for channel in colorsys.hls_to_rgb(hue, lightness, min(saturation, saturation_limit))
    )


def luminance(rgb):
    channels = [channel / 255 for channel in rgb]
    linear = [
        value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4
        for value in channels
    ]
    return sum(value * weight for value, weight in zip(linear, (0.2126, 0.7152, 0.0722)))


def readable_tint(rgb, background_luminance, lightness, saturation_limit, minimum_contrast):
    for level in range(lightness, 101, 2):
        color = tint(rgb, level / 100, saturation_limit)
        if (luminance(color) + 0.05) / (background_luminance + 0.05) >= minimum_contrast:
            return color
    return (255, 255, 255)


def magick(data, *arguments):
    return subprocess.run(
        ["magick", "-limit", "width", "16384", "-limit", "height", "16384",
         "-limit", "memory", "96MiB", "-limit", "map", "128MiB", "-limit", "disk", "0",
         "-limit", "list-length", "8", "-limit", "thread", "1", *arguments],
        input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5, check=True,
    )


def ffmpeg_image(data, decoder, *, sample=False, blur=False):
    """Use the playback decoder when ImageMagick is unavailable."""
    codecs = {"JPEG": "mjpeg", "GIF": "gif", "PNG": "png", "WEBP": "webp"}
    codec = codecs[decoder.split(":")[0]]
    size = 96 if sample else 960
    filters = (f"scale=w='min(iw,{size})':h='min(ih,{size})':"
               f"force_original_aspect_ratio=decrease:flags={'neighbor' if sample else 'area'}")
    if blur:
        sigma = 4.0
        if codec == "png" and len(data) >= 24:
            width, height = struct.unpack_from(">II", data, 16)
            # Match the short side *after* fitting inside the 960px box.
            # Clamping axes separately over-blurs wide and tall source art.
            scale = min(1, size / max(1, width, height))
            sigma = max(1, min(width, height) * scale * 0.008)
        filters += f",gblur=sigma={sigma}:steps=3"
    # Never autodetect playlists or permit the demuxer to open other URLs.
    result = subprocess.run([
        "ffmpeg", "-nostdin", "-v", "error", "-max_alloc", "100663296",
        "-protocol_whitelist", "pipe", "-f", "image2pipe", "-c:v", codec,
        "-max_pixels", "16777216", "-threads", "1", "-i", "pipe:0",
        "-frames:v", "1", "-filter_threads", "1", "-vf", filters,
        "-threads", "1", "-pix_fmt", "rgba",
        "-c:v", "rawvideo" if sample else "png",
        "-f", "rawvideo" if sample else "image2pipe", "pipe:1",
    ], input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5, check=True)
    rendered = result.stdout
    if not sample:
        if len(rendered) < 24 or cover_decoder(rendered) != "PNG:-[0]":
            raise ValueError("Invalid cover output.")
        width, height = struct.unpack_from(">II", rendered, 16)
        if min(width, height) < 1 or max(width, height) > min(size, 8 * min(width, height)):
            raise ValueError("Invalid cover dimensions.")
    return rendered


def normalized_cover(data):
    decoder = cover_decoder(data)
    if not shutil.which("magick"):
        return ffmpeg_image(data, decoder)
    return magick(data, decoder, "-auto-orient", "-colorspace", "sRGB",
                  "-thumbnail", "960x960>", "-strip", "PNG32:-").stdout


def cover_input(source):
    max_bytes = 8 * 1024 * 1024
    with os.fdopen(os.open(source, os.O_RDONLY | os.O_NONBLOCK), "rb") as handle:
        info = os.fstat(handle.fileno())
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= max_bytes:
            raise ValueError("Invalid cover size.")
        data = handle.read(max_bytes + 1)
    if len(data) > max_bytes:
        raise ValueError("Invalid cover size.")

    return data, cover_decoder(data)


def cover_decoder(data):
    # Only these raster decoders accept the image bytes on stdin.
    if data.startswith(b"\xff\xd8\xff"):
        return "JPEG:-[0]"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "PNG:-[0]"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return "GIF:-[0]"
    if data.startswith(b"RIFF") and data[8:12] == b"WEBP":
        return "WEBP:-[0]"
    raise ValueError("Unsupported cover format.")


def visualizer_swatches(pixels, limit=7):
    """Return observed sRGB pixels and their populations, including neutrals."""
    counts = Counter(pixels)
    if len(counts) <= limit:
        ranked = counts.most_common()
    else:
        # Choose representatives from occupied RGB cells. Weight distance by area
        # so solid backgrounds and distinct small details both earn a place.
        cells = {}
        for rgb, weight in counts.items():
            key = tuple(channel >> 4 for channel in rgb)
            cells.setdefault(key, Counter())[rgb] = weight
        samples = [cell.most_common(1)[0][0] for cell in cells.values()]
        weights = [cell.total() for cell in cells.values()]
        if len(samples) < limit:
            # A low-contrast photograph can fit in only one or two coarse cells.
            samples = list(counts)
            weights = list(counts.values())
        distance = [float("inf")] * len(samples)
        cluster = [0] * len(samples)
        chosen = []
        best = max(range(len(samples)), key=weights.__getitem__)
        for index in range(min(limit, len(samples))):
            center = samples[best]
            chosen.append(center)
            for i, (r, g, b) in enumerate(samples):
                delta = 2 * (r - center[0]) ** 2 + 4 * (g - center[1]) ** 2 + (b - center[2]) ** 2
                if delta < distance[i]:
                    distance[i], cluster[i] = delta, index
            best = max(range(len(samples)), key=lambda i: distance[i] * weights[i])
        totals = Counter()
        for i, weight in enumerate(weights):
            totals[chosen[cluster[i]]] += weight
        ranked = totals.most_common()

    return [{"color": "#{:02x}{:02x}{:02x}".format(*rgb), "weight": weight}
            for rgb, weight in ranked]


def ranked_swatches(pixels, count):
    # The standalone player has already decoded the artwork. A missing
    # library or failed quantizer must not discard a usable cover.
    if shutil.which("magick"):
        source = bytes(channel for pixel in pixels for channel in pixel)
        try:
            output = magick(source, "-size", f"{len(pixels)}x1", "-depth", "8", "RGB:-",
                            "-colorspace", "sRGB", "+dither", "-colors", str(count),
                            "-depth", "8", "RGB:-").stdout
            if len(output) == len(source):
                population = Counter(zip(output[::3], output[1::3], output[2::3]))
                return [(frequency, rgb) for rgb, frequency in population.most_common()]
        except (OSError, subprocess.SubprocessError):
            pass

    # Group similar RGB values and average the original colors in each bin.
    bins = {}
    for rgb in pixels:
        key = tuple(channel >> 5 for channel in rgb)
        n, r, g, b = bins.get(key, (0, 0, 0, 0))
        bins[key] = n + 1, r + rgb[0], g + rgb[1], b + rgb[2]
    return [(n, (round(r / n), round(g / n), round(b / n)))
            for n, r, g, b in sorted(bins.values(), reverse=True)[:count]]


def swatch_coordinates(rgb):
    hue, lightness, saturation = colorsys.rgb_to_hls(*(channel / 255 for channel in rgb))
    angle = hue * math.tau
    chroma = saturation * (1 - abs(2 * lightness - 1))
    return (math.cos(angle) * chroma, math.sin(angle) * chroma, lightness * 0.42)


def hue_swatches(pixels):
    # Tally each hue family independently. Whole-image quantization can
    # blend a small colored area into one of the dominant swatches.
    totals = {}
    for rgb in pixels:
        if max(rgb) - min(rgb) < 22:
            continue
        hue, _, _ = colorsys.rgb_to_hls(*(channel / 255 for channel in rgb))
        slot = round(hue * 24) % 24
        count, red, green, blue = totals.get(slot, (0, 0, 0, 0))
        totals[slot] = (count + 1, red + rgb[0], green + rgb[1], blue + rgb[2])
    return [(count, tuple(round(value / count) for value in (red, green, blue)))
            for count, red, green, blue in totals.values()
            if count >= max(5, len(pixels) * 0.007)]


def choose_art_swatches(ranked, vivid_ranked):
    # Keep secondary colors with a real presence in the cover. Hue counts
    # also preserve small details that the quantized image may merge.
    population = {}
    for count, rgb in ranked + vivid_ranked:
        population[tuple(rgb)] = max(count, population.get(tuple(rgb), 0))
    coordinates = {rgb: swatch_coordinates(rgb) for rgb in population}
    vivid = {tuple(rgb) for _, rgb in vivid_ranked}
    total = sum(count for count, _ in ranked)
    candidates = {rgb: count for rgb, count in population.items()
                  if count >= max(3, total * 0.008) or rgb in vivid}
    if not candidates:
        candidates[tuple(ranked[0][1])] = ranked[0][0]

    def color_strength(rgb):
        return math.hypot(*coordinates[rgb][:2])

    # Area leads the ranking. Give the most common chromatic family the
    # strongest roles even when a small detail is more saturated.
    chromatic = {tuple(rgb): count for count, rgb in vivid_ranked
                 if color_strength(tuple(rgb)) >= 0.075}
    primary_pool = chromatic or candidates
    primary = max(primary_pool, key=lambda rgb: (primary_pool[rgb], color_strength(rgb)))
    chosen = [primary]
    accents = [primary]
    colorful = color_strength(primary) >= 0.075

    def separation(rgb):
        if not colorful:
            return min(math.dist(coordinates[rgb], coordinates[other]) for other in accents)
        x, y, _ = coordinates[rgb]
        hue = math.atan2(y, x)
        return min(abs(math.remainder(hue - math.atan2(coordinates[other][1],
                                                       coordinates[other][0]), math.tau))
                   for other in accents)

    minimum_gap = math.radians(21) if colorful else 0.075
    for _ in range(4):
        remaining = [rgb for rgb in candidates if rgb not in chosen
                     and (not colorful or color_strength(rgb) >= 0.075)
                     and separation(rgb) >= minimum_gap]
        if not remaining:
            break
        next_color = max(remaining, key=lambda rgb: (chromatic.get(rgb, candidates[rgb])
                         * (1 if rgb in chromatic else 0.58))
                         * (0.78 + 0.22 * min(1, separation(rgb))))
        chosen.append(next_color)
        accents.append(next_color)

    def unused_or(options, fallback):
        options = [rgb for rgb in options if rgb not in chosen]
        if not options:
            return fallback
        chosen.append(options[0])
        return options[0]

    # Prefer common colors for the dark surfaces and a light, low-chroma
    # swatch for the title. Each takes its own sample where the art allows.
    material = [tuple(rgb) for count, rgb in ranked if count >= max(2, total * 0.012)]
    light_ink = sorted(material, key=lambda rgb: luminance(rgb) - color_strength(rgb) * 0.48,
                       reverse=True)
    text = unused_or(light_ink, light_ink[0] if light_ink else primary)
    dominant = tuple(ranked[0][1])
    base = unused_or([rgb for rgb in material if color_strength(rgb) >= 0.08],
                     dominant if color_strength(dominant) >= 0.08 else primary)
    def surface_score(rgb):
        return (math.dist(coordinates[rgb], coordinates[base])
                * (0.10 + color_strength(rgb)) * population[rgb] ** 0.16)

    surface = unused_or(sorted(material, key=surface_score, reverse=True), accents[-1])
    return accents, base, surface, text


def cover_cache_dir():
    cache_root = Path(os.environ.get("XDG_RUNTIME_DIR") or os.environ.get("XDG_CACHE_HOME")
                      or Path.home() / ".cache")
    cache = cache_root / "micro-pandora-cover-backdrops"
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    cache_stat = cache.lstat()
    if cache.is_symlink() or cache_stat.st_uid != os.getuid() or cache_stat.st_mode & 0o077:
        return None
    return cache


def local_cover_key(url):
    uri = urlsplit(url)
    if uri.scheme != "file" or uri.netloc not in ("", "localhost"):
        return None, None
    source = Path(unquote(uri.path))
    if not source.is_absolute():
        return None, None
    source_stat = source.stat()
    if not stat.S_ISREG(source_stat.st_mode):
        return None, None
    signature = f"v5:{source}:{source_stat.st_dev}:{source_stat.st_ino}:{source_stat.st_mtime_ns}:{source_stat.st_size}"
    return source, hashlib.sha256(os.fsencode(signature)).hexdigest()


def prune_cache(cache, suffix, keep, exclude=None):
    pattern = re.compile(rf"[a-f0-9]{{64}}{re.escape(suffix)}$")
    entries = [entry for entry in cache.glob(f"*{suffix}")
               if entry != exclude and pattern.fullmatch(entry.name)]
    by_age = []
    for entry in entries:
        try:
            by_age.append((entry.stat().st_mtime_ns, entry))
        except FileNotFoundError:
            continue
    for _, stale in sorted(by_age, reverse=True)[keep:]:
        stale.unlink(missing_ok=True)


def cached_png(target):
    """Catch incomplete cache entries without decoding a full image on each hit."""
    try:
        info = target.lstat()
        if not stat.S_ISREG(info.st_mode) or not 57 <= info.st_size <= 8 * 1024 * 1024:
            return False
        with target.open("rb") as source:
            if source.read(16) != b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR":
                return False
            source.seek(-12, os.SEEK_END)
            return source.read(12) == b"\0\0\0\0IEND\xaeB\x60\x82"
    except OSError:
        return False


def cache_image(data, target):
    temporary = tempfile.NamedTemporaryFile(dir=target.parent, delete=False)
    try:
        with temporary:
            temporary.write(data)
        # Readers and concurrent renders can use the first complete file.
        try:
            os.link(temporary.name, target)
        except FileExistsError:
            if target.suffix == ".png" and not cached_png(target):
                os.replace(temporary.name, target)
    finally:
        Path(temporary.name).unlink(missing_ok=True)


def palette_from_rgba(rgba):
    if len(rgba) > 96 * 96 * 4 or len(rgba) % 4:
        return {}
    pixels = [(red, green, blue) for red, green, blue, alpha
              in zip(rgba[::4], rgba[1::4], rgba[2::4], rgba[3::4]) if alpha >= 128]
    if not pixels:
        return {}

    ranked = ranked_swatches(pixels, 18)
    vivid_ranked = hue_swatches(pixels)
    accents, base, surface, text_tone = choose_art_swatches(ranked, vivid_ranked)
    background = tint(accents[0] if vivid_ranked else base, 0.15, 0.65)
    background_alt = tint(surface, 0.21, 0.61)
    lightest_surface = max(luminance(background), luminance(background_alt))
    colors = {
        "background": background,
        "backgroundAlt": background_alt,
        "foreground": readable_tint(text_tone, lightest_surface, 94, 0.22, 7),
        "muted": readable_tint(text_tone, lightest_surface, 74, 0.30, 5.5),
    }
    # Leave grayscale and limited-palette art recognizable. These related
    # shades fill the remaining UI roles when the cover has fewer hues.
    roles = (("accent", 72, 0.84), ("accentAlt", 64, 0.82),
             ("volumeAccent", 63, 0.82), ("detailAccent", 59, 0.84),
             ("artAccent", 63, 0.82))
    for index, (role, lightness, saturation) in enumerate(roles):
        repeated = index >= len(accents)
        if repeated:
            lightness = (84, 76, 68, 61, 75)[index]
            saturation *= 0.65
        sample = accents[index % len(accents)]
        color = readable_tint(sample, lightest_surface, lightness, saturation, 5.5)
        while color in colors.values() and lightness < 94:
            lightness += 2
            color = readable_tint(sample, lightest_surface, lightness, saturation, 5.5)
        colors[role] = color

    result = {role: "#{:02x}{:02x}{:02x}".format(*rgb) for role, rgb in colors.items()}
    result["swatches"] = visualizer_swatches(pixels, limit=7)
    return result


def extract_art_palette(url, original=None):
    if not url.startswith("file://"):
        return {}
    cache = None
    palette_file = None
    try:
        source, key = local_cover_key(url)
        if source is None:
            return {}
        try:
            cache = cover_cache_dir()
        except OSError:
            cache = None
        if cache is not None:
            palette_key = hashlib.sha256(("swatches-v2:" + key).encode("ascii")).hexdigest()
            palette_file = cache / (palette_key + ".palette.json")
            if palette_file.is_file():
                try:
                    cached = json.loads(palette_file.read_text(encoding="utf-8"))
                    if isinstance(cached, dict) and cached:
                        return cached
                except (OSError, ValueError):
                    pass
        data, decoder = (original, cover_decoder(original)) if original is not None else cover_input(source)
        if shutil.which("magick"):
            rgba = magick(data, decoder, "-auto-orient", "-colorspace", "sRGB",
                          "-sample", "96x96>", "-alpha", "on", "-depth", "8", "RGBA:-").stdout
        else:
            rgba = ffmpeg_image(data, decoder, sample=True)
        result = palette_from_rgba(rgba)
        if not result:
            return {}
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}

    if cache is not None and palette_file is not None:
        try:
            with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=cache, delete=False) as tmp:
                tmp_path = tmp.name
                json.dump(result, tmp, ensure_ascii=False)
                tmp.flush()
            os.replace(tmp_path, palette_file)
            prune_cache(cache, ".palette.json", 47, exclude=palette_file)
        except OSError:
            pass
    return result


def cover_backdrop_url(url):
    try:
        source, key = local_cover_key(url)
        if source is None:
            return ""
        cache = cover_cache_dir()
        if cache is None:
            return ""
        # Key the derivative by file identity so it follows replaced covers.
        backdrop_key = hashlib.sha256(f"{key}:gaussian-v3".encode("ascii")).hexdigest()
        use_magick = shutil.which("magick")
        suffix = ".backdrop.png"
        target = cache / (backdrop_key + suffix)
        if cached_png(target):
            return target.as_uri()

        if not use_magick and not shutil.which("ffmpeg"):
            # AlbumBackdrop already uses the original image in this case.
            return ""
        data, decoder = cover_input(source)
        # Portable ImageMagick can miss the artwork deadline on a loaded
        # Mac. Use the existing bounded, single-frame PNG decoder there.
        if not use_magick or (sys.platform == "darwin" and decoder == "PNG:-[0]" and shutil.which("ffmpeg")):
            cache_image(ffmpeg_image(data, decoder, blur=True), target)
            prune_cache(cache, suffix, 23, exclude=target)
            return target.as_uri()
        # Keep the whole working resolution and avoid JPEG blocks in gradients.
        rendered = magick(data, decoder, "-auto-orient", "-colorspace", "sRGB",
                          "-thumbnail", "960x960>", "-alpha", "off",
                          "-blur", "0x%[fx:max(1,min(w,h)*0.008)]", "-strip",
                          "-write", "PNG24:-", "-format", "%w %h", "info:fd:2")
        if not re.fullmatch(rb"[0-9]+ [0-9]+", rendered.stderr.strip()) or not rendered.stdout:
            return ""
        width, height = map(int, rendered.stderr.split())
        if min(width, height) < 1 or max(width, height) > 8 * min(width, height):
            return ""
        cache_image(rendered.stdout, target)
        prune_cache(cache, suffix, 23, exclude=target)
        return target.as_uri()
    except (OSError, ValueError, subprocess.SubprocessError):
        return ""


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Expected a local cover URL")
    print(json.dumps(extract_art_palette(sys.argv[1])))
