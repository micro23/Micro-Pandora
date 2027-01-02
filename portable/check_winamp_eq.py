"""Offline DSP checks against the library from portable/stage.py."""
from array import array
from math import log10, pi, sin
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"build/app"))
from winamp_eq import Filters


def power(pcm):
    return sum(x*x for x in array("h", pcm)[12000::2])


def process(pcm, pre=0, band=0, gain=0, balance=0):
    filters = Filters()
    try:
        levels = [0]*11
        levels[band] = gain
        levels[0] = pre
        filters.set(levels, balance)
        return filters.process(pcm)
    finally:
        filters.close()


for i, hz in enumerate([70,180,320,600,1000,3000,6000,12000,14000,16000], 1):
    raw = array("h",(round(4000*sin(2*pi*hz*(x//2)/48000)) for x in range(48000))).tobytes()
    out, meter = process(raw)
    assert raw == out and len(meter) == 64000
    for gain in (6,-6):
        out, _ = process(raw,band=i,gain=gain)
        measured = 10*log10(power(out)/power(raw))
        assert abs(gain-measured)<.05, (hz,gain,measured)
assert abs(10*log10(power(process(raw,pre=-6)[0])/power(raw))+6)<.05
assert not any(array("h",process(raw,balance=100)[0])[12000::2])
assert not any(array("h",process(raw,balance=-100)[0])[12001::2])
assert array("h",process(array("h",[30000,-30000]*3000).tobytes(),pre=12)[0])[-2:].tolist()==[32767,-32768]
filters = Filters()
try:
    slices = [filters.process(raw[p:p+4096]) for p in range(0,len(raw),4096)]
    assert b"".join(m for _,m in slices)==meter
    for invalid in [b"abc", raw+b"1234"]:
        try:
            filters.process(invalid)
        except ValueError:
            continue
        raise AssertionError("Invalid input accepted")
finally:
    filters.close()
print("Verified 10 center frequencies, preamp, balance, clipping, bypass and split meter buffers")
