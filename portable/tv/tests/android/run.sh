#!/usr/bin/env bash
# Run from any directory after an unsigned TV build. No ADB or signing step.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $# == 0 ]]; then set -- 24 25 28 30 35; fi
if [[ $# == 1 && $1 == all ]]; then set -- {24..35}; fi
for api in "$@"; do
  case "$api" in
    2[4-9]|3[0-5]) ;;
    *) echo "Choose Android API levels 24 through 35 or use all." >&2; exit 2 ;;
  esac
done
if [[ -n ${JAVA_HOME:-} ]]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
sdk=${ANDROID_JAR:-"${ANDROID_HOME:-}/platforms/android-35/android.jar"}
if [[ ! -f build/tv/assets/AdwaitaSans-Regular.ttf || ! -f deps/chaquopy_java.jar || ! -f "$sdk" ]]; then
  echo "Build the unsigned TV app first and set ANDROID_HOME or ANDROID_JAR." >&2
  exit 1
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/micropandora-ui.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
cp tests/android/pom.xml "$work/"
mvn -B -q -f "$work/pom.xml" org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies \
  -DoutputDirectory="$work/libs"
for library in "$work"/libs/*.aar; do
  unzip -p "$library" classes.jar > "${library%.aar}.jar"
done
# Mount the actual packaged fonts and artwork in Robolectric's AssetManager.
(cd build/tv && zip -qr "$work/assets.zip" assets -x 'assets/chaquopy/*')
javac --release 8 -encoding UTF-8 -cp "$sdk:deps/chaquopy_java.jar" -d "$work/classes" ./*.java
classpath="$work/classes:$work/libs/*:deps/chaquopy_java.jar"
javac --release 11 -encoding UTF-8 -cp "$classpath" -d "$work/classes" tests/android/PlayerLifecycleTest.java
# A fresh VM per API keeps the peak heap bounded even on a small development Mac.
for api in "$@"; do
  echo "Android API $api"
  java -Xmx820m -Djava.awt.headless=true -Dtv.assets="$work/assets.zip" \
    -Drobolectric.dependency.repo.url=https://repo.maven.apache.org/maven2 \
    -Drobolectric.enabledSdks="$api" -cp "$classpath" org.junit.runner.JUnitCore \
    org.micro23.micropandora.tv32.PlayerLifecycleTest | tee "$work/junit.log"
  grep -Eq '^OK \([1-9][0-9]* tests?\)' "$work/junit.log" || {
    echo "No TV Activity tests completed on API $api." >&2
    exit 1
  }
done
