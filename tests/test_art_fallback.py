"""Exercise the real image decoders with ImageMagick absent from PATH."""
import io
import os
from pathlib import Path
import shutil
import sys
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import cover_art
from native_pandora_art import load_artwork

ICON = ROOT / "helpers/micro-pandora.png"
COVER = "https://dyn-images.p-cdn.com/album.jpg"


class ArtworkFallbackTests(unittest.TestCase):
    def use_only(self, program):
        executable = shutil.which(program)
        if not executable:
            self.skipTest(f"{program} unavailable")
        root = self.enterContext(tempfile.TemporaryDirectory())
        (Path(root) / program).symlink_to(executable)
        self.enterContext(patch.dict(os.environ, {"PATH": root, "XDG_RUNTIME_DIR": root}))

    def test_native_cover_and_blur_use_playback_decoder(self):
        self.use_only("ffmpeg")
        opener = Mock()
        opener.open.return_value = io.BytesIO(ICON.read_bytes())
        result = load_artwork(COVER, opener=opener)
        self.assertRegex(result["artPalette"]["accent"], "^#[a-f0-9]{6}$")
        files = [Path(unquote(urlsplit(result[key]).path)) for key in ("artUrl", "backdropUrl")]
        for image in files:
            self.assertEqual(image.stat().st_mode & 0o777, 0o600)
            self.assertEqual(cover_art.cover_decoder(image.read_bytes()), "PNG:-[0]")
        self.assertNotEqual(files[0].read_bytes(), files[1].read_bytes())
        with patch.dict(os.environ, {"PATH": ""}):
            self.assertEqual(load_artwork(COVER, opener=opener), result)
        opener.open.assert_called_once()

    def test_point_sampling_keeps_exact_cover_colors_without_imagemagick(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "cover.png"
            rgb = bytes.fromhex("003355") * 13 + bytes.fromhex("aa4422") * 4
            subprocess.run(["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                            "-s", "170x170", "-i", "pipe:0", "-frames:v", "1", str(path)],
                           input=rgb * 1700, check=True)
            self.use_only("ffmpeg")
            swatches = cover_art.extract_art_palette(path.as_uri())["swatches"]
            self.assertEqual([entry["color"] for entry in swatches], ["#003355", "#aa4422"])

    def test_decoded_palette_survives_a_broken_optional_quantizer(self):
        pixels = [(0, 40, 90)] * 10 + [(255, 190, 60)] * 3
        expected = [(10, (0, 40, 90)), (3, (255, 190, 60))]
        with patch("cover_art.shutil.which", return_value="magick"), patch("cover_art.magick") as run:
            run.side_effect = [OSError(), subprocess.CalledProcessError(1, "magick"), Mock(stdout=b"")]
            for _ in range(3):
                self.assertEqual(cover_art.ranked_swatches(pixels, 2), expected)

    def test_no_cache_for_truncated_image(self):
        self.use_only("ffmpeg")
        opener = Mock()
        opener.open.return_value = io.BytesIO(ICON.read_bytes()[:32])
        self.assertEqual(load_artwork(COVER, opener=opener), {})
        self.assertFalse(list(cover_art.cover_cache_dir().iterdir()))

    def test_truncated_cache_entries_are_repaired_on_reuse(self):
        self.use_only("ffmpeg")
        opener = Mock()
        opener.open.side_effect = lambda *args, **kwargs: io.BytesIO(ICON.read_bytes())
        first = load_artwork(COVER, opener=opener)
        cover, blur = (Path(unquote(urlsplit(first[key]).path)) for key in ("artUrl", "backdropUrl"))
        expected_cover, expected_blur = cover.read_bytes(), blur.read_bytes()

        blur.write_bytes(expected_blur[:-12])
        self.assertEqual(load_artwork(COVER, opener=opener), first)
        self.assertEqual(blur.read_bytes(), expected_blur)
        opener.open.assert_called_once()

        cover.write_bytes(expected_cover[:32])
        repaired = load_artwork(COVER, opener=opener)
        self.assertEqual(cover.read_bytes(), expected_cover)
        self.assertTrue(repaired["backdropUrl"])
        self.assertEqual(opener.open.call_count, 2)
        self.assertEqual(cover.stat().st_mode & 0o777, 0o600)

    def test_no_corrupt_derivatives_without_decoders(self):
        with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, {
            "PATH": root, "XDG_RUNTIME_DIR": root,
        }):
            self.assertEqual(cover_art.extract_art_palette(ICON.as_uri()), {})
            self.assertEqual(cover_art.cover_backdrop_url(ICON.as_uri()), "")
            self.assertFalse(list(cover_art.cover_cache_dir().iterdir()))
