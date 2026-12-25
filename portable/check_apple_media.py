"""Check the staged macOS spectrum and media buttons without a live account."""
import io
import math
import struct
import sys
from time import perf_counter
from unittest.mock import Mock, patch

from PySide6.QtCore import QObject, Signal

from stage import STAGE
sys.path.insert(0, str(STAGE))
import apple_spectrum
from media import AppleMedia
from spectrum_feed import pcm_spectra, BAR_COUNT, RATE, WINDOW


def analyze(function, pcm):
    start = perf_counter()
    frames = list(function(io.BytesIO(pcm)))
    return frames, perf_counter() - start


def check_spectrum():
    api = apple_spectrum._bridge()
    assert api, "Stage the macOS bridge first"
    assert not api.createMacSpectrum(RATE, WINDOW, BAR_COUNT + 1)
    assert not api.createMacSpectrum(RATE, WINDOW + 1, BAR_COUNT)
    pcm = bytearray()
    for frequency in (0, 63, 440, 6000, 13000):
        for i in range(12 * WINDOW):
            left = int(24576 * math.sin(2 * math.pi * frequency * i / RATE))
            # Alternate anti-phase, centered and left-channel-only input.
            right = (-left, left, 0)[i // (4 * WINDOW)]
            pcm.extend(struct.pack("<hh", left, right))
    pcm.extend(b"tail")  # Ignore an incomplete hop.
    expected, baseline = analyze(pcm_spectra, pcm)
    actual, native = analyze(apple_spectrum.mac_spectra, pcm)
    assert len(actual) == len(expected) == 120
    assert all(len(frame) == BAR_COUNT for frame in actual)
    assert not any(actual[0]) and max(actual[26]) > 65
    error = max(abs(a - b) for x, y in zip(expected, actual) for a, b in zip(x, y))
    assert error <= 1, error
    # AudioEngine.read supplies bytearray slices. Consecutive frames can
    # arrive in the same timer tick and must remain independent lists.
    class Tap(io.BytesIO):
        def read(self, count):
            return bytearray(super().read(count))

    frames = apple_spectrum.mac_spectra(Tap(pcm))
    first = next(frames)
    assert isinstance(first, list) and first == actual[0]
    assert list(frames) == actual[1:] and first == actual[0]
    # Starting the next item must discard all samples from the previous one.
    assert list(apple_spectrum.mac_spectra(io.BytesIO(bytes(2 * WINDOW)))) == [[0] * BAR_COUNT]
    with patch.object(apple_spectrum, "_bridge", return_value=None):
        assert next(apple_spectrum.mac_spectra(io.BytesIO(pcm))) == expected[0]
    print(f"120 stereo frames, max difference {error}/100, Python {baseline*1000:.1f} ms, Accelerate {native*1000:.1f} ms")


def check_feedback():
    class Host(QObject):
        metadata = Signal(object)

    host = Host()
    host.media = Mock()
    with patch("media.ct.CDLL"):
        media = AppleMedia(host)
    state = dict(title="A song", artist="Artist", album="Album", artUrl="", lengthMs=45000,
                 positionMs=500, status="Playing", trackId="native-1", canRate=True, canGoNext=True,
                 loved=False, thumbedDown=False)
    host.metadata.emit(state)
    assert media.api.updateNowPlaying.call_args.args[-3:] == (True, False, False)
    for action in ("resume", "pause", "toggle", "next", "stop"):
        host.media.reset_mock()
        media.handler(action.encode())
        host.media.assert_called_once_with(action)
    print("Mac play, pause, toggle, next and stop each reached the playback queue once")
    for command, rating in ((b"like", "UP"), (b"dislike", "DOWN"), (b"unrate", "")):
        media.handler(command)
        host.media.assert_called_with("rate", {"track": "native-1", "rating": rating})
    host.media.reset_mock()
    host.metadata.emit(dict(state, trackId="native-2", canRate=False))
    media.handler(b"like")
    host.media.assert_not_called()
    print("Mac feedback commands target the displayed track and ignore disabled ratings")


if __name__ == "__main__":
    check_spectrum()
    check_feedback()
