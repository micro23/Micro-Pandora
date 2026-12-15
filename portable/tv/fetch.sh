#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p deps
base=https://repo.maven.apache.org/maven2/com/chaquo/python
while read -r sha dest; do
    if [ -e "$dest" ] && echo "$sha  $dest" | shasum -a 256 -c - >/dev/null; then continue; fi
    item=${dest##*/}
    case "$item" in
        certifi.whl) url=https://files.pythonhosted.org/packages/6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl ;;
        *.zip) url="$base/target/3.11.14-0/target-3.11.14-0-$item" ;;
        *) name=${item%%[-.]*}; url="$base/runtime/$name/16.1.0/$name-16.1.0${item#$name}" ;;
    esac
    curl -fsSL "$url" -o "$dest"
done < dependencies.sha256
shasum -a 256 -c dependencies.sha256
