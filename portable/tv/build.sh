#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk=${ANDROID_JAR:-"${ANDROID_HOME:-}/platforms/android-35/android.jar"}
tools=${BUILD_TOOLS:-"${ANDROID_HOME:-}/build-tools/35.0.1"}
export PATH="$JAVA_HOME/bin:$tools:$PATH"
bash fetch.sh
package_tv() {
  out="build/$1"
  python3 pack.py "$1"
  mkdir -p "$out/classes" "$out/dex"
  aapt package -f -M AndroidManifest.xml -S "$out/res" -A "$out/assets" -I "$sdk" -0 imy -F "$out/base.apk"
  javac --release 8 -encoding UTF-8 -classpath "$sdk:deps/chaquopy_java.jar" -d "$out/classes" ./*.java
  jar cf "$out/player.jar" -C "$out/classes" .
  d8 --min-api 24 --lib "$sdk" --output "$out/dex" "$out/player.jar" deps/chaquopy_java.jar
  (cd "$out" && zip -q -r base.apk lib && zip -qj base.apk dex/classes.dex)
  zipalign -f 4 "$out/base.apk" "$out/align.apk"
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
