#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

"$root/scripts/validate.sh"
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s "$root/tests" -v

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -m 700 "$scratch/runtime"
mkdir "$scratch/bin"
for tool in pactl parec; do
  ln -s "$root/tests/native_audio_fixture.py" "$scratch/bin/$tool"
done
shell_root="${OMARCHY_PATH:-$HOME/.local/share/omarchy}/shell"
if [[ ! -d "$shell_root" && -z "${OMARCHY_PATH:-}" ]]; then
  shell_root=/usr/share/omarchy/shell
fi
for module in Commons Ui Services; do
  ln -s "$shell_root/$module" "$scratch/$module"
done
cp "$root/tests/runtime.qml" "$scratch/shell.qml"
ui="$(dirname "$(jq -er '.entryPoints.panel' "$root/manifest.json")")"
home="$scratch/home"
config="$home/.config"
native_copy="$config/omarchy/plugins/$(jq -er '.id' "$root/manifest.json")"
HOME="$home" XDG_CONFIG_HOME="$config" "$root/helpers/install-copy" "$root"
printf '%s\n' '["/io/github/Pithos/PlaylistId/5"]' >"$config/omarchy/omapandora-pins.json"
for helper in pithosctl setup-deps; do
  cat >"$native_copy/helpers/$helper" <<'SH'
#!/bin/sh
printf '%s\n' 'The native configuration invoked a Pithos helper' >> "$HOME/unexpected-pithos-call"
exit 1
SH
done
cat >"$native_copy/helpers/native-pandora" <<'SH'
#!/bin/sh
test "$#" = 3 && test "$1" = --sign-in-url && test "$2" = https://sign-in.example.invalid && test "$3" = --bridge || exit 2
exec python3 -B "$MICRO_PANDORA_NATIVE_FIXTURE"
SH
if ! env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u MICRO_PANDORA_SIGN_IN_URL \
  PATH="$scratch/bin:$PATH" MICRO_PANDORA_AUDIO_STATE="$scratch/audio-stream.json" \
  XDG_RUNTIME_DIR="$scratch/runtime" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  HOME="$home" XDG_DATA_HOME="$scratch/data" XDG_STATE_HOME="$scratch/state" XDG_CONFIG_HOME="$config" \
  MICRO_PANDORA_TEST_UI="$root/$ui" MICRO_PANDORA_NATIVE_UI="$native_copy/$ui" \
  MICRO_PANDORA_NATIVE_FIXTURE="$root/tests/native_runtime_fixture.py" \
  timeout 15 dbus-run-session -- quickshell -p "$scratch" --no-color >"$scratch/runtime.log" 2>&1 ||
  ! rg -q MICRO_PANDORA_RUNTIME_OK "$scratch/runtime.log" || [[ -f "$home/unexpected-pithos-call" ]]; then
  cat "$scratch/runtime.log" >&2
  if [[ -f "$home/unexpected-pithos-call" ]]; then cat "$home/unexpected-pithos-call" >&2; fi
  exit 1
fi
echo "QML settings, visualizers, station search, stable polling, isolated native audio and pin storage passed."
