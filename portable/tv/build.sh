#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk=${ANDROID_JAR:-"${ANDROID_HOME:-}/platforms/android-35/android.jar"}
tools=${BUILD_TOOLS:-"${ANDROID_HOME:-}/build-tools/35.0.1"}
export PATH="$JAVA_HOME/bin:$tools:$PATH"
unsigned=false
case "${1:-}" in
  --unsigned) unsigned=true ;;
  "") ;;
  *) echo "Usage: bash build.sh [--unsigned]" >&2; exit 2 ;;
esac
bash fetch.sh
# All three variants share the same Java code. Build a fresh DEX once, so
# no split can inherit stale classes or differ from the universal package.
mkdir -p build
common=$(mktemp -d "$PWD/build/compile.XXXXXXXX")
trap 'rm -rf -- "$common"' EXIT
mkdir -p "$common/classes" "$common/dex"
javac --release 8 -encoding UTF-8 -classpath "$sdk:deps/chaquopy_java.jar" -d "$common/classes" ./*.java
jar cf "$common/player.jar" -C "$common/classes" .
d8 --min-api 24 --lib "$sdk" --output "$common/dex" "$common/player.jar" deps/chaquopy_java.jar
package_tv() {
  out="build/$1"
  python3 pack.py "$1"
  aapt package -f -M AndroidManifest.xml -S "$out/res" -A "$out/assets" -I "$sdk" -0 imy -F "$out/base.apk"
  (cd "$out" && zip -q -D -r base.apk lib && zip -qj base.apk "$common/dex/classes.dex")
  zipalign -f -P 16 4 "$out/base.apk" "$out/align.apk"
  zipalign -c -P 16 4 "$out/align.apk"
  python3 verify_native.py "$out/align.apk" "$1"
  if "$unsigned"; then
    aapt dump badging "$out/align.apk" | grep -E 'native-code|package:|leanback-launchable'
    return
  fi
  umask 077
  key=${TV_KEYSTORE:-build/local.jks}
  password=${TV_PASSWORD_FILE:-build/local.pass}
  if [ ! -e "$key" ] && [ "$key" = build/local.jks ] && [ "$password" = build/local.pass ]; then
      openssl rand -hex 30 > "$password"
      keytool -genkeypair -keystore "$key" -alias microtv -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Micro-Pandora Local TV" -storepass:file "$password"
  fi
  apksigner sign --ks "$key" --ks-pass "file:$password" --out "$out/tv.apk" "$out/align.apk"
  apksigner verify --verbose "$out/tv.apk"
  aapt dump badging "$out/tv.apk" | grep -E 'native-code|package:|leanback-launchable'
}

for target in tv armeabi-v7a arm64-v8a; do
  package_tv "$target"
done
