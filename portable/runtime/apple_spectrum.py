"""macOS Accelerate implementation of the player's stereo display tap."""
import ctypes as ct
from functools import lru_cache
from pathlib import Path

from spectrum_feed import BAR_COUNT, RATE, WINDOW, pcm_spectra


@lru_cache(maxsize=1)
def _bridge():
    try:
        bridge = ct.CDLL(str(Path(__file__).with_name("media.dylib")))
        bridge.createMacSpectrum.argtypes = [ct.c_int, ct.c_int, ct.c_int]
        bridge.createMacSpectrum.restype = ct.c_void_p
        bridge.destroyMacSpectrum.argtypes = [ct.c_void_p]
        bridge.destroyMacSpectrum.restype = None
        bridge.analyzeMacSpectrum.argtypes = [ct.c_void_p, ct.c_char_p, ct.POINTER(ct.c_uint8)]
        bridge.analyzeMacSpectrum.restype = None
        return bridge
    except (AttributeError, OSError):
        return None


def mac_spectra(audio):
    bridge = _bridge()
    analyzer = bridge and bridge.createMacSpectrum(RATE, WINDOW, BAR_COUNT)
    if not analyzer:
        yield from pcm_spectra(audio)
        return
    try:
        bars = (ct.c_uint8 * BAR_COUNT)()
        while len(hop := audio.read(2 * WINDOW)) == 2 * WINDOW:
            bridge.analyzeMacSpectrum(analyzer, bytes(hop), bars)
            # Slice the ctypes buffer in bulk. The caller owns a stable
            # list even when another frame is analyzed in the same tick.
            yield bars[:]
    finally:
        bridge.destroyMacSpectrum(analyzer)
