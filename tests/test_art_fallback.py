"""Exercise the real image decoders with ImageMagick absent from PATH."""
import io
import os
from pathlib import Path
import shutil
import sys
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

    def test_no_cache_for_truncated_image(self):
        self.use_only("ffmpeg")
        opener = Mock()
        opener.open.return_value = io.BytesIO(ICON.read_bytes()[:32])
        self.assertEqual(load_artwork(COVER, opener=opener), {})
        self.assertFalse(list(cover_art.cover_cache_dir().iterdir()))

    def test_pithos_palette_uses_gstreamer_alone(self):
        self.use_only("gst-launch-1.0")
        palette = cover_art.extract_art_palette(ICON.as_uri())
        self.assertRegex(palette["foreground"], "^#[a-f0-9]{6}$")
        self.assertEqual(cover_art.cover_backdrop_url(ICON.as_uri()), "")

    def test_no_corrupt_derivatives_without_decoders(self):
        with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, {
            "PATH": root, "XDG_RUNTIME_DIR": root,
        }):
            self.assertEqual(cover_art.extract_art_palette(ICON.as_uri()), {})
            self.assertEqual(cover_art.cover_backdrop_url(ICON.as_uri()), "")
            self.assertFalse(list(cover_art.cover_cache_dir().iterdir()))
