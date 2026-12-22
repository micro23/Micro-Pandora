#!/usr/bin/env python3
"""Export a local WebGL2 A/B page from the exact TV shader and bundled assets."""
import argparse
import base64
import json
from pathlib import Path
import subprocess

from PIL import Image

TEST = Path(__file__).resolve().parent
TV = TEST.parent
ROOT = TV.parents[1]


def rgba(path):
    with Image.open(path) as source:
        image = source.convert("RGBA")
        return [*image.size, base64.b64encode(image.tobytes()).decode("ascii")]


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output", type=Path)
parser.add_argument("--baseline", default="tv-v1.4.50")
args = parser.parse_args()
staged = {
    "baseline": subprocess.check_output(
        ["git", "show", args.baseline + ":portable/tv/nebula-tv.frag"], cwd=ROOT, text=True
    ),
    "candidate": (TV / "nebula-tv.frag").read_text(),
    "dust": rgba(ROOT / "qml-1.1.1/nebula-dust.png"),
    "cloud": rgba(TV / "nebula-density.jpg"),
}
args.output.write_text(
    "<meta charset=utf-8><title>Nebula TV renderer A/B</title><pre>Running…</pre><script>"
    + "const assets=" + json.dumps(staged)
    + ";\n" + (TEST / "nebula_proxy.js").read_text() + "</script>"
)
