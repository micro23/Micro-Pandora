#!/usr/bin/env bash
# Rebuild every shipped Qt shader in isolation and compare the actual bytes.
set -euo pipefail
cd "$(dirname "$0")/.."
qsb=$(command -v qsb || command -v pyside6-qsb || echo /usr/lib/qt6/bin/qsb)
"$qsb" --version
build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
ui=$(python3 -IS -c 'import json,pathlib; print(pathlib.Path(json.load(open("manifest.json"))["entryPoints"]["panel"]).parent)')
shopt -s nullglob
sources=("$ui"/*.frag "$ui"/*.vert)
bundles=("$ui"/*.qsb)
if (( ${#sources[@]} == 0 || ${#sources[@]} != ${#bundles[@]} )); then
  echo "Expected one compiled bundle for every fragment/vertex shader." >&2
  exit 1
fi
for src in "${sources[@]}"; do
  out="$build/${src##*/}.qsb"
  "$qsb" --qt6 --qsbversion 64 -o "$out" "$src"
  if command -v sha256sum >/dev/null; then
    sha256sum "$src" "$src.qsb" "$out"
  else
    shasum -a 256 "$src" "$src.qsb" "$out"
  fi
  cmp -- "$src.qsb" "$out"
  printf 'Byte match for %s\n' "$src.qsb"
done
