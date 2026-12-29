import colorsys
import importlib.machinery
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import unquote, urlsplit
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import cover_art


def write_cover(path, width, height, background, patches=()):
    command = ["magick", "-size", f"{width}x{height}", "xc:" + background]
    for color, (left, top, right, bottom) in patches:
        command += ["-fill", color, "-draw", f"rectangle {left},{top} {right - 1},{bottom - 1}"]
    subprocess.run([*command, str(path)], check=True)


class AlbumPaletteTests(unittest.TestCase):
    def test_colorful_album_uses_seven_source_swatches_and_keeps_labels_readable(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "seven.png"
            source = ["#dc3348", "#f6b329", "#64b83f", "#2396d0",
                      "#7948b0", "#31414c", "#efe6d4"]
            write_cover(cover, 84, 84, source[0], [
                (value, (index * 12, 0, (index + 1) * 12, 84))
                for index, value in enumerate(source)
            ])
            palette = cover_art.extract_art_palette(cover.as_uri())

        raw = [(1008, tuple(bytes.fromhex(value[1:]))) for value in source]
        accents, base, surface, text = cover_art.choose_art_swatches(raw, raw[:5])
        self.assertEqual(len(set([*accents, base, surface, text])), 7)
        roles = ("accent", "accentAlt", "volumeAccent", "detailAccent", "artAccent")
        self.assertEqual(len({palette[role] for role in roles}), len(roles))
        hues = [colorsys.rgb_to_hls(*(value / 255 for value in bytes.fromhex(palette[role][1:])))[0]
                for role in roles]
        for index, hue in enumerate(hues):
            self.assertTrue(all(min(abs(hue - other), 1 - abs(hue - other)) >= 0.053
                                for other in hues[:index]))
        surface_luminance = max(cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
                                for role in ("background", "backgroundAlt"))
        for role in (*roles, "foreground", "muted"):
            ink = cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
            self.assertGreaterEqual((ink + 0.05) / (surface_luminance + 0.05), 5.5, role)

    def test_monochrome_art_keeps_its_neutral_palette(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "gray.png"
            write_cover(cover, 20, 20, "#ebebeb")
            palette = cover_art.extract_art_palette(cover.as_uri())

        self.assertTrue(all(len(set(bytes.fromhex(value[1:]))) == 1
                            for role, value in palette.items() if role != "swatches"))

    def test_the_most_prevalent_hue_leads_the_palette(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "prominent.png"
            write_cover(cover, 96, 96, "#527f9a", [
                ("#f01e54", (75, 0, 96, 96)), ("#f2a21c", (60, 0, 75, 96)),
                ("#53a633", (51, 0, 60, 96)), ("#8d52aa", (45, 0, 51, 96)),
            ])
            palette = cover_art.extract_art_palette(cover.as_uri())

        for role in ("background", "accent"):
            red, green, blue = bytes.fromhex(palette[role][1:])
            self.assertLess(red, green)
            self.assertLess(green, blue)
        self.assertTrue(len({palette[role] for role in
                             ("accent", "accentAlt", "volumeAccent", "detailAccent", "artAccent")}) == 5)
        self.assertEqual(palette["swatches"], [
            {"color": color, "weight": width * 96} for color, width in
            [("#527f9a", 45), ("#f01e54", 21), ("#f2a21c", 15), ("#53a633", 9), ("#8d52aa", 6)]
        ])

    def test_large_art_samples_real_pixels_without_blending_boundaries(self):
        colors = ["#{:02x}{:02x}{:02x}".format(i * 17, 255 - i * 17, i * 9) for i in range(16)]
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "stripes.png"
            write_cover(cover, 647, 585, colors[0], [
                (c, (i * 40, 0, (i + 1) * 40, 585)) for i, c in enumerate(colors)])
            swatches = cover_art.extract_art_palette(cover.as_uri())["swatches"]
        self.assertEqual(len(swatches), 7)
        self.assertTrue({s["color"] for s in swatches} <= set(colors))
        self.assertEqual(sum(s["weight"] for s in swatches), 96 * 87)

    def test_visualizer_swatches_preserve_area_and_charcoal(self):
        pixels = [(0, 0, 0)] * 65 + [(20, 200, 60)] * 25 + [(255, 140, 0)] * 10
        self.assertEqual(cover_art.visualizer_swatches(pixels), [
            {"color": "#000000", "weight": 65},
            {"color": "#14c83c", "weight": 25},
            {"color": "#ff8c00", "weight": 10},
        ])

    def test_photo_clusters_are_source_pixels_and_preserve_nearby_shades(self):
        pixels = [(100 + i % 10, 100 + i // 10, 100) for i in range(70)]
        swatches = cover_art.visualizer_swatches(pixels)
        self.assertEqual(len(swatches), 7)
        self.assertTrue(all(tuple(bytes.fromhex(s["color"][1:])) in pixels for s in swatches))
        self.assertEqual(sum(s["weight"] for s in swatches), len(pixels))

    def test_sparse_accent_colors_survive_a_white_cover(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "cover with spaces.png"
            write_cover(cover, 96, 96, "white", [
                ("#eb459c", (16, 16, 28, 35)), ("#29d8f0", (48, 16, 64, 35)),
            ])

            palette = cover_art.extract_art_palette(cover.as_uri())

        accents = [tuple(bytes.fromhex(palette[role][1:])) for role in ("accent", "accentAlt")]
        self.assertTrue(any(red > green and red > blue for red, green, blue in accents))
        self.assertTrue(any(red < green and red < blue for red, green, blue in accents))
        lightest = max(cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
                       for role in ("background", "backgroundAlt"))
        for role, minimum in (("foreground", 7), ("muted", 5.5), ("accent", 5.5), ("accentAlt", 5.5)):
            light = cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
            self.assertGreaterEqual((light + 0.05) / (lightest + 0.05), minimum)

    def test_covers_missing_or_outside_the_local_cache_fall_back(self):
        self.assertEqual(cover_art.extract_art_palette("file:///nonexistent-test-cover.png"), {})
        self.assertEqual(cover_art.extract_art_palette("https://example.invalid/cover.png"), {})
        self.assertEqual(cover_art.extract_art_palette("file://elsewhere/cover.png"), {})

    def test_cover_processing_rejects_non_raster_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "cover.png"
            cover.write_text('<svg xmlns="http://www.w3.org/2000/svg"/>')
            with patch.object(cover_art, "magick", side_effect=AssertionError("unexpected decoder")):
                self.assertEqual(cover_art.extract_art_palette(cover.as_uri()), {})
                self.assertEqual(cover_art.cover_backdrop_url(cover.as_uri()), "")

    def test_blur_tracks_the_scaled_short_side(self):
        import struct
        from subprocess import CompletedProcess
        header = b"\x89PNG\r\n\x1a\n" + b"\0" * 8
        for width, height, expected in ((1500, 1000, 5.12), (1000, 1500, 5.12), (500, 500, 4.0)):
            body = header + struct.pack(">II", width, height)
            output = header + struct.pack(">II", 640, 640)
            with patch("cover_art.subprocess.run", return_value=CompletedProcess([], 0, output)) as run:
                cover_art.ffmpeg_image(body, "PNG:-[0]", blur=True)
                arguments = run.call_args.args[0]
                self.assertIn(f"gblur=sigma={expected}:", arguments[arguments.index("-vf") + 1])

    def test_backdrop_preserves_detail_in_the_source_at_display_resolution(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "album with spaces.png"
            write_cover(source, 1500, 1000, "#101d4b", [("#f09449", (600, 0, 1500, 1000))])
            with patch.dict(os.environ, {"XDG_RUNTIME_DIR": tmp}):
                url = cover_art.cover_backdrop_url(source.as_uri())
                self.assertTrue(url.startswith(Path(tmp).as_uri()))
                self.assertEqual(cover_art.cover_backdrop_url(source.as_uri()), url)
                image_path = unquote(urlsplit(url).path)
                sample = " ".join(f"%[fx:round(255*p{{{x},320}}.r)]" for x in (250, 375, 380, 387, 392, 600))
                size, *samples = subprocess.check_output(
                    ["magick", image_path, "-format", "%wx%h " + sample, "info:"], text=True,
                ).split()
                left, *transition, right = map(int, samples)
                self.assertEqual(size, "960x640")
                self.assertLess(left, 30)
                self.assertGreater(right, 220)
                self.assertEqual(transition, sorted(set(transition)))
                self.assertLess(transition[0], 35)
                self.assertGreater(transition[-1], 225)
                write_cover(source, 1500, 1000, "#f09449", [("#101d4b", (900, 0, 1500, 1000))])
                self.assertNotEqual(cover_art.cover_backdrop_url(source.as_uri()), url)
                self.assertEqual(cover_art.cover_backdrop_url("https://example.invalid/art"), "")


class PinTests(unittest.TestCase):
    def test_pins_are_private_and_a_corrupt_file_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / ".config/omarchy/micro-pandora-native-pins.json"
            command = [ROOT / "helpers/pins_store.py", "--native"]
            env = {**os.environ, "HOME": tmp}

            def change(number, pinned):
                pin = {"id": f"ST:{number}", "path": f"ST:{number}", "name": f"Station {number}"}
                return subprocess.run(command, input=json.dumps(dict(pin, pinned=pinned)), env=env,
                                      text=True, capture_output=True, timeout=5)

            self.assertEqual(change(1, True).returncode, 0)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            change(2, True)
            self.assertEqual(len(json.loads(change(1, True).stdout)["pins"]), 2)
            remaining = json.loads(change(1, False).stdout)["pins"]
            self.assertEqual([p["path"] for p in remaining], ["ST:2"])
            self.assertEqual(json.loads(path.read_text()), remaining)
            path.write_text("unreadable")
            result = change(3, True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("was not replaced", result.stderr)
            self.assertEqual(path.read_text(), "unreadable")


class DependencyTests(unittest.TestCase):
    def test_only_python_and_ffmpeg_are_needed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            check = ROOT / "helpers/setup-deps"
            env = {"PATH": tmp, "HOME": tmp}
            (root / "bash").symlink_to(shutil.which("bash"))
            for package, program in (("python", "python3"), ("ffmpeg", "ffmpeg")):
                status = subprocess.check_output([check, "--check"], env=env)
                self.assertEqual(json.loads(status)["missing"], [package])
                required = subprocess.run([check, "--require"], env=env, capture_output=True)
                self.assertEqual(required.returncode, 1)
                (root / program).symlink_to(shutil.which(program))
            self.assertEqual(json.loads(subprocess.check_output([check], env=env))["missing"], [])
            subprocess.run([check, "--require"], env=env, check=True)


class LauncherTests(unittest.TestCase):
    def test_launcher_install_is_idempotent_and_uses_the_app_icon(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = {**os.environ, "XDG_DATA_HOME": tmp}
            arguments = [ROOT / "helpers/setup-deps", "--launcher"]
            subprocess.run(arguments, env=env, check=True)
            entry = Path(tmp) / "applications/io.github.micro23.MicroPandora.desktop"
            modified = entry.stat().st_mtime_ns
            subprocess.run(arguments, env=env, check=True)
            self.assertEqual(entry.stat().st_mtime_ns, modified)
            self.assertIn("openFromLauncher", entry.read_text())
            icon = Path(tmp) / "icons/hicolor/256x256/apps/io.github.micro23.MicroPandora.png"
            self.assertTrue(icon.is_file())

    def test_launcher_preserves_custom_entries_and_migrates_only_the_stock_legacy_entry(self):
        with tempfile.TemporaryDirectory() as tmp:
            data = Path(tmp)
            env = {**os.environ, "XDG_DATA_HOME": tmp}
            entry = data / "applications/io.github.micro23.MicroPandora.desktop"
            entry.parent.mkdir()
            stock = (ROOT / "helpers" / entry.name).read_text()
            legacy = stock.replace("io.github.micro23.micro-pandora.player",
                                   "io.github.dankestrick.omapandora.player")
            customized = legacy.replace("Name=Micro-Pandora", "Name=My station launcher")
            entry.write_text(customized)

            arguments = [ROOT / "helpers/setup-deps", "--launcher"]
            subprocess.run(arguments, env=env, check=True)
            self.assertEqual(entry.read_text(), customized)

            entry.write_text(legacy)
            subprocess.run(arguments, env=env, check=True)
            self.assertEqual(entry.read_text(), stock)


class VisualizerRouteTests(unittest.TestCase):
    def test_stock_ffmpeg_spectrum_separates_tones_and_ignores_silence(self):
        loader = importlib.machinery.SourceFileLoader("spectrum_feed", str(ROOT / "helpers/spectrum-feed"))
        spec = importlib.util.spec_from_loader(loader.name, loader)
        spectrum = importlib.util.module_from_spec(spec)
        loader.exec_module(spectrum)

        def capture(source):
            frames = subprocess.check_output([
                "ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", source,
                "-filter_complex", spectrum.FILTER, "-threads", "1", "-f", "rawvideo", "pipe:1",
            ], timeout=10)
            self.assertGreaterEqual(len(frames), spectrum.FRAME_BYTES)
            return spectrum.levels(frames[-spectrum.FRAME_BYTES:])

        low = capture(f"sine=f=100:r={spectrum.RATE}:d=0.25")
        high = capture(f"sine=f=1200:r={spectrum.RATE}:d=0.25")
        silence = capture(f"anullsrc=r={spectrum.RATE}:cl=mono:d=0.25")
        self.assertEqual(len(low), 56)
        self.assertGreater(max(low), 0)
        self.assertGreater(max(high), 0)
        self.assertLess(low.index(max(low)), high.index(max(high)))
        self.assertEqual(silence, [0] * 56)
        # Opposite-polarity stereo cancels on a mono downmix.
        stereo = capture("aevalsrc=0.1*sin(2*PI*8000*t)|-0.1*sin(2*PI*8000*t):s=32000:d=0.25")
        self.assertGreater(max(stereo[45:]), 25)
        mixed = capture("aevalsrc=0.32*sin(2*PI*64*t)+0.08*sin(2*PI*750*t)+0.035*sin(2*PI*6500*t):s=32000:d=0.4")
        for start, stop in [(0, 18), (18, 42), (42, 56)]:
            self.assertGreater(max(mixed[start:stop]), 20)

    def test_visualizer_rejects_process_ids_as_native_stream_names(self):
        result = subprocess.run([ROOT / "helpers/audio-monitor", "--stream-monitor", "4567"],
                                capture_output=True)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, b"")
        self.assertEqual(result.stderr, b"")


class LyricsHelperTests(unittest.TestCase):
    def test_superseded_queries_and_expired_budgets_do_not_start_new_requests(self):
        loader = importlib.machinery.SourceFileLoader("lyrics", str(ROOT / "helpers/lyrics"))
        lyrics = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
        loader.exec_module(lyrics)
        now, current, calls = 0, True, []
        request = lyrics.bounded_request(lambda: current, clock=lambda: now,
                                         transport=lambda url, timeout: calls.append(timeout))
        request("first")
        now = 7.5
        request("last")
        current = False
        with self.assertRaises(TimeoutError):
            request("superseded")
        current, now = True, 8
        with self.assertRaises(TimeoutError):
            request("expired")
        self.assertEqual(calls, [4, .5])

    def _run_lyrics(self, args, responses):
        loader = importlib.machinery.SourceFileLoader("lyrics", str(ROOT / "helpers/lyrics"))
        lyrics = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
        loader.exec_module(lyrics)
        urls = []

        def request(url):
            urls.append(url)
            for needle, body in responses.items():
                if needle in url:
                    if body == "transport failure":
                        raise OSError
                    return body
            return []

        with patch("sys.stdout", new_callable=io.StringIO) as output, patch("sys.stderr", io.StringIO()):
            code = lyrics.main(args, request=request)
            if code:
                raise subprocess.CalledProcessError(code, ["lyrics", *args])
            return output.getvalue(), urls

    def test_lyrics_prefers_requested_recording_and_collaboration(self):
        def candidate(title, artist, label):
            return {"artistName": artist, "trackName": title, "duration": 180,
                    "syncedLyrics": "\n".join(f"[00:0{i}.00]{label}" for i in range(1, 8))}
        rows = [candidate("Alive", "A & B", "studio"),
                candidate("Alive (Live)", "A", "solo"),
                candidate("Alive (Live)", "A & B", "duet")]
        out, _ = self._run_lyrics(["A & B", "Alive (Live)", "", "180"], {"/api/search?": rows})
        self.assertIn("duet", out)
        self.assertNotIn("studio", out)

    def test_recording_year_and_incompatible_takes(self):
        def row(name, tag):
            return {"artistName": "Singer", "trackName": name, "duration": 201,
                    "syncedLyrics": ("[00:01.00]" + tag + "\n") * 6}
        def find(title, *rows):
            return self._run_lyrics(["Singer", title, "", "201"], {"/api/search?": list(rows)})[0]
        self.assertIn("correct", find("Signal (2021 Remaster)", row("Signal (1999 Remaster)", "old"),
                                      row("Signal (Remastered 2021)", "correct")))
        self.assertEqual(find("Signal", row("Signal (Karaoke)", "wrong")), "")
        self.assertEqual(find("Signal (Live)", row("Signal", "studio")), "")
        self.assertIn("normal", find("Alive", row("Alive", "normal")))

    def test_lyrics_cancel_during_response(self):
        loader = importlib.machinery.SourceFileLoader("lyrics", str(ROOT / "helpers/lyrics"))
        lyrics = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
        loader.exec_module(lyrics)
        stream = io.BytesIO(b"x" * 50000)
        with self.assertRaises(TimeoutError):
            lyrics.read_response(stream, lambda: stream.tell() == 0)
        self.assertEqual(stream.tell(), 16384)

    def test_network_failure_is_not_reported_as_missing_lyrics(self):
        with self.assertRaises(subprocess.CalledProcessError) as err:
            self._run_lyrics(["Artist", "Title"], {"/api/get": "transport failure"})
        self.assertEqual(err.exception.returncode, 1)

    def test_bad_results_do_not_break_lyrics_search(self):
        lrc = "[00:01.00]Line\n" * 6
        out, urls = self._run_lyrics(["AC/DC", "曲 & Title"], {
            "/api/search?": [None, {"duration": {}, "syncedLyrics": lrc},
                             {"syncedLyrics": lrc + "a" * 200001},
                             {"trackName": "Clean\rTitle", "syncedLyrics": lrc}]})
        self.assertIn("Clean Title", out)
        self.assertIn("AC%2FDC", urls[0])
        self.assertIn("%E6%9B%B2%20%26%20Title", urls[0])

    def test_lyrics_skips_junk_and_falls_back_to_primary_artist_and_clean_title(self):
        good_lrc = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 8))
        responses = {
            "/api/get?": {},
            "artist_name=Eminem%2C%20Jack%20Harlow%20%26%20Cordae": [
                {"trackName": "Killer", "artistName": "Eminem", "duration": 236, "syncedLyrics": "[00:00.00]probe"},
            ],
            "artist_name=Eminem&track_name=Killer": [
                {"trackName": "Killer", "artistName": "Eminem", "duration": 236, "instrumental": True, "syncedLyrics": good_lrc},
                {"trackName": "Killer", "artistName": "Eminem", "duration": 236, "syncedLyrics": good_lrc},
            ],
        }
        out, urls = self._run_lyrics(
            ["Eminem, Jack Harlow & Cordae", "Killer (Remix) Album Version", "Music To Be Murdered By", "236"],
            responses,
        )
        self.assertIn("#match\tKiller\tEminem\t", out)
        self.assertIn("[00:07.00]Line 7", out)
        self.assertTrue(any("artist_name=Eminem&track_name=Killer" in u for u in urls))

    def test_lyrics_falls_back_to_full_text_search_with_artist_and_duration_filter(self):
        good_lrc = "\n".join(f"[00:1{i}.00]Word {i}" for i in range(1, 8))
        responses = {
            "/api/search?q=": [
                {"trackName": "Living Proof", "artistName": "Someone Else", "duration": 235, "syncedLyrics": good_lrc},
                {"trackName": "Living Proof", "artistName": "Bad Meets Evil", "duration": 500, "syncedLyrics": good_lrc},
                {"trackName": "Living Proof", "artistName": "Bad Meets Evil", "duration": 235, "albumName": "Hell", "syncedLyrics": good_lrc},
            ],
        }
        out, _ = self._run_lyrics(["Bad Meets Evil", "Living Proof Album Version", "", "235"], responses)
        self.assertIn("#match\tLiving Proof\tBad Meets Evil\tHell", out)
        self.assertIn("[00:17.00]Word 7", out)

    def test_lyrics_reject_another_song_by_the_same_artist(self):
        other = {"artistName": "Artist", "trackName": "Previous song", "albumName": "Album",
                 "duration": 200, "syncedLyrics": "[00:01.00]Old words\n" * 6}
        out, _ = self._run_lyrics(["Artist", "Instrumental", "Album", "200"], {"/api/search?": [other]})
        self.assertEqual(out, "")

    def test_lyrics_promotes_word_timestamps_only_for_the_same_recording(self):
        plain = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        word_timed = "\n".join(f"[00:0{i}.00]<00:0{i}.00>Line <00:0{i}.40>{i}" for i in range(1, 7))
        exact = {"trackName": "Fast Verse", "artistName": "Artist",
                 "albumName": "Record", "duration": 175, "syncedLyrics": plain}
        different = {**exact, "albumName": "Live", "syncedLyrics": word_timed}
        same = {**exact, "syncedLyrics": word_timed}
        live = {**same, "trackName": "Fast Verse (Live)"}
        responses = {"/api/get?": exact, "/api/search?": [different, live]}
        args = ["Artist", "Fast Verse", "Record", "175"]
        out, _ = self._run_lyrics(args, responses)
        self.assertNotIn("<00:01.00>", out)
        responses["/api/search?"].append(same)
        out, _ = self._run_lyrics(args, responses)
        self.assertIn("<00:01.00>", out)

    def test_enhancement_must_follow_the_same_lyrics_and_recording_clock(self):
        plain = "\n".join(f"[00:{i:02}]春の歌 {i}" for i in range(1, 9))
        def enhanced(shift=0, tail=0.5, label="春の歌"):
            return "\n".join(f"[00:{i+shift:02}]<00:{i+shift:02}>{label} "
                             f"<00:{i+shift+tail:05.2f}>{i}" for i in range(1, 9))
        exact = {"trackName": "春", "artistName": "Artist", "albumName": "Album",
                 "duration": 120, "syncedLyrics": plain}
        args = ["Artist", "春", "Album", "120"]
        for lyrics in (enhanced(shift=7), enhanced(tail=-0.3), enhanced(tail=8),
                       enhanced(label="違う歌"), enhanced(tail=0)):
            with self.subTest(lyrics=lyrics):
                text, _ = self._run_lyrics(args, {"/api/get?": exact,
                    "/api/search?": [{**exact, "syncedLyrics": lyrics}]})
                self.assertIn(plain, text)
        shifted = "[offset:+1000]\n" + enhanced(shift=1)
        text, _ = self._run_lyrics(args, {"/api/get?": exact,
            "/api/search?": [{**exact, "syncedLyrics": shifted}]})
        self.assertIn(shifted, text)
        repeated_plain = "\n".join(f"[00:{i:02}][00:{i+20:02}]Chorus {i}" for i in range(1, 7))
        repeated_words = "\n".join(f"[00:{i:02}][00:{i+20:02}]<00:{i:02}>Chorus <00:{i:02}.5>{i}"
                                   for i in range(1, 7))
        text, _ = self._run_lyrics(args, {"/api/get?": {**exact, "syncedLyrics": repeated_plain},
            "/api/search?": [{**exact, "syncedLyrics": repeated_words}]})
        self.assertIn(repeated_words, text)

    def test_lyrics_keeps_recording_qualifiers_when_upgrading_word_timing(self):
        plain = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        enhanced = "\n".join(f"[00:0{i}.00]<00:0{i}.00>Line <00:0{i}.40>{i}" for i in range(1, 7))
        exact = {"trackName": "Suite (Part I)", "artistName": "Artist",
                 "albumName": "Record [Disc 1]", "duration": 175, "syncedLyrics": plain}
        args = ["Artist", "Suite (Part I)", "Record [Disc 1]", "175"]
        responses = {"/api/get?": exact, "/api/search?": [
            {**exact, "trackName": "Suite (Part II)", "syncedLyrics": enhanced},
            {**exact, "albumName": "Record [Disc 2]", "syncedLyrics": enhanced},
        ]}
        out, _ = self._run_lyrics(args, responses)
        self.assertIn(plain, out)
        responses["/api/search?"].append({**exact, "trackName": "SUITE (PART I)", "syncedLyrics": enhanced})
        out, _ = self._run_lyrics(args, responses)
        self.assertIn(enhanced, out)

    def test_lyrics_preserves_non_latin_titles_and_albums_when_matching_word_timing(self):
        plain = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        enhanced = "\n".join(f"[00:0{i}.00]<00:0{i}.00>Line <00:0{i}.40>{i}" for i in range(1, 7))
        exact = {"trackName": "दिन", "artistName": "歌手", "albumName": "夏",
                 "duration": 175, "syncedLyrics": plain}
        responses = {"/api/get?": exact, "/api/search?": [
            {**exact, "trackName": "दीन", "syncedLyrics": enhanced},
            {**exact, "albumName": "冬", "syncedLyrics": enhanced},
        ]}
        args = ["歌手", "दिन", "夏", "175"]
        out, _ = self._run_lyrics(args, responses)
        self.assertIn(plain, out)
        responses["/api/search?"].append({**exact, "syncedLyrics": enhanced})
        out, _ = self._run_lyrics(args, responses)
        self.assertIn(enhanced, out)

    def test_lyrics_skips_malformed_search_rows_without_losing_valid_results(self):
        lrc = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        valid = {"trackName": "Song", "artistName": "Artist", "duration": 175, "syncedLyrics": lrc}
        responses = {"/api/search?artist_name=": [
            "unexpected", {**valid, "syncedLyrics": []}, {**valid, "duration": "unknown"},
            {**valid, "syncedLyrics": lrc + "\ud800"}, {**valid, "albumName": "\ud800"}, valid,
        ]}
        out, urls = self._run_lyrics(["Artist", "Song", "", "175"], responses)
        self.assertEqual(out, "#match\tSong\tArtist\t\t175\n" + lrc)
        self.assertEqual(len(urls), 2)

    def test_lyrics_rejects_incomplete_timestamps_and_keeps_parseable_lines(self):
        plain = "\n".join(f"[00:0{i}]Line {i}" for i in range(1, 7))
        valid = {"trackName": "Song", "artistName": "Artist", "albumName": "Record",
                 "duration": 175, "syncedLyrics": plain}
        broken_lines = {**valid, "syncedLyrics": plain.replace("]", "")}
        broken_words = {**valid, "syncedLyrics": plain.replace("Line", "<00:01 Broken")}
        args = ["Artist", "Song", "Record", "175"]
        out, _ = self._run_lyrics(args, {"/api/get?": broken_lines, "/api/search?": [broken_lines, valid]})
        self.assertIn(plain, out)
        out, _ = self._run_lyrics(args, {"/api/get?": valid, "/api/search?": [broken_words]})
        self.assertIn(plain, out)

    def test_lyrics_prefers_studio_album_and_elrc_over_karaoke_and_live(self):
        plain_lrc = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        elrc_lrc = "\n".join(f"[00:0{i}.00] <00:0{i}.10> Line <00:0{i}.40> {i}" for i in range(1, 9))
        responses = {
            "/api/get?": {},
            "/api/search?artist_name=": [
                {"trackName": "September (Karaoke Version)", "artistName": "Earth, Wind & Fire", "albumName": "Karaoke Hits", "duration": 215, "syncedLyrics": plain_lrc},
                {"trackName": "September (Live)", "artistName": "Earth, Wind & Fire", "albumName": "Live at Budokan", "duration": 215, "syncedLyrics": plain_lrc},
                {"trackName": "September", "artistName": "Earth, Wind & Fire", "albumName": "Best of Earth, Wind & Fire", "duration": 170, "syncedLyrics": plain_lrc},
                {"trackName": "September", "artistName": "Earth, Wind & Fire", "albumName": "The Best of Earth, Wind & Fire Vol. 1", "duration": 215, "syncedLyrics": elrc_lrc},
            ],
        }
        out, _ = self._run_lyrics(
            ["Earth, Wind & Fire", "September (2014 Remaster)", "The Best of Earth, Wind & Fire Vol. 1", "215"],
            responses,
        )
        self.assertIn("#match\tSeptember\tEarth, Wind & Fire\tThe Best of Earth, Wind & Fire Vol. 1\t215", out)
        self.assertIn("<00:01.10>", out)

    def test_lyrics_full_text_search_keeps_ampersand_band_name(self):
        good_lrc = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        responses = {
            "/api/search?q=": [
                {"trackName": "September", "artistName": "Earth, Wind & Fire", "albumName": "Greatest Hits", "duration": 215, "syncedLyrics": good_lrc},
            ],
        }
        out, urls = self._run_lyrics(["Earth, Wind & Fire", "September", "", "215"], responses)
        self.assertIn("#match\tSeptember\tEarth, Wind & Fire\tGreatest Hits\t215", out)
        self.assertTrue(any("Earth" in u and "Wind" in u and "Fire" in u for u in urls))


class PaletteCacheTests(unittest.TestCase):
    def test_palette_cache_hits_and_invalidates_when_cover_changes(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "cover.png"
            write_cover(cover, 64, 64, "#cc3344")
            with patch.dict(os.environ, {"XDG_RUNTIME_DIR": tmp}):
                first = cover_art.extract_art_palette(cover.as_uri())
                self.assertTrue(first)
                cached_files = list((Path(tmp) / "micro-pandora-cover-backdrops").glob("*.palette.json"))
                self.assertEqual(len(cached_files), 1)
                with patch.object(cover_art, "ranked_swatches", side_effect=AssertionError("should hit cache")):
                    second = cover_art.extract_art_palette(cover.as_uri())
                self.assertEqual(first, second)
                write_cover(cover, 64, 64, "#2277cc")
                third = cover_art.extract_art_palette(cover.as_uri())
                self.assertNotEqual(first["accent"], third["accent"])
