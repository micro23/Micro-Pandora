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
import time
from types import SimpleNamespace
import unittest
from urllib.parse import unquote, urlsplit
from unittest.mock import Mock, call, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import cover_art

loader = importlib.machinery.SourceFileLoader("pithosctl", str(ROOT / "helpers/pithosctl"))
spec = importlib.util.spec_from_loader(loader.name, loader)
pithosctl = importlib.util.module_from_spec(spec)
loader.exec_module(pithosctl)


def write_cover(path, width, height, background, patches=()):
    command = ["magick", "-size", f"{width}x{height}", "xc:" + background]
    for color, (left, top, right, bottom) in patches:
        command += ["-fill", color, "-draw", f"rectangle {left},{top} {right - 1},{bottom - 1}"]
    subprocess.run([*command, str(path)], check=True)


class PlaybackPollingTests(unittest.TestCase):
    def test_light_poll_reuses_art_and_skips_playlist_listing(self):
        metadata = {"mpris:artUrl": "file:///cover.jpg", "xesam:title": "Track"}
        calls = {
            pithosctl.PLAYER: {"Metadata": metadata},
            pithosctl.PLAYLISTS: {"ActivePlaylist": (True, ("/station", "Station", ""))},
        }
        with patch.object(pithosctl, "get_all", side_effect=lambda _, __, name: calls[name]), \
                patch.object(pithosctl, "call") as dbus, \
                patch.object(pithosctl, "cover_backdrop_url") as backdrop, \
                patch.object(pithosctl, "extract_art_palette") as palette:
            status = pithosctl.dump_status(None, "pithos", include_stations=False,
                                           known_art="file:///cover.jpg")
            self.assertEqual(status["stationName"], "Station")
            self.assertEqual(status["title"], "Track")
            self.assertNotIn("stations", status)
            self.assertNotIn("artPalette", status)
            dbus.assert_not_called()
            backdrop.assert_not_called()
            palette.assert_not_called()
            metadata["mpris:artUrl"] = "file:///next.jpg"
            pithosctl.dump_status(None, "pithos", include_stations=False, known_art="file:///cover.jpg")
            backdrop.assert_called_once_with("file:///next.jpg")
            palette.assert_called_once_with("file:///next.jpg")

    def test_station_listing_error_omits_stations_instead_of_clearing(self):
        calls = {
            pithosctl.PLAYER: {"Metadata": {}},
            pithosctl.ROOT: {"Identity": "Pithos"},
            pithosctl.PLAYLISTS: {},
        }
        with patch.object(pithosctl, "get_all", side_effect=lambda _, __, name: calls[name]), \
                patch.object(pithosctl, "call", side_effect=pithosctl.GLib.Error("not ready")), \
                patch.object(pithosctl, "cover_backdrop_url", return_value=""), \
                patch.object(pithosctl, "extract_art_palette", return_value={}):
            status = pithosctl.dump_status(None, "pithos", include_stations=True)
        self.assertTrue(status["connected"])
        self.assertNotIn("stations", status)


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
            palette = pithosctl.extract_art_palette(cover.as_uri())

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
            palette = pithosctl.extract_art_palette(cover.as_uri())

        self.assertTrue(all(len(set(bytes.fromhex(value[1:]))) == 1
                            for value in palette.values()))

    def test_the_most_prevalent_hue_leads_the_palette(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "prominent.png"
            write_cover(cover, 96, 96, "#527f9a", [
                ("#f01e54", (75, 0, 96, 96)), ("#f2a21c", (60, 0, 75, 96)),
                ("#53a633", (51, 0, 60, 96)), ("#8d52aa", (45, 0, 51, 96)),
            ])
            palette = pithosctl.extract_art_palette(cover.as_uri())

        for role in ("background", "accent"):
            red, green, blue = bytes.fromhex(palette[role][1:])
            self.assertLess(red, green)
            self.assertLess(green, blue)
        self.assertTrue(len({palette[role] for role in
                             ("accent", "accentAlt", "volumeAccent", "detailAccent", "artAccent")}) == 5)
        viz_swatches = [tuple(bytes.fromhex(palette[f"viz{i}"][1:])) for i in range(5)]
        self.assertTrue(all(len(set(rgb)) > 1 and max(rgb) - min(rgb) > 80 for rgb in viz_swatches))

    def test_sparse_accent_colors_survive_a_white_cover(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "cover with spaces.png"
            write_cover(cover, 96, 96, "white", [
                ("#eb459c", (16, 16, 28, 35)), ("#29d8f0", (48, 16, 64, 35)),
            ])

            palette = pithosctl.extract_art_palette(cover.as_uri())

        accents = [tuple(bytes.fromhex(palette[role][1:])) for role in ("accent", "accentAlt")]
        self.assertTrue(any(red > green and red > blue for red, green, blue in accents))
        self.assertTrue(any(red < green and red < blue for red, green, blue in accents))
        lightest = max(cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
                       for role in ("background", "backgroundAlt"))
        for role, minimum in (("foreground", 7), ("muted", 5.5), ("accent", 5.5), ("accentAlt", 5.5)):
            light = cover_art.luminance(tuple(bytes.fromhex(palette[role][1:])))
            self.assertGreaterEqual((light + 0.05) / (lightest + 0.05), minimum)

    def test_covers_missing_or_outside_the_local_cache_fall_back(self):
        self.assertEqual(pithosctl.extract_art_palette("file:///nonexistent-pithos-test-cover.png"), {})
        self.assertEqual(pithosctl.extract_art_palette("https://example.invalid/cover.png"), {})
        self.assertEqual(pithosctl.extract_art_palette("file://elsewhere/cover.png"), {})

    def test_cover_processing_rejects_non_raster_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            cover = Path(tmp) / "cover.png"
            cover.write_text('<svg xmlns="http://www.w3.org/2000/svg"/>')
            with patch.object(cover_art, "magick", side_effect=AssertionError("unexpected decoder")):
                self.assertEqual(pithosctl.extract_art_palette(cover.as_uri()), {})
                self.assertEqual(pithosctl.cover_backdrop_url(cover.as_uri()), "")

    def test_backdrop_preserves_detail_in_the_source_at_display_resolution(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "album with spaces.png"
            write_cover(source, 1500, 1000, "#101d4b", [("#f09449", (600, 0, 1500, 1000))])
            with patch.dict(os.environ, {"XDG_RUNTIME_DIR": tmp}):
                url = pithosctl.cover_backdrop_url(source.as_uri())
                self.assertTrue(url.startswith(Path(tmp).as_uri()))
                self.assertEqual(pithosctl.cover_backdrop_url(source.as_uri()), url)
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
                self.assertNotEqual(pithosctl.cover_backdrop_url(source.as_uri()), url)
                self.assertEqual(pithosctl.cover_backdrop_url("https://example.invalid/art"), "")


class PlaylistDeletionTests(unittest.TestCase):
    def test_only_confident_removals_unpin_stations_and_quickmix_is_protected(self):
        kept = SimpleNamespace(id="quickmix", isQuickMix=True)
        removed = SimpleNamespace(id="removed", isQuickMix=False, idToken="pandora-token")
        uncertain = SimpleNamespace(id="uncertain", isQuickMix=False)
        client = Mock()
        client.get_stations.return_value = [kept, removed, uncertain]
        client.delete_station.side_effect = [None, OSError("Connection lost")]
        with tempfile.TemporaryDirectory() as directory:
            pins = Path(directory) / "pins.json"
            pins.write_text(json.dumps([{"id": station.id} for station in (removed, uncertain)]))
            with (
                patch.object(pithosctl, "PINS_FILE", str(pins)),
                patch.object(pithosctl, "pandora_client", return_value=client),
                patch.object(pithosctl, "reconnect_pithos", side_effect=SystemExit("Backend unavailable")),
            ):
                result = pithosctl.delete_stations(["removed", "removed", "uncertain", "quickmix", "missing"])
            self.assertEqual(json.loads(pins.read_text()), [{"id": "uncertain"}])
        self.assertFalse(result["ok"])
        self.assertEqual(result["deleted"], ["removed"])
        self.assertEqual(result["unconfirmed"], ["uncertain"])
        self.assertEqual([error["id"] for error in result["errors"]], ["quickmix", "missing"])
        self.assertEqual(client.mock_calls, [call.get_stations(), call.delete_station(removed), call.delete_station(uncertain)])

    def test_deadline_keeps_completed_work_and_stops_before_the_next_request(self):
        stations = [SimpleNamespace(id=value, isQuickMix=False) for value in ("done", "slow", "skipped")]
        client = Mock()
        client.get_stations.return_value = stations

        def delete(station):
            if station.id == "slow":
                time.sleep(1)

        client.delete_station.side_effect = delete
        with (
            patch.object(pithosctl, "PLAYLIST_DELETE_SECONDS", 0.04),
            patch.object(pithosctl, "PINS_FILE", "/no-such-pins-file"),
            patch.object(pithosctl, "pandora_client", return_value=client),
            patch.object(pithosctl, "reconnect_pithos"),
        ):
            result = pithosctl.delete_stations(["done", "slow", "skipped"])
        self.assertEqual(result["deleted"], ["done"])
        self.assertEqual(result["unconfirmed"], ["slow"])
        self.assertEqual([error["id"] for error in result["errors"]], ["skipped"])
        self.assertEqual(client.delete_station.call_args_list, [call(stations[0]), call(stations[1])])


class PlayerCommandTests(unittest.TestCase):
    def test_stop_targets_pithos_without_quitting(self):
        bus = object()
        name = "org.mpris.MediaPlayer2.io.github.Pithos"
        with (patch.object(pithosctl, "session_bus", return_value=bus),
              patch.object(pithosctl, "find_bus_name", return_value=name),
              patch.object(pithosctl, "call") as invoke,
              patch.object(pithosctl, "print_json")):
            self.assertEqual(pithosctl.main(["pithosctl", "stop"]), 0)
        invoke.assert_called_once_with(bus, name, pithosctl.PLAYER, "Stop")

    def test_rating_for_a_stale_track_never_reaches_pithos(self):
        with (
            patch.object(pithosctl, "session_bus", return_value=object()),
            patch.object(pithosctl, "find_bus_name", return_value="org.mpris.MediaPlayer2.io.github.Pithos"),
            patch.object(pithosctl, "get_all", return_value={"Metadata": {"mpris:trackid": "/pithos/new"}}),
            patch.object(pithosctl, "call") as call,
            self.assertRaisesRegex(SystemExit, "track changed"),
        ):
            pithosctl.main(["pithosctl", "ban", "/pithos/old"])
        call.assert_not_called()

    def test_pins_are_private_and_a_corrupt_file_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "pins.json"
            pins = [{"path": "/pithos/station", "name": "Station"}]
            with patch.object(pithosctl, "PINS_FILE", str(path)):
                with patch.object(sys, "stdin", io.StringIO(json.dumps(pins))):
                    self.assertEqual(pithosctl.save_pins()["pins"], 1)
                self.assertEqual(json.loads(path.read_text()), pins)
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
                path.write_text("unreadable")
                with patch.object(sys, "stdin", io.StringIO("[]")):
                    with self.assertRaisesRegex(SystemExit, "was not replaced"):
                        pithosctl.save_pins()
                self.assertEqual(path.read_text(), "unreadable")


class AccountSetupTests(unittest.TestCase):
    def test_account_records_email_only_after_password_is_in_keyring(self):
        settings = Mock()
        settings.is_writable.return_value = True
        settings.set_string.return_value = True
        operations = []
        settings.set_string.side_effect = lambda key, value: operations.append((key, value)) or True
        payload = {"email": " listener@example.invalid ", "password": 'dummy \\ " unicode é'}
        with (
            patch.object(sys, "stdin", io.StringIO(json.dumps(payload))),
            patch.object(pithosctl, "pithos_settings", return_value=settings),
            patch.object(pithosctl, "store_account_secret",
                         side_effect=lambda email, password: operations.append(("keyring", email, password)) or True),
        ):
            result = pithosctl.save_account()
        self.assertEqual(operations, [
            ("keyring", "listener@example.invalid", payload["password"]),
            ("email", "listener@example.invalid"),
        ])
        self.assertEqual(result, {"saved": True, "email": "listener@example.invalid"})

    def test_locked_keyring_leaves_account_email_unchanged(self):
        settings = Mock()
        settings.is_writable.return_value = True
        payload = {"email": "listener@example.invalid", "password": "dummy"}
        with (
            patch.object(sys, "stdin", io.StringIO(json.dumps(payload))),
            patch.object(pithosctl, "pithos_settings", return_value=settings),
            patch.object(pithosctl, "store_account_secret", return_value=False),
            self.assertRaisesRegex(SystemExit, "Unlock it and try again"),
        ):
            pithosctl.save_account()
        settings.set_string.assert_not_called()

    def test_unconfigured_app_leaves_pithos_unlaunched(self):
        with (
            patch.object(pithosctl.os, "access", return_value=True),
            patch.object(pithosctl, "account_status", return_value={"email": ""}),
            patch.object(pithosctl.subprocess, "Popen") as launch,
        ):
            self.assertTrue(pithosctl.launch_pithos()["needsAccount"])
        launch.assert_not_called()

    def test_hidden_backend_launch_has_a_non_focusing_workspace_rule(self):
        with (
            patch.dict(os.environ, {"HYPRLAND_INSTANCE_SIGNATURE": "test"}),
            patch.object(pithosctl.os, "access", return_value=True),
            patch.object(pithosctl, "account_status", return_value={"email": "listener@example.invalid"}),
            patch.object(pithosctl, "backend_visible", return_value=False),
            patch.object(pithosctl, "session_bus", return_value=object()),
            patch.object(pithosctl, "find_bus_name", return_value=None),
            patch.object(pithosctl, "list_names", return_value=[]),
            patch.object(pithosctl, "launched_pid", return_value=None),
            patch.object(pithosctl, "dispatch_hyprland") as dispatch,
        ):
            self.assertTrue(pithosctl.launch_pithos()["launched"])
        expression = dispatch.call_args.args[0]
        self.assertIn("spawn-backend", expression)
        self.assertIn("special:pithos silent", expression)
        self.assertIn("no_initial_focus=true", expression)

    def test_backend_visibility_is_private_and_defaults_to_hidden(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "private/settings.json"
            with patch.object(pithosctl, "STATE_FILE", str(path)):
                self.assertFalse(pithosctl.backend_visible())
                pithosctl.set_backend_visible(True)
                self.assertTrue(pithosctl.backend_visible())
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
                pithosctl.set_backend_visible(False)
                self.assertFalse(pithosctl.backend_visible())

    def test_reconnect_waits_for_the_old_backend_before_launching(self):
        events = []
        old = "org.mpris.MediaPlayer2.io.github.Pithos"
        with (
            patch.object(pithosctl, "session_bus", return_value=object()),
            patch.object(pithosctl, "find_bus_name", side_effect=[old, old, None]),
            patch.object(pithosctl, "list_names", return_value=[]),
            patch.object(pithosctl, "launched_pid", return_value=None),
            patch.object(pithosctl.time, "sleep", side_effect=lambda _: events.append("wait")),
            patch.object(pithosctl, "call", side_effect=lambda *args: events.append(args[3])),
            patch.object(pithosctl, "launch_pithos", side_effect=lambda: events.append("launch") or {"launched": True}),
        ):
            self.assertTrue(pithosctl.reconnect_pithos()["launched"])
        self.assertEqual(events, ["Quit", "wait", "launch"])


class DependencyTests(unittest.TestCase):
    def test_native_defaults_require_only_python_and_ffmpeg_with_or_without_a_publisher(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            helpers = root / "helpers"
            helpers.mkdir()
            check = helpers / "setup-deps"
            shutil.copy2(ROOT / "helpers/setup-deps", check)
            # Isolate the probe from the developer's browser and installed packages.
            env = {"PATH": tmp, "HOME": tmp}
            for name in ("bash", "python3"):
                (root / name).symlink_to(shutil.which(name))
            for name, command in (("pacman", '[ "$3" != pithos ]'), ("gnome-keyring-daemon", "exit 0")):
                stub = root / name
                stub.write_text("#!/bin/sh\n" + command + "\n")
                stub.chmod(0o755)
            for manifest in ({}, {"nativeSignInUrl": "https://example.invalid"}):
                with self.subTest(manifest=manifest):
                    (root / "manifest.json").write_text(json.dumps(manifest))
                    status = subprocess.check_output([check, "--check"], env=env)
                    self.assertEqual(json.loads(status)["missing"], ["ffmpeg"])
                    required = subprocess.run([check, "--require"], env=env, capture_output=True)
                    self.assertEqual(required.returncode, 1)
                    (root / "ffmpeg").symlink_to("/bin/true")
                    self.assertEqual(json.loads(subprocess.check_output([check], env=env))["missing"], [])
                    subprocess.run([check, "--require"], env=env, check=True)
                    legacy = subprocess.check_output([check, "--check-pithos"], env=env)
                    self.assertEqual(json.loads(legacy)["missing"], ["pithos"])
                    (root / "ffmpeg").unlink()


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

    def test_setup_enables_the_native_app_without_package_installation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            binary = root / "bin"
            binary.mkdir()
            tools = {
                "ffmpeg": "#!/bin/sh\nexit 0\n",
                "pacman": """#!/bin/sh
echo unexpected-pacman >> "$MICRO_SETUP_QA/events"
exit 1
""",
                "omarchy": """#!/bin/sh
printf '%s\n' "$*" >> "$MICRO_SETUP_QA/events"
[ "$1" != pkg ]
""",
                "omarchy-shell": """#!/bin/sh
printf '%s\n' "$*" >> "$MICRO_SETUP_QA/events"
""",
            }
            for name, source in tools.items():
                tool = binary / name
                tool.write_text(source)
                tool.chmod(0o755)
            legacy_file = root / "config/omarchy/plugins/io.github.dankestrick.omapandora/local.qml"
            legacy_file.parent.mkdir(parents=True)
            legacy_file.write_text("// user customization\n")
            cache_file = root / "cache/quickshell/qmlcache/other-plugin"
            cache_file.parent.mkdir(parents=True)
            cache_file.write_text("shared cache entry")
            env = {**os.environ, "PATH": str(binary) + os.pathsep + os.environ["PATH"],
                   "MICRO_SETUP_QA": tmp, "XDG_DATA_HOME": str(root / "data"),
                   "XDG_CONFIG_HOME": str(root / "config"), "XDG_CACHE_HOME": str(root / "cache")}
            setup = subprocess.run([ROOT / "scripts/setup.sh"], env=env, capture_output=True, text=True)
            self.assertEqual(setup.returncode, 0, setup.stderr)
            self.assertEqual((root / "events").read_text().splitlines(), [
                "plugin validate " + str(ROOT),
                "shell rescanPlugins",
                "plugin enable io.github.micro23.micro-pandora",
            ])
            self.assertEqual(legacy_file.read_text(), "// user customization\n")
            self.assertEqual(cache_file.read_text(), "shared cache entry")
            plugin = root / "config/omarchy/plugins/io.github.micro23.micro-pandora"
            manifest = json.loads((plugin / "manifest.json").read_text())
            ui = Path(manifest["entryPoints"]["panel"]).parent
            self.assertTrue((plugin / ui / "PlayerSettings.qml").exists())
            self.assertTrue(os.access(plugin / "helpers/spectrum-feed", os.X_OK))
            self.assertTrue((root / "data/applications/io.github.micro23.MicroPandora.desktop").exists())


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
        result = subprocess.run([ROOT / "helpers/cava-run", "--stream-monitor", "4567"],
                                capture_output=True)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, b"")
        self.assertEqual(result.stderr, b"")

    def test_prefers_the_playing_pithos_stream_to_the_default_sink(self):
        with tempfile.TemporaryDirectory() as tmp:
            pactl = Path(tmp) / "pactl"
            pactl.write_text("""#!/bin/sh
case "$*" in
  "-f json list sink-inputs")
    printf '%s\n' '[{"sink":4,"corked":false,"properties":{"application.name":"Other"}},
      {"sink":7,"corked":true,"properties":{"application.id":"io.github.Pithos"}},
      {"index":32,"sink":9,"corked":false,"properties":{"application.name":"Pithos"}}]' ;;
  "-f json list sinks")
    printf '%s\n' '[{"index":9,"name":"headphones"},{"index":7,"name":"hdmi"}]' ;;
  get-default-sink) printf '%s\n' speakers ;;
esac
""")
            pactl.chmod(0o755)
            env = {**os.environ, "PATH": tmp + os.pathsep + os.environ["PATH"]}
            result = subprocess.check_output([ROOT / "helpers/cava-run", "--monitor"], env=env, text=True)
            self.assertEqual(result.strip(), "headphones.monitor")
            route = subprocess.check_output([ROOT / "helpers/cava-run", "--playback-route"], env=env, text=True)
            self.assertEqual(route.strip(), "headphones.monitor 32")

            pactl.write_text("#!/bin/sh\n[ \"$1\" != get-default-sink ] || printf '%s\\n' speakers\n")
            result = subprocess.check_output([ROOT / "helpers/cava-run", "--monitor"], env=env, text=True)
            self.assertEqual(result.strip(), "speakers.monitor")


class LyricsHelperTests(unittest.TestCase):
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

    def test_lyrics_preserves_non_latin_titles_and_albums_when_matching_word_timing(self):
        plain = "\n".join(f"[00:0{i}.00]Line {i}" for i in range(1, 7))
        enhanced = "\n".join(f"[00:0{i}.00]<00:0{i}.00>Word {i}" for i in range(1, 7))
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
                first = pithosctl.extract_art_palette(cover.as_uri())
                self.assertTrue(first)
                cached_files = list((Path(tmp) / "micro-pandora-cover-backdrops").glob("*.palette.json"))
                self.assertEqual(len(cached_files), 1)
                with patch.object(cover_art, "ranked_swatches", side_effect=AssertionError("should hit cache")):
                    second = pithosctl.extract_art_palette(cover.as_uri())
                self.assertEqual(first, second)
                write_cover(cover, 64, 64, "#2277cc")
                third = pithosctl.extract_art_palette(cover.as_uri())
                self.assertNotEqual(first["accent"], third["accent"])


class StationSearchAndCreateTests(unittest.TestCase):
    def test_search_music_normalizes_artist_song_and_genre_results(self):
        artist = SimpleNamespace(resultType="artist", musicId="R1", name="Daft Punk", score=100)
        song = SimpleNamespace(resultType="song", musicId="S2", title="Get Lucky", artist="Daft Punk", score=95)
        genre = SimpleNamespace(resultType="genre", musicId="G3", stationName="French House Radio", score=88)
        client = Mock()
        client.search.return_value = [artist, song, genre]
        with patch.object(pithosctl, "pandora_client", return_value=client):
            result = pithosctl.search_music("Daft Punk")
        self.assertTrue(result["ok"])
        self.assertEqual([r["type"] for r in result["results"]], ["artist", "song", "genre"])
        self.assertEqual(result["results"][0], {
            "musicId": "R1", "type": "artist", "title": "Daft Punk", "subtitle": "Artist", "score": 100
        })
        self.assertEqual(result["results"][1]["subtitle"], "Daft Punk")
        self.assertEqual(result["results"][2]["subtitle"], "Genre station")
        self.assertEqual(pithosctl.search_music("   ")["results"], [])

    def test_create_station_adds_station_and_rejects_invalid_token(self):
        client = Mock()
        client.add_station_by_music_id.return_value = SimpleNamespace(id="12345", name="Daft Punk Radio")
        with (
            patch.object(pithosctl, "pandora_client", return_value=client),
            patch.object(pithosctl, "reconnect_pithos") as reconnect,
        ):
            res = pithosctl.create_station("R1")
        self.assertEqual(client.mock_calls, [call.get_stations(), call.add_station_by_music_id("R1")])
        reconnect.assert_called_once()
        self.assertEqual(res["station"], {
            "id": "12345",
            "name": "Daft Punk Radio",
            "path": "/io/github/Pithos/PlaylistId/12345",
        })
        with self.assertRaisesRegex(SystemExit, "Invalid station selection"):
            pithosctl.create_station("bad\ntoken")
