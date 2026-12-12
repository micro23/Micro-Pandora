#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
"$root/scripts/validate.sh"
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s "$root/tests" -v

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -m 700 "$scratch/runtime"
mkdir -p "$scratch/bin" "$scratch/home" "$scratch/plugin"
shell_root=${OMARCHY_PATH:-/usr/share/omarchy}/shell
if [[ ! -d $shell_root ]]; then shell_root="$HOME/.local/share/omarchy/shell"; fi
for module in Commons Ui Services; do
  ln -s "$shell_root/$module" "$scratch/$module"
done
read -r id ui < <(python3 -IS - "$root/manifest.json" <<'PY'
import json, pathlib, sys
manifest = json.loads(pathlib.Path(sys.argv[1]).read_text())
print(manifest["id"], pathlib.Path(manifest["entryPoints"]["panel"]).parent)
PY
)
# The offscreen Qt tests use software rendering. Compile the actual bundled
# shaders too when the development tools are installed.
qsb=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
if [[ -x $qsb ]] && command -v glslangValidator >/dev/null; then
  for shader in "$root/$ui"/*.frag.qsb; do
    for profile in 100es 120; do
      extracted="$scratch/$(basename "$shader").$profile.frag"
      "$qsb" -x "glsl,$profile" -o "$extracted" "$shader"
      glslangValidator -S frag "$extracted"
    done
  done
fi
cp -r "$root/manifest.json" "$root/$ui" "$root/helpers" "$scratch/plugin/"
git -C "$scratch/plugin" init -q
git -C "$scratch/plugin" add .
git -C "$scratch/plugin" -c user.name=Fixture -c user.email=fixture@example.invalid \
  -c commit.gpgsign=false commit -qm 'Install candidate'
# The Omarchy CLI installs the candidate. Shell IPC is the stand-in for a live user's bar.
cat >"$scratch/bin/omarchy-shell" <<'IPC'
#!/bin/bash
set -eu
test "$1" = shell
id=io.github.micro23.micro-pandora
case "$2" in
  rescanPlugins) ;;
  listPlugins)
    test -f "$XDG_CONFIG_HOME/omarchy/plugins/$id/manifest.json"
    printf '[{"id":"%s"}]\n' "$id" ;;
  enablePlugin) test "$3" = "$id" && printf 'ok\n' ;;
  *) exit 2 ;;
esac
IPC
chmod +x "$scratch/bin/omarchy-shell"
export HOME="$scratch/home" XDG_CONFIG_HOME="$scratch/home/.config" XDG_DATA_HOME="$scratch/data"
export XDG_STATE_HOME="$scratch/state" XDG_CACHE_HOME="$scratch/cache" XDG_RUNTIME_DIR="$scratch/runtime"
export OMARCHY_PATH="$(dirname "$shell_root")" PATH="$scratch/bin:$PATH"
omarchy plugin add "$scratch/plugin" --enable --yes
installed="$XDG_CONFIG_HOME/omarchy/plugins/$id"
export MICRO_PANDORA_TEST_UI="$installed/$ui"
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software

run_shell_test() {
  local input="$1" marker="$2" config="${3:-$scratch}"
  cp "$input" "$config/shell.qml"
  if ! timeout 18 dbus-run-session -- quickshell -p "$config" --no-color >"$scratch/runtime.log" 2>&1 ||
      ! grep -Fq "$marker" "$scratch/runtime.log"; then
    cat "$scratch/runtime.log" >&2
    return 1
  fi
}

# Pithos and native playback must never open a browser for normal controls.
cat >"$scratch/bin/reject-browser" <<'BROWSER'
#!/bin/sh
touch "$XDG_RUNTIME_DIR/unexpected-browser"
exit 1
BROWSER
chmod +x "$scratch/bin/reject-browser"
for opener in xdg-open sensible-browser chromium google-chrome google-chrome-stable; do
  ln -s reject-browser "$scratch/bin/$opener"
done

# The existing-player suite needs to exercise the Pithos controls even on machines without Pithos.
printf '#!/bin/sh\nexit 1\n' >"$scratch/bin/pithos"
chmod +x "$scratch/bin/pithos"
run_shell_test "$root/tests/runtime.qml" MICRO_PANDORA_RUNTIME_OK
# Qt's offscreen platform lacks a layer-shell backend. Keep the stock KeyboardPanel
# content and input handling, giving it a screen-sized window for the click tests.
mini_shell="$scratch/mini-shell"
mkdir "$mini_shell"
ln -s "$shell_root/Commons" "$shell_root/Services" "$mini_shell/"
cp -R "$shell_root/Ui" "$mini_shell/"
sed -E 's/^([[:space:]]*)PanelWindow \{/\1OffscreenPanelWindow {/; s/WlrLayershell\./layerSurface./g' \
  "$shell_root/Ui/KeyboardPanel.qml" > "$mini_shell/Ui/KeyboardPanel.qml"
printf '\nOffscreenPanelWindow 1.0 OffscreenPanelWindow.qml\n' >>"$mini_shell/Ui/qmldir"
cat >"$mini_shell/Ui/OffscreenPanelWindow.qml" <<'QML'
import QtQuick
import Quickshell
FloatingWindow {
  implicitWidth: screen ? screen.width : 800
  implicitHeight: screen ? screen.height : 600
  property int exclusionMode
  component PanelAnchors: QtObject {
    property bool top; property bool bottom; property bool left; property bool right
  }
  property PanelAnchors anchors: PanelAnchors {}
  component LayerSurface: QtObject {
    property string namespace; property int layer; property int keyboardFocus
  }
  property LayerSurface layerSurface: LayerSurface {}
}
QML
run_shell_test "$root/tests/mini-transport.qml" MICRO_PANDORA_MINI_TRANSPORT_OK "$mini_shell"

# A desktop missing both a supported browser and Pithos stays on the setup page.
no_player_bin="$scratch/no-player-bin"
mkdir "$no_player_bin"
for command in bash cat cp dbus-daemon dbus-run-session env grep quickshell sh timeout touch \
    python3 xdg-open sensible-browser; do
  ln -s "$(command -v "$command")" "$no_player_bin/$command"
done
XDG_STATE_HOME="$scratch/setup-state" PATH="$no_player_bin" run_shell_test "$root/tests/setup-runtime.qml" MICRO_PANDORA_SETUP_RUNTIME_OK
MICRO_PANDORA_EXPECT_PITHOS=1 run_shell_test "$root/tests/setup-runtime.qml" MICRO_PANDORA_SETUP_RUNTIME_OK
test ! -e "$XDG_RUNTIME_DIR/unexpected-browser"

# Simulate the browser lifecycle and MPRIS metadata, with a trap for any legacy playback call.
cover_dir=$(cd "$installed/helpers" && python3 -B -c 'from web_media import browser_temp_directory; print(browser_temp_directory())')
install -d -m 700 "$cover_dir"
export MICRO_PANDORA_WEB_COVER="$cover_dir/test cover.png"
magick -size 48x48 gradient:red-blue "$scratch/runtime/first-cover.png"
magick -size 48x48 gradient:green-yellow "$scratch/runtime/second-cover.png"
cat >"$installed/helpers/pandora-web" <<'WEB'
#!/bin/bash
set -eu
case "$1" in
  --status) ;;
  --open) touch "$XDG_RUNTIME_DIR/test-web-opened" ;;
  *) exit 1 ;;
esac
pid=0
if [[ -e "$XDG_RUNTIME_DIR/test-web-opened" && -e "$XDG_RUNTIME_DIR/test-web-pid" ]]; then pid=4567; fi
printf '{"available":true,"pithosInstalled":true,"pid":%s}\n' "$pid"
WEB
cat >"$installed/helpers/pithosctl" <<'LEGACY'
#!/bin/sh
touch "$XDG_RUNTIME_DIR/unexpected-pithos"
exit 2
LEGACY
# A new listener has no saved playback source from the Pithos fixture.
XDG_STATE_HOME="$scratch/web-state" run_shell_test "$root/tests/web-runtime.qml" MICRO_PANDORA_WEB_RUNTIME_OK
test ! -e "$XDG_RUNTIME_DIR/unexpected-pithos"

# Install the publisher-configured form into a second clean desktop profile.
mkdir -p "$scratch/plugin/scripts" "$scratch/oauth-home"
cp "$root/scripts/configure-native-release" "$scratch/plugin/scripts/"
origin=https://sign-in.example.invalid
for invalid in http://bad.example.invalid https://bad_host.invalid https://gateway.invalid/path; do
  if "$scratch/plugin/scripts/configure-native-release" "$invalid" >/dev/null 2>&1; then
    echo "Invalid sign-in URL accepted" >&2
    exit 1
  fi
done
git -C "$scratch/plugin" diff --exit-code -- manifest.json
"$scratch/plugin/scripts/configure-native-release" "$origin"
git -C "$scratch/plugin" add manifest.json scripts/configure-native-release
git -C "$scratch/plugin" -c user.name=Fixture -c user.email=fixture@example.invalid \
  -c commit.gpgsign=false commit -qm 'Configure native candidate'
"$scratch/plugin/scripts/configure-native-release" "$origin"
git -C "$scratch/plugin" diff --exit-code -- manifest.json
export HOME="$scratch/oauth-home" XDG_CONFIG_HOME="$scratch/oauth-home/.config" XDG_DATA_HOME="$scratch/oauth-data"
export XDG_STATE_HOME="$scratch/oauth-state" XDG_CACHE_HOME="$scratch/oauth-cache"
omarchy plugin add "$scratch/plugin" --enable --yes
installed="$XDG_CONFIG_HOME/omarchy/plugins/$id"
export MICRO_PANDORA_TEST_UI="$installed/$ui"
MICRO_PANDORA_NATIVE_MANIFEST="$(python3 -IS - "$installed/manifest.json" "$origin" <<'PY'
import json, pathlib, sys
manifest = json.loads(pathlib.Path(sys.argv[1]).read_text())
if manifest["nativeSignInUrl"] != sys.argv[2]:
    sys.exit("Incorrect native sign-in origin")
packages = {dep["package"] for dep in manifest["dependencies"]}
if packages != {"python", "ffmpeg"}:
    sys.exit(f"Unexpected native playback requirements: {sorted(packages)}")
print(json.dumps(manifest, separators=(",", ":")))
PY
)"
export MICRO_PANDORA_NATIVE_MANIFEST
export MICRO_PANDORA_NATIVE_FIXTURE="$root/tests/native_runtime_fixture.py"
export MICRO_PANDORA_AUDIO_STATE="$scratch/native-audio.json"
"$installed/helpers/native-pandora" --help >/dev/null
cat >"$installed/helpers/native-pandora" <<'NATIVE'
#!/bin/bash
set -eu
test "$#" = 3 && test "$1" = --sign-in-url && test "$3" = --bridge || exit 2
case "$2" in
  https://sign-in.example.invalid) ;;
  https://second.example.invalid)
    export MICRO_PANDORA_AUDIO_STATE="${MICRO_PANDORA_AUDIO_STATE%/*}/second/native-audio.json"
    mkdir -p "${MICRO_PANDORA_AUDIO_STATE%/*}" ;;
  *) exit 2 ;;
esac
export PYTHONPATH="$(dirname "$0")"
exec python3 -B "$MICRO_PANDORA_NATIVE_FIXTURE"
NATIVE
cat >"$installed/helpers/pithosctl" <<'LEGACY'
#!/bin/sh
touch "$XDG_RUNTIME_DIR/unexpected-pithos"
exit 2
LEGACY
ln -s "$root/tests/native_audio_fixture.py" "$scratch/bin/pactl"
ln -s "$root/tests/native_audio_fixture.py" "$scratch/bin/parec"
run_shell_test "$root/tests/oauth-runtime.qml" MICRO_PANDORA_OAUTH_RUNTIME_OK
test ! -e "$scratch/fixture-signed-in"
test ! -e "$XDG_RUNTIME_DIR/unexpected-browser"
test ! -e "$XDG_RUNTIME_DIR/unexpected-pithos"
echo "Omarchy install and all player and sign-in checks passed."
