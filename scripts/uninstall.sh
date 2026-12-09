#!/usr/bin/env bash
# Remove the live Omarchy plugin. Keep the playback package and station pins.
set -euo pipefail
omarchy plugin remove io.github.micro23.micro-pandora --yes
echo "Plugin removed."
echo "Pins still in ~/.config/omarchy/omapandora-pins.json"
echo "To drop pins: rm -f ~/.config/omarchy/omapandora-pins.json"
echo "To quit Pithos if it is still running: gdbus call --session --dest org.mpris.MediaPlayer2.io.github.Pithos --object-path /org/mpris/MediaPlayer2 --method org.mpris.MediaPlayer2.Quit"
