#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
id=io.github.micro23.micro-pandora
plugin="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/$id"

"$root/scripts/validate.sh"
if [[ $(realpath -m "$plugin") != "$root" ]]; then
  "$root/helpers/install-copy" "$root" "" "--recover-synced-install"
fi
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
for attempt in {1..40}; do
  if omarchy plugin enable "$id"; then break; fi
  if (( attempt == 40 )); then exit 1; fi
  sleep .15
done
"$root/helpers/setup-deps" --launcher
if "$root/helpers/setup-deps" --require; then
  printf 'Open Micro-Pandora from the Omarchy launcher or bar to listen.\n'
else
  printf 'Micro-Pandora is installed. Open it from the launcher or bar to finish playback setup.\n' >&2
fi
