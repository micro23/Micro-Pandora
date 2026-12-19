# Micro-Pandora for Fire TV

The app targets ARM Fire TV and Android TV devices with Android API 24 or later. Choose `armeabi-v7a` for a 32-bit OS or `arm64-v8a` for a 64-bit OS. Older updaters and users unsure of their OS can use the universal APK. It uses the repository's Pandora helpers through Chaquopy, with a native remote interface and OpenGL ES effects. Its package ID stays `org.micro23.micropandora.tv32` for in-place updates of the early TV builds.

## Sign-in

**Keep me signed in** stores your login encrypted with Android Keystore so the app can renew its Pandora session automatically. You can turn it off at sign-in. A sign-in from an older TV build may require one more sign-in when its token expires, because those builds didn't keep your login. Sign out to remove it.

## Touch controls

Tap a station to play, hold a station to pin or unpin it, and swipe vertically to browse. Tap the playback row to use its buttons.

## Using the remote

When signed in, launch into a centered grid of up to 16 station covers. Move with the D-pad and press Select to play or Menu to pin or unpin a card. Move up from the top row to search, add stations or open Settings.

During playback, press Menu to choose an effect, Random or Off. Random cycles through all seven effects in shuffled order, switching every 30 seconds during playback. Press Down from the playback controls for a full-screen view. In full screen, the track, artist and album appear along the bottom. Press Left to show or hide synced lyrics. The current line appears above the upcoming line, with word highlights when timing is available. Right cycles through the seven effects, then Random, then back to Spectrum. Use Select to pause or resume, and Back to return. Press Rewind or Previous to open Stations with the current station highlighted. Press again to hide the list and focus Play. Playback continues throughout.

From Play, press Left once for **Tired of this song**, again for **Thumbs down**, and once more to open **Stations**. Press Right from Play for Skip and again for **Thumbs up**. Press Select to use the highlighted button.

Stations closes when your selected station starts playing. Turn off **Settings → Auto-hide Stations** to keep the list open. From a station row, press Right for the rating controls or Back for Play. Press Next or Fast Forward to skip one song when Pandora allows it, including in full screen. Use the TV remote for volume.

The Stations panel shows seven rows. Visible rows load station artwork from Pandora in the background. A radio icon appears when artwork is unavailable. The solid highlight follows remote focus, and the playback indicator marks the current station. Press Left on a station to pin or unpin it. Pinned stations appear first. Search and Add open the Pandora catalog. If Pandora declines the catalog request, add the station on the same account in the official Pandora app or website, then choose **Refresh saved** in the search dialog to reload your collection without restarting.

In Settings, choose **Manage stations** to open the full-screen editor. Use Up and Down to browse, Left or Right to choose Rename or Remove, and Select to open the dialog. Removal affects your Pandora account on all devices. Back returns to Settings.

## Updates

The app checks GitHub automatically while active, at most once every 12 hours. Use **App updates** to check manually. A newer stable TV release downloads to private storage. The app verifies the download size, SHA-256, package ID, version and signing identity before offering installation. Confirm the system installer prompt. If Fire OS asks, allow installation from Micro-Pandora first.

## Build

Set JAVA_HOME to JDK 17 and ANDROID_HOME to an Android SDK with platform 35 and build-tools 35.0.1. Install Bash, Python 3.11, curl, shasum, zip and OpenSSL. From the repository root run

```sh
bash portable/tv/build.sh
adb install -r portable/tv/build/tv/tv.apk
```

The build downloads pinned Chaquopy, Python and certifi artifacts and verifies dependencies.sha256. Local builds generate a development key under build/. Keep it for subsequent development installs. A different key cannot upgrade a published build.

For releases set TV_KEYSTORE and TV_PASSWORD_FILE to absolute paths to the original private keystore and password file outside the checkout. Back up both securely. Set the manifest versionCode to major × 1000000 + minor × 10000 + patch × 100. Attach `build/tv/tv.apk` as `Micro-Pandora-FireTV.apk` and each `build/<abi>/tv.apk` as `Micro-Pandora-FireTV-<abi>.apk` to the stable `vX.Y.Z` release. Versions before 1.4.0 require the one-time `tv-v1.4.0` compatibility release with the identical APK and `--latest=false`.

## Tests

```sh
cd portable/tv
python3 -m unittest test_port test_updates
mkdir -p build/tests
javac -d build/tests Stereo.java Shuffle.java RenderBudget.java StationGrid.java PlaybackControls.java tests/*.java
java -cp build/tests org.micro23.micropandora.tv32.AudioTest
java -cp build/tests org.micro23.micropandora.tv32.BudgetTest
java -cp build/tests org.micro23.micropandora.tv32.StationGridTest
java -cp build/tests org.micro23.micropandora.tv32.PlaybackControlsTest
```
