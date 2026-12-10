import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "helpers"))
import web_media as media


class WebMediaTests(unittest.TestCase):
    def test_audio_follows_browser_children_and_rejects_ambiguous_active_streams(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = Path(tmp)
            for pid, parent in ((102, 101), (101, 100), (200, 1)):
                (proc / str(pid)).mkdir()
                (proc / str(pid) / "status").write_text(f"Name:\taudio\nPPid:\t{parent}\n")
            streams = [{"index": 1, "properties": {"application.process.id": "200"}},
                       {"index": 2, "properties": {"application.process.id": "102"}},
                       {"index": 3, "corked": True, "properties": {"application.process.id": "101"}}]
            related = media.descendant
            with (patch.object(media, "descendant", side_effect=lambda pid, root: related(pid, root, proc)),
                  patch.object(media, "pulse", side_effect=lambda *args: json.dumps(streams))):
                self.assertEqual(media.playback_stream(100)["index"], 2)
                streams[2]["corked"] = False
                self.assertIsNone(media.playback_stream(100))
                self.assertIsNone(media.playback_stream(999))

    def test_only_local_bounded_browser_thumbnail_is_processed(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, XDG_CACHE_HOME=tmp, XDG_RUNTIME_DIR=tmp):
            root = Path(tmp)
            profile_tmp = root / "micro-pandora/web-tmp"
            profile_tmp.mkdir(mode=0o700, parents=True)
            sample = ROOT / "helpers/micro-pandora.png"
            thumbnail = profile_tmp / ".org.chromium.Chromium.sample"
            thumbnail.write_bytes(sample.read_bytes())
            first = media.web_cover(thumbnail.as_uri())
            self.assertTrue(first["artUrl"].startswith((root / "micro-pandora-cover-backdrops").as_uri() + "/"))
            self.assertTrue(first["artPalette"]["accent"])
            self.assertEqual(media.web_cover(thumbnail.as_uri()), first)
            self.assertEqual(media.web_cover("file://localhost" + str(thumbnail)), first)
            self.assertEqual(media.web_cover(sample.as_uri()), {})
            self.assertEqual(media.web_cover("https://example.invalid/a.png"), {})
            thumbnail.unlink()
            thumbnail.symlink_to(sample)
            with self.assertRaises(OSError):
                media.web_cover(thumbnail.as_uri())
            thumbnail.unlink()
            thumbnail.write_bytes(b"<svg></svg>")
            with self.assertRaises(ValueError):
                media.web_cover(thumbnail.as_uri())
            profile_tmp.chmod(0o755)
            self.assertEqual(media.web_cover(thumbnail.as_uri()), {})

    def test_https_art_uses_public_pandora_raster_pipeline(self):
        public = "https://content-images.p-cdn.com/images/fixture.jpg"
        sample = (ROOT / "helpers/micro-pandora.png").read_bytes()
        with (tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, XDG_RUNTIME_DIR=tmp),
              patch("native_pandora_art.build_opener") as build):
            opener = build.return_value
            opener.open.return_value = io.BytesIO(sample)
            for wrong in ("https://attacker.invalid/p.png", "https://content-images.p-cdn.com.evil.invalid/p.png",
                          "https://user@content-images.p-cdn.com/p.png", "http://content-images.p-cdn.com/p.png"):
                self.assertEqual(media.web_cover(wrong), {})
            build.assert_not_called()
            cover = media.web_cover(public)
            self.assertTrue(cover["artUrl"].startswith(Path(tmp).as_uri()))
            self.assertTrue(cover["backdropUrl"])
            self.assertTrue(cover["artPalette"])
            self.assertEqual(cover, media.web_cover(public))
            opener.open.assert_called_once_with(public, timeout=5)

    def test_long_cache_and_runtime_use_a_profile_specific_short_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / ("long" * 20)
            with patch.dict(os.environ, XDG_CACHE_HOME=str(root), XDG_RUNTIME_DIR=str(root)):
                first = media.browser_temp_directory()
            with patch.dict(os.environ, XDG_CACHE_HOME=str(root / "other"), XDG_RUNTIME_DIR=str(root)):
                second = media.browser_temp_directory()
            self.assertNotEqual(first, second)
            self.assertEqual(first.parent, Path("/tmp"))
            self.assertLessEqual(len(os.fsencode(first)), 55)

    def test_sink_monitor_and_volume_are_scoped_to_the_selected_stream(self):
        stream = {"index": 6, "sink": 4, "mute": True, "volume": {"mono": {"value": 32768}}}
        with patch.object(media, "pulse", return_value=b'[{"index":4,"monitor_source":"speakers.monitor"}]') as ctl:
            self.assertEqual(media.stream_monitor(stream), "speakers.monitor 6")
            self.assertEqual(media.volume(stream), 0)
            self.assertEqual(media.volume(stream, ".8"), .8)
            self.assertEqual(ctl.call_args_list[-2].args, ("set-sink-input-volume", "6", "80%"))
            self.assertEqual(ctl.call_args_list[-1].args, ("set-sink-input-mute", "6", "0"))
            with self.assertRaises(ValueError):
                media.volume(stream, "nan")
