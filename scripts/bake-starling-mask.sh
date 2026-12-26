#!/usr/bin/env bash
# Pack the static light field into alpha for Qt's source-in compositing.
# The TV renderer still uses the original. No image processing at playback.
set -euo pipefail
cd "$(dirname "$0")/../qml-1.1.1"
magick starling-sky.jpg -grayscale Rec709Luma -write mpr:mask +delete \
  mpr:mask -fill black -colorize 100 mpr:mask -alpha off -compose CopyOpacity \
  -composite -strip -depth 8 PNG32:starling-light.png
