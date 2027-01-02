#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build"
target=preview-phone
variant=tv
suite=WinampPhoneTest
if [[ ${1:-} == --tv ]]; then
  shift
  target=preview
  variant=armeabi-v7a
  suite=WinampTVFlow
fi
tv="$out/$target/portable/tv"
sdk=${ANDROID_JAR:-"$ANDROID_HOME/platforms/android-35/android.jar"}
apk=${1:-"$tv/build/$variant/align.apk"}
test -f "$apk" || { echo "Build the $target APK first." >&2; exit 1; }
if [[ -n ${JAVA_HOME:-} ]]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
work=$(mktemp -d "${TMPDIR:-/tmp}/winamp-phone.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
libs=${WINAMP_TEST_LIBS:-"$work/libs"}
if [[ -z ${WINAMP_TEST_LIBS:-} ]]; then
  mvn -B -q -f "$tv/tests/android/pom.xml" org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies \
    -DoutputDirectory="$libs"
  for library in "$libs"/*.aar; do
    unzip -p "$library" classes.jar > "${library%.aar}.jar"
  done
fi
cp="$work/classes:$libs/*:$tv/deps/chaquopy_java.jar"
javac --release 8 -encoding UTF-8 -cp "$sdk:$tv/deps/chaquopy_java.jar" -d "$work/classes" "$tv"/*.java
javac --release 11 -encoding UTF-8 -cp "$cp" -d "$work/classes" "scripts/$suite.java" scripts/WinampDialogChecks.java scripts/WinampAccountChecks.java
java -Xmx1200m -Djava.awt.headless=true -Dtv.assets="$apk" -Dtv.output="$out" \
  -Drobolectric.graphicsMode=NATIVE -Drobolectric.enabledSdks=30 -cp "$cp" \
  org.junit.runner.JUnitCore org.micro23.micropandora.tv32.$suite
