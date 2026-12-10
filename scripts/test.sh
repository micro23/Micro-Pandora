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
id=$(jq -er '.id' "$root/manifest.json")
ui=$(dirname "$(jq -er '.entryPoints.panel' "$root/manifest.json")")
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
  listPlugins) jq '[{id}]' "$XDG_CONFIG_HOME/omarchy/plugins/$id/manifest.json" ;;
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
  local input="$1" marker="$2"
  cp "$input" "$scratch/shell.qml"
  if ! timeout 18 dbus-run-session -- quickshell -p "$scratch" --no-color >"$scratch/runtime.log" 2>&1 ||
      ! rg -q "$marker" "$scratch/runtime.log"; then
    cat "$scratch/runtime.log" >&2
    return 1
  fi
}

# The existing-player suite needs to exercise the Pithos controls even on machines without Pithos.
printf '#!/bin/sh\nexit 1\n' >"$scratch/bin/pithos"
chmod +x "$scratch/bin/pithos"
run_shell_test "$root/tests/runtime.qml" MICRO_PANDORA_RUNTIME_OK

# Simulate the browser lifecycle and MPRIS metadata, with a trap for any legacy playback call.
cat >"$installed/helpers/pandora-web" <<'WEB'
#!/bin/bash
set -eu
case "$1" in
  --status) ;;
  --open) touch "$XDG_RUNTIME_DIR/test-web-opened" ;;
  *) exit 1 ;;
esac
pid=0
if [[ -e "$XDG_RUNTIME_DIR/test-web-opened" ]]; then pid=4567; fi
printf '{"available":true,"pithosInstalled":false,"pid":%s}\n' "$pid"
WEB
cat >"$installed/helpers/pithosctl" <<'LEGACY'
#!/bin/sh
touch "$XDG_RUNTIME_DIR/unexpected-pithos"
exit 2
LEGACY
run_shell_test "$root/tests/web-runtime.qml" MICRO_PANDORA_WEB_RUNTIME_OK
test ! -e "$XDG_RUNTIME_DIR/unexpected-pithos"
echo "Omarchy install and both Quickshell playback modes passed."
