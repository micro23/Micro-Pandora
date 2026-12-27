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
if manifest.get("dependencies"):
    sys.exit("Native playback should not add packages to stock Omarchy")
print(manifest["id"], pathlib.Path(manifest["entryPoints"]["panel"]).parent)
PY
)
# The offscreen Qt tests use software rendering. Compile the actual bundled
# shaders too when the development tools are installed.
qsb=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
if [[ -x $qsb ]] && command -v glslangValidator >/dev/null; then
  for shader in "$root/$ui"/*.frag.qsb "$root/$ui"/*.vert.qsb; do
    original=${shader%.qsb}
    stage=${original##*.}
    for profile in 100es 120; do
      extracted="$scratch/$(basename "$original").$profile.$stage"
      "$qsb" -x "glsl,$profile" -o "$extracted" "$shader"
      glslangValidator -S "$stage" "$extracted"
    done
  done
fi
cp -r "$root/manifest.json" "$root/$ui" "$root/mini" "$root/qml-1.0.3" "$root/qml-1.1.0" "$root/helpers" "$scratch/plugin/"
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
  if ! timeout 45 dbus-run-session -- quickshell -p "$config" --no-color >"$scratch/runtime.log" 2>&1 ||
      ! grep -Fq "$marker" "$scratch/runtime.log"; then
    cat "$scratch/runtime.log" >&2
    return 1
  fi
}

# Detect accidental attempts to hand off sign-in, playback, or credentials.
cat >"$scratch/bin/reject-external" <<'BROWSER'
#!/bin/sh
echo "$0" >>"$XDG_RUNTIME_DIR/unexpected-external"
exit 1
BROWSER
chmod +x "$scratch/bin/reject-external"
openers=(xdg-open sensible-browser x-www-browser firefox chromium google-chrome google-chrome-stable
         mpv vlc ffplay playerctl secret-tool)
export BROWSER="$scratch/bin/reject-external"
for opener in "${openers[@]}"; do
  ln -s reject-external "$scratch/bin/$opener"
done

# Exercise direct sign-in over the real process pipe without reaching a keyring
# or contacting Pandora. Accept only the credentials from the isolated fixture.
"$installed/helpers/native-pandora" --help >/dev/null
cat >"$installed/helpers/native-pandora" <<'DIRECT'
#!/usr/bin/env python3
import json
import os
from pathlib import Path
import sys
import time
from native_pandora import PandoraError
from native_pandora_art import load_artwork
from native_pandora_bridge import serve
from native_pandora_link import PlayerSession
from native_pandora_pulse import APPLICATION_NAME
from native_pandora_rest import DirectPandora
import radio_audio
import radio_logos
import radio_metadata

# Search combines local directory matches with the fake Pandora results.
# Even a misdirected click must never contact a broadcaster or an image host.
def offline_radio(*args, **kwargs):
    raise PandoraError("Live audio disabled in offline UI tests.")

radio_audio.render_live = offline_radio
radio_metadata.now_playing = lambda *args: None
radio_logos._download = lambda url: b""

if sys.argv[1:3] != ["--direct", "--session-fd"]:
    sys.exit("Expected detached native playback")

COVER = "https://dyn-images.p-cdn.com/runtime-fixture-cover.png"

class LocalCover:
    def open(self, url, timeout):
        assert url == COVER
        return Path(__file__).with_name("micro-pandora.png").open("rb")

class Fixture(DirectPandora):
    def _start_session(self):
        self._csrf = "fixture.csrf"

    def _post(self, endpoint, payload, token):
        if endpoint == "/v1/auth/login" and payload.get("password") == "rejected-fixture":
            raise PandoraError("Pandora requires extra verification.")
        if (endpoint == "/v1/auth/login" and payload.get("username") == "listener@example.invalid"
                and payload.get("password") == "fixture-password"):
            return {"authToken": "fixture.token"}
        if token == "fixture.token":
            if endpoint == "/v1/station/getStations":
                stations = [{"stationId": "123", "name": "Fixture radio"}]
                if self.index:
                    stations.append({"stationId": "456", "name": "Refreshed station"})
                if hasattr(self, "created"):
                    stations.append(self.created)
                return {"stations": stations}
            if endpoint == "/v1/playback/source" and payload["sourceId"] == "ST:0:123":
                assert payload.get("audioFormat") == "mp3-hifi"
                return {"item": {"songName": "Fixture song", "trackToken": "fixture", "pandoraId": "TR:1",
                                 "artistName": "Fixture artist", "albumName": "Fixture album", "duration": 120,
                                 "index": 17, "interactions": ["SKIP", "THUMB"], "artUrl": COVER,
                                 "type": "Track", "audioUrl": "https://audio.pandora.com/fixture"}}
            if endpoint in ("/v1/action/skip", "/v1/action/snooze"):
                fields = {"sourceId": "ST:0:123", "deviceUuid": self._device, "index": 17, "elapsedTime": 1}
                if endpoint == "/v1/action/snooze":
                    assert payload == {**fields, "trackToken": "fixture"}
                else:
                    assert payload == {**fields, "checkOnly": False, "includeItem": True, "includeSource": True}
                if not next(confirmations):
                    raise PandoraError("Pandora declined this skip.")
                return {"item": {"songName": "Second song", "trackToken": "second", "index": 18,
                                 "interactions": [], "type": "Track", "audioUrl": "https://audio.pandora.com/second"}}
            if endpoint in ("/v1/action/thumbUp", "/v1/action/thumbDown", "/v1/action/removeThumb"):
                assert payload["trackToken"] == "fixture" and payload["pandoraId"] == "TR:1"
                self.feedback = {"/v1/action/thumbUp": "UP", "/v1/action/thumbDown": "DOWN",
                                 "/v1/action/removeThumb": ""}[endpoint]
                return {}
            if endpoint == "/v1/playback/current":
                return {"item": {"index": 17, "trackToken": "fixture", "feedbackValue": getattr(self, "feedback", "")}}
            if endpoint == "/v1/search/fullSearch" and payload["query"] == "Indie":
                return {"items": [{"type": "genre", "name": "Indie", "musicId": "G123"}]}
            if endpoint == "/v1/station/createStation" and payload["stationCode"] == "mcG123":
                self.created = {"stationId": "789", "name": "Indie radio"}
                return self.created
            if endpoint == "/v1/playback/source" and payload["sourceId"] == "ST:0:789":
                return {"item": {"type": "Track", "songName": "Indie song", "trackToken": "third", "bitrate": 192,
                                 "index": 0, "audioUrl": "https://audio.pandora.com/third"}}
            if endpoint in ("/v1/event/started", "/v1/action/pause", "/v1/auth/logout"):
                return {}
        raise PandoraError("Unexpected fixture request.")

def render(url, progress, *, control):
    assert url in {"https://audio.pandora.com/" + name for name in ("fixture", "second", "third")}
    state = {"index": 100, "sink": 22, "volume": {"mono": {"value": 32768}},
             "properties": {"application.name": APPLICATION_NAME, "media.name": control.stream_name}}
    path = Path(os.environ["MICRO_PANDORA_AUDIO_STATE"])
    stage = path.with_suffix(".tmp")
    stage.write_text(json.dumps(state))
    stage.replace(path)
    if os.environ.get("MICRO_PANDORA_RELOAD"):
        from native_pandora import render_audio
        class LocalAudio:
            def open(self, url, timeout):
                return (path.parent / "fixture.mp3").open("rb")
        return render_audio(url, progress, opener=LocalAudio(), output=("null", "-"), control=control)
    if url.endswith("/third"):
        control.longest_gap_ms = 1200
    progress(1250)
    while not control.cancelled:
        time.sleep(0.02)

store = None
if os.environ.get("MICRO_PANDORA_UPGRADE"):
    # The upgrade case can remember a login. The clean install has no keyring.
    from contextlib import nullcontext
    from native_pandora_session import SavedSession
    class MemoryStore:
        transaction = nullcontext
        saved = None
        def load(self):
            return self.saved
        def save(self, device, token, *, login):
            assert login and login.email == "listener@example.invalid" and login.password == "fixture-password"
            self.saved = SavedSession(device, token, login)
        def clear(self, *, expect_saved):
            assert expect_saved and self.saved
            self.saved = None
    store = MemoryStore()

confirmations = iter((False, True))
serve(Fixture(session_store=store), sys.stdin, sys.stdout, render=render, media_keys=True,
      session=PlayerSession(int(sys.argv[3]), timeout=10 if os.environ.get("MICRO_PANDORA_RELOAD") else 4),
      artwork=lambda url: load_artwork(url, opener=LocalCover()))
DIRECT

# Synthetic metadata stays local during the interface tests.
cat >"$installed/helpers/lyrics" <<'LYRICS'
#!/bin/sh
if [ "$2" = "Fixture song" ]; then
  echo '[00:00.00]Only the first song has lyrics'
fi
LYRICS

# Route native stream detection, volume changes and visualizer capture to synthetic PCM.
export MICRO_PANDORA_AUDIO_STATE="$scratch/native-audio.json"
ln -s "$root/tests/native_audio_fixture.py" "$scratch/bin/pactl"
ln -s "$root/tests/native_audio_fixture.py" "$scratch/bin/parec"
cat >"$installed/helpers/release-update" <<'UPDATER'
#!/bin/sh
if [ "$1" = "check" ]; then
  echo 1.0.1
elif [ "$1" = "install-omarchy" ]; then
  printf '%s\n' "$@" >"$XDG_STATE_HOME/update-install"
  echo "Updated to Micro-Pandora 1.0.1 and reloaded the plugin."
else
  exit 1
fi
UPDATER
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
# During an upgrade the bar and service can be loaded from different QML paths.
cp -R "$installed/$ui" "$installed/qml-previous"
MICRO_PANDORA_BAR_UI="$installed/qml-previous" \
  run_shell_test "$root/tests/mini-transport.qml" MICRO_PANDORA_MINI_TRANSPORT_OK "$mini_shell"
# The keepLoaded service can also predate the stable mini player link.
for legacy in qml-1.0.3 qml-1.1.0; do
  sed "s|import \"../mini\" as Mini|import \"../$legacy/mini\" as Mini|" \
    "$installed/$ui/Service.qml" >"$installed/qml-previous/Service.qml"
  MICRO_PANDORA_SERVICE_UI="$installed/qml-previous" \
    run_shell_test "$root/tests/mini-transport.qml" MICRO_PANDORA_MINI_TRANSPORT_OK "$mini_shell"
done

# Exercise a clean desktop with only the expected local tools available.
native_bin="$scratch/native-bin"
mkdir "$native_bin"
printf '#!/bin/sh\nexit 0\n' >"$scratch/bin/notify-send"
cat >"$scratch/bin/hyprctl" <<'HYPR'
#!/bin/sh
[ "$1" = "--batch" ] && echo "$2" >>"$XDG_STATE_HOME/window-requests"
exit 0
HYPR
chmod +x "$scratch/bin/notify-send" "$scratch/bin/hyprctl"
for command in bash cat cmp cp install mkdir sed notify-send hyprctl dbus-daemon dbus-run-session dirname env fc-match ffmpeg pactl parec grep python3 quickshell sh timeout touch "${openers[@]}"; do
  ln -s "$(command -v "$command")" "$native_bin/$command"
done
XDG_STATE_HOME="$scratch/setup-state" PATH="$native_bin" run_shell_test "$root/tests/setup-runtime.qml" MICRO_PANDORA_SETUP_RUNTIME_OK
# An upgrade must ignore the retired player even if it is still installed.
ln -s "$scratch/bin/reject-external" "$native_bin/pithos"
mkdir -m 700 "$scratch/upgrade-runtime"
XDG_RUNTIME_DIR="$scratch/upgrade-runtime" XDG_DATA_HOME="$scratch/upgrade-data" XDG_STATE_HOME="$scratch/upgrade-state" PATH="$native_bin" MICRO_PANDORA_UPGRADE=1 \
  run_shell_test "$root/tests/setup-runtime.qml" MICRO_PANDORA_SETUP_RUNTIME_OK
grep -Fq 'action = "unset"' "$scratch/setup-state/window-requests"
grep -Fq 'action = "set"' "$scratch/setup-state/window-requests"
for state in setup-state upgrade-state; do
  printf '%s\n' install-omarchy --version 1.0.1 | cmp - "$scratch/$state/update-install"
done
test -s "$XDG_DATA_HOME/applications/io.github.micro23.MicroPandora.desktop"
test -s "$XDG_DATA_HOME/icons/hicolor/256x256/apps/io.github.micro23.MicroPandora.png"
(
  export XDG_RUNTIME_DIR="$scratch/reload-runtime" XDG_STATE_HOME="$scratch/reload-state"
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  ffmpeg -nostdin -loglevel error -f lavfi -i sine=frequency=440:duration=25 "$scratch/fixture.mp3"
  for stage in start playing paused stopped; do
    export MICRO_PANDORA_RELOAD="$stage"
    run_shell_test "$root/tests/shell-reload.qml" MICRO_PANDORA_RELOAD_OK
    if [[ $stage == start ]]; then
      MICRO_PANDORA_PREVIOUS_STREAM="$(sed -n 's/.*STREAM \(Micro-Pandora [a-f0-9]*\) POSITION .*/\1/p' "$scratch/runtime.log")"
      MICRO_PANDORA_PREVIOUS_POSITION="$(sed -n 's/.*POSITION \([0-9]*\).*/\1/p' "$scratch/runtime.log")"
      test -n "$MICRO_PANDORA_PREVIOUS_STREAM"
      test -n "$MICRO_PANDORA_PREVIOUS_POSITION"
      export MICRO_PANDORA_PREVIOUS_STREAM MICRO_PANDORA_PREVIOUS_POSITION
      sleep 4.2
    fi
  done
  echo "Native audio survived shell restarts. Pause, resume, stop and sign-out passed."
)
if [[ -e "$XDG_RUNTIME_DIR/unexpected-external" || -e "$scratch/upgrade-runtime/unexpected-external" ||
      -e "$scratch/reload-runtime/unexpected-external" ]]; then
  echo "Unexpected external command during playback tests" >&2
  cat "$scratch"/*runtime/unexpected-external >&2
  exit 1
fi
echo "Omarchy install and all player and sign-in checks passed."
