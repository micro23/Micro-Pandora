"""Check bridge behavior with local fixtures and no account or internet."""

import json
import sys
import tempfile
import unittest
from dataclasses import replace
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, "build/tv/assets/chaquopy/app.imy")
from native_pandora_rest import _track

import engine


class Vault:
    value = ""

    def save(self, s):
        self.value = s
        return True

    def clear(self):
        self.value = ""

    def load(self):
        return self.value


def call(action, x="", y="", ms=0):
    return json.loads(engine.dispatch(action, x, y, ms))


class Port(unittest.TestCase):
    def setUp(self):
        self.v = Vault()
        engine.client = None
        engine.current = None
        self.assertFalse(call("boot", self.v)["signed"])

    def test_session(self):
        with (
            patch.object(engine.client, "_authenticate", return_value="mock-session"),
            patch.object(engine.client, "stations", return_value=[["ST:1", "Radio"]]),
        ):
            result = call("login", "test@example.org", "test-password")
            self.assertTrue(result["saved"])
            self.assertNotIn("test-password", self.v.value)
            self.assertNotIn("mock-session", str(result))
            self.assertEqual(result["rows"][0][1], "Radio")
        with patch.object(engine.client, "_post", return_value={}):
            call("logout")
        self.assertFalse(self.v.value)

    def test_next_song_once(self):
        song = _track(
            "ST:1",
            7,
            dict(
                songTitle="First",
                trackType="Track",
                trackToken="fixture",
                audioURL="https://audio.pandora.com/audio",
                allowSkip=True,
            ),
        )
        engine.current = song
        following = replace(song, index=8, name="Second")
        with patch.object(engine.client, "event", return_value=following) as event:
            self.assertEqual(call("skip", "7", "", 3000)["track"]["name"], "Second")
            self.assertNotIn("track", call("skip", "7", "", 3000))
            event.assert_called_once_with("skip", song, 3000)

    def test_word_timing_for_android_text(self):
        engine.current = _track(
            "ST:1",
            7,
            dict(
                songTitle="Night",
                trackType="Track",
                trackToken="fixture",
                audioURL="https://audio.pandora.com/audio",
            ),
        )
        text = "[offset:100]\n[00:02.00]<00:02.00>Moon 🌙 <00:02.50>rises\n[00:05.00]Daylight"
        with patch.object(engine.lyrics, "lookup", return_value={"syncedLyrics": text}):
            self.assertEqual(
                json.loads(engine.lines(7, 60)),
                [
                    [1900, "Moon 🌙 rises", [[1900, 0, 7], [2400, 8, 13]]],
                    [4900, "Daylight"],
                ],
            )
            self.assertEqual(json.loads(engine.lines(8, 60)), [])

    def test_track(self):
        item = _track(
            "ST:1",
            1,
            dict(
                songTitle="Tune",
                trackType="Track",
                trackToken="secret",
                audioURL="https://audio.pandora.com/audio",
                allowFeedback=True,
                allowSkip=False,
            ),
        )
        with patch.object(engine.client, "select", return_value=item):
            result = call("play", "ST:1")
            self.assertEqual(result["track"]["name"], "Tune")
            self.assertNotIn("secret", str(result))
            self.assertNotIn("https:", str(result))
        engine.client.index = 1
        self.assertIn("error", call("skip", "1"))
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(engine, "build_opener") as f,
        ):
            f.return_value.open.return_value = BytesIO(b"example")
            self.assertEqual(Path(engine.audio(1, folder)).read_bytes(), b"example")
        with patch.object(
            engine.lyrics,
            "lookup",
            return_value={"syncedLyrics": "[00:12.90]First line"},
        ):
            self.assertEqual(json.loads(engine.lines(1, 24)), [[12900, "First line"]])


if __name__ == "__main__":
    unittest.main()
