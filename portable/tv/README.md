# Micro-Pandora for Fire TV and Android TV

Use the **universal ARM APK** if you are unsure which version to install. A 64-bit chip or 4K panel can run a 32-bit Android system. Both ARM builds use the same package ID, `org.micro23.micropandora.tv32`, so existing installations keep their settings. The updater matches the running app's bitness against the device's supported ABIs.

## TV compatibility

In TV 1.4.83 or later, open **Settings** and highlight **App updates** or **Update preferences**. The right panel shows the model, platform, Android API level, update ABI, player resolution and graphics status. Highlighting a row does not start a check or installation. A TV may present a 1080p app surface on a 4K panel.

| Platform | Android API | What to install |
| --- | --- | --- |
| Fire OS 6 | 25 | Universal ARM or the matching ARM build |
| Fire OS 7 | 28 | Includes AFTDCT31 with a 32-bit system |
| Fire OS 8 | 29–30 | Includes AFTHY7ABBA and AFTKRT with 32-bit systems |
| Fire OS 14 and 16 | 31–34 and 35–36 | Match the running ARM architecture |
| Android TV and Google TV, including TCL | 24 and later | `armeabi-v7a` for 32-bit, `arm64-v8a` for 64-bit |
| ChromeOS with Android apps | 24 and later | Requires support for one of the two ARM ABIs, including through translation |

These are compatibility targets. Specific firmware and remote behavior require hardware checks. Consult [Amazon's Fire OS table](https://developer.amazon.com/docs/fire-tv/fire-os-overview) and [device identification guide](https://developer.amazon.com/docs/device-specs/identify-fire-tv-devices). Fire OS 5 falls below the minimum. Vega OS, Roku OS, Tizen, webOS and tvOS require separate apps. On those TVs, an attached compatible Fire TV or Android TV device can run this APK.

The player fits its 16:9 stage inside the available window. OpenGL ES 3 enables the full effect set. A missing context or unsupported shader uses an audio-responsive Canvas spectrum, with ambient motion for live radio. Starling and Off keep their normal behavior. The saved selection stays intact. The direct fullscreen surface remains limited to the qualified AFTKRT configuration.

## Sign-in

**Keep me signed in** stores your login encrypted with Android Keystore so the app can renew its Pandora session automatically. You can turn it off at sign-in. A sign-in from an older TV build may require one more sign-in when its token expires, because those builds didn't keep your login. Sign out to remove it.

## Touch controls

Tap a station to play. Tap its pin or hold the station to pin or unpin it. Swipe vertically to browse. Tap × to clear a search.

## Using the remote

When signed in, launch into a centered grid of up to 16 station covers. After the first successful load, the TV restores a private copy of your stations with your saved sign-in and refreshes it while you browse or start playback. Signing out clears that copy. On a first load with more than 50 stations, you can browse the first page while the others arrive.

Move with the D-pad and press Select to play or Menu to pin or unpin a card. Move up from the top row to search stations, add a station or open Settings.

On the player and station grid, gamepad A and keypad Enter also select. Gamepad B and Escape go back. Back closes the current panel or search before leaving the launch grid. Android 13 and later also support the system Back callback.

Press Pause or Stop while a station or personal music source is opening to keep it paused when it becomes ready. Press Play to resume. If a download ends before the advertised track size, the player discards the partial file and offers a retry.

**My Stations** opens the saved library. Use **Local** for Hudson Valley or one of the 50 largest U.S. metro areas. Each metro has five stations. **Nationwide** includes national broadcasts and 100 popular U.S. stations. Move through long lists in pages of 30. The player does not request your location.

Use **Filter** for a name, city, frequency or call sign. Select a directory result to listen. To keep a station, pin it with Menu on the grid or Left in the drawer, or use **Add Station** and choose **Add only** or **Add and play**. Back returns to the previous search. Opening My Stations directly clears the search. Unpinning a station you added keeps it in your library until you remove it.

Earlier versions saved every live station you played. Existing pins and custom names stay visible. Older radio rows without a pin or custom name remain available in station management and search. Pin or add one to restore it to My Stations. Listener preferences stay on this TV.

The app bundles logos for Hudson Valley, the metro lists and Nationwide. Other results can reuse cached logos. A broadcast tower and call sign or frequency identify stations without artwork.

### Android radio directory sources

The TV build merges [the TV directory](radio-directory.json) into the shared catalog by station ID. The [Census Bureau 2025 estimates](https://www.census.gov/data/tables/time-series/demo/popest/2020s-total-metro-and-micro-statistical-areas.html) determine metro order by resident population, excluding Puerto Rico. The picker lists the principal cities alphabetically and uses the Norfolk radio market for Virginia Beach.

The January 2027 snapshot uses the [iHeart U.S. catalog](https://api.iheart.com/api/v2/content/liveStations?countryCode=US&limit=500&offset=0) ranked by its cume field. Eligibility requires an active U.S. listing, a public HTTPS source without an embedded access key and a station logo. The national ranking is specific to that provider. Metro lists use the five highest ranked eligible listings for the associated city and state. Shared station IDs and artwork are reused across lists.

The iHeart image IDs in the directory correspond to the provider's 320-pixel catalog artwork. The additional network marks come from TuneIn station profiles, NPR and Radio Paradise app artwork, and NBC News Radio on iHeart. Each mark belongs to its respective owner. The build reads local files only. When refreshing the snapshot, preserve saved IDs, verify station identity and check art in all three unsigned packages with the tests below.

Press Select on Play or the remote’s Play/Pause button to pause or rejoin the current broadcast. The player keeps the station logo, shows connection status and adds song and artist when the station supplies them. In full screen press Left for scrollable lyrics when a match is available or Right for ambient visuals. The live effects use gentle motion independent of the music. Song feedback and skip return with Pandora. See the [shared directory notes](../README.md#live-radio-on-desktop).

On a fresh install, the visualizer starts in **Random**, synced lyrics are **On**, and the current **Album cover** fills the player behind every effect. Full screen and Off use the same artwork. If a track has no picture, the player uses a neutral background until the next cover arrives.

In **Settings → Player background**, press Select to cycle through **Album cover**, **Album colors** (the previous soft wash), **Dark mode** and **Light mode**. The choice is saved immediately. Upgrades retain existing Dark and Light selections. Listeners who used Album cover now see the full artwork while effects play.

During playback, choose the compact Full screen button beside Stations or press Down from the playback controls. Tap the visualizer to return, or use remote Back, Up or Down. Full screen has no separate Exit pill. Press Menu to choose an effect, Random or Off. Random cycles through all seven effects in shuffled order, switching every 30 seconds during playback. The track, artist and album appear in a tightly measured card only in full screen; the ordinary player does not duplicate its center song details. Press Left to show or hide synced lyrics. The current phrase stays in one color with a smaller preview below it. Fast lines stay together, long lines fit the available space, and the shading follows the width of the text. Right cycles through the seven effects, then Random, then back to Spectrum. Use Select to pause or resume, and Back to return. Press Rewind or Previous to open Stations with the current station highlighted. Press again to hide the list and focus Play. Playback continues throughout.

From Play, press Left once for **Snooze (Tired of this song)**, again for **Thumbs down**, and once more to open **Stations**. Press Right from Play for Skip and again for **Thumbs up**. Press Select to use the highlighted button.

Stations closes when your selected station starts playing. Turn off **Settings → Auto-hide Stations** to keep the list open. From a station row, press Right for the rating controls or Back for Play. Press Next or Fast Forward to skip one song when Pandora allows it, including in full screen. Use the TV remote for volume. The TV app does not offer a Previous song button for Pandora; supported Android Now Playing surfaces can show distinct Thumbs down, Snooze, and Thumbs up actions when Pandora allows them.

The Stations panel shows seven rows. The grid, drawer and editor reuse decoded artwork. Saved station art also stays in private storage across restarts. The player loads nearby rows from disk and downloads missing covers when they become visible. Search art stays in memory. Removing a station or signing out clears saved images no longer in use. A radio icon appears when artwork is unavailable. The solid highlight follows remote focus, and the playback indicator marks the current station. Press Left on a station to pin or unpin it. Pinned stations appear first. **Filter** includes live radio when using the Pandora library.

Choose **Add Station** and search Pandora for an artist, song or genre. For a Pandora result, choose **Add only** to keep listening or **Add and play** to switch stations. Press Back from the results to return to your saved stations and previous filter. If search is unavailable, add the station at pandora.com with the same account and choose **Add Station → Refresh** on the TV. Personal audio still has **Add Music**.

In Settings, choose **Manage stations** to open the full-screen editor. Use Up and Down to browse, Left or Right to choose Rename or Remove, and Select to open the dialog. Removing a Pandora station affects your Pandora account on all devices. Removing a broadcast affects only this TV. Back returns to Settings.

## Updates

Automatic checks and downloads are on by default. The app checks on opening when due, then every 12 hours. Android can also batch a network-constrained check after the app closes or the TV restarts. Sleep, force-stop and vendor restrictions can delay these jobs. Foreground checks recover independently, retrying failures after 5 minutes with increasing delays up to 2 hours. **App updates** forces a fresh check even with a cached APK. **Update preferences** can disable automatic checks.

The client compares the HTTPS TV mirror with stable TV releases from this repository. An unavailable or lagging mirror can be covered by the official GitHub release. The updater requires the exact ABI, file size, SHA-256, package ID, newer version, compatible minimum SDK and pinned release signer. Interrupted downloads resume only for the same digest. Matching verified bytes can be reused. Changed bytes for an existing build or an unconfirmed cache block installation.

If the newest release is still uploading and neither source has the APK for your TV, the app keeps the partial download and retries later. Use **App updates** to check again immediately.

The app waits for playback and buffering to stop before offering an automatic update. Allow installs from Micro-Pandora if Fire OS asks. Android 11 and earlier require user confirmation. On Android 12 or later **Install when idle** is available by opt-in. Only a focused player with playback stopped can request an automatic installation. Android may still require approval. The background job never starts the installer.

## Private Orbit comparison build

The comparison manifest flag adds **Orbit: Clipped Globe** and **Orbit: Indexed Rings** to the Visualizer menu alongside the normal **Orbit** control. The clipped mode avoids drawing nearly transparent halo pixels at native resolution; the indexed mode reuses ring vertices. All three use the same audio response, clock, planet texture and layout. Neither test mode enters Random or saves its private choice as the standard renderer ID.

Compare them one at a time in the same playing session, keeping fullscreen, lyrics, display size and station fixed. After each switch, allow the layout to settle and collect 20 seconds of `MicroField` FPS windows with the matching variant label. An on-device fallback is labeled explicitly and must not count toward that variant. Omit the comparison manifest flag from public packages.

## Build

Set JAVA_HOME to JDK 17 and ANDROID_HOME to an Android SDK with platform 35 and build-tools 35.0.1. Install Bash, Python 3.11, curl, shasum, zip and OpenSSL. From the repository root run

```sh
bash portable/tv/build.sh
adb install -r portable/tv/build/tv/tv.apk
```

The build downloads pinned Chaquopy, Python and certifi artifacts and verifies dependencies.sha256. Local builds generate a development key under build/. Keep it for subsequent development installs. A different key cannot upgrade a published build.

For releases set TV_KEYSTORE and TV_PASSWORD_FILE to absolute paths to the original private keystore and password file outside the checkout. Back up both securely. Set the manifest versionCode to major × 1000000 + minor × 10000 + patch × 100. Attach `build/tv/tv.apk` as `Micro-Pandora-FireTV.apk` and each `build/<abi>/tv.apk` as `Micro-Pandora-FireTV-<abi>.apk` to a separate `tv-vX.Y.Z` release targeting the exact tested TV source commit, with `SHA256SUMS` and `--latest=false`. The TV version is independent of the desktop `manifest.json` and desktop tags. Verify all three APKs against the pinned certificate before publishing.

## Tests

Use a disposable checkout. The unsigned build regenerates the three output folders, compiles the shared Java code once and checks the actual packaged native libraries, including embedded Python modules. It checks [16 KB page support](https://developer.android.com/guide/practices/page-sizes) on ARM64 and produces `align.apk` in each folder without accessing a signing key. Those files are for verification only. The bridge tests import the freshly packaged code.

```sh
cd portable/tv
bash build.sh --unsigned
python3 -m unittest test_port test_updates test_native
mkdir -p build/tests
javac -encoding UTF-8 -d build/tests AlbumBackdrop.java AlbumPalette.java Murmuration.java Stereo.java Shuffle.java StationGrid.java StationArtQueue.java AudioRequests.java PlaybackControls.java MusicCatalog.java SaturnLayout.java SaturnMotion.java OrbitComparison.java StationDrawerNav.java UpdateInstallPolicy.java ReleaseVersion.java VisualizerFrameState.java LyricPages.java NebulaClip.java VisualizerPipelineStats.java DirectPresentDeadline.java DirectPresentationPolicy.java HeaderControls.java TvControlLayout.java TvCompatibility.java TransportPalette.java tests/*.java
for test in tests/*Test.java; do
  java -cp build/tests org.micro23.micropandora.tv32.$(basename "$test" .java)
done
```

The host tests exercise platform and installer rules across API 24–37. For a new model, confirm the app opens, sign-in and saved stations work, and the highlighted update row reports the expected version and architecture. Try D-pad, Select, Back, media keys, search, drawer, fullscreen, all seven effects, Random and Off. Check pause, resume, sleep, returning from Settings and an interrupted network. Verify audio and artwork on a test account before promoting a release.

### Android Activity tests

After the unsigned build, use Maven 3.9 and JDK 17 with desktop font support to run `bash tests/android/run.sh` from `portable/tv`. The default checks APIs 24, 25, 28, 30 and 35. Run `bash tests/android/run.sh all` for every API from 24 through 35, or choose individual versions with `bash tests/android/run.sh 24 33 35`. The first run downloads Robolectric and the selected Android runtimes into the Maven cache.

These tests launch the TV Activity with packaged fonts and artwork, synthetic stations, a simulated media player and a local file provider. They exercise the remote, the software graphics fallback, long credits, delayed station selection, blocked imports, sign-out and update deferral. The Pandora worker stays blocked and no device or account is required. Check physical remotes, audio decoding and GPU output separately on representative TVs.

### Contour geometry checks

Use JDK 17, the Android 35 platform jar, and the pinned Chaquopy jar from
`fetch.sh`. This exercises the actual Spectrum, Mirror and Echo mesh builders on
the host, with no graphics context or signing step.

```sh
sdk="${ANDROID_JAR:-$ANDROID_HOME/platforms/android-35/android.jar}"
mkdir -p build/geometry
javac --release 8 -encoding UTF-8 -cp "$sdk:deps/chaquopy_java.jar" -d build/geometry *.java tests/render/ContourBench.java
java -cp "build/geometry:$sdk:deps/chaquopy_java.jar" org.micro23.micropandora.tv32.ContourBench
```

Compare hashes on the same JDK to check vertex parity. The median includes
geometry generation and the direct buffer copy. It excludes GPU and display
time, so it cannot establish frame rates on a TV.

### Prism render performance

The TV renderer loads a mipmapped glass texture on first use and draws live
light with two triangle meshes. If allocation or compilation fails, it uses
the shared single-pass shader. To update the glass geometry, run
`python3 portable/tv/bake_prism.py` with the desktop PySide6 dependencies
and an OpenGL 3.3 context. Commit the regenerated `prism-plate.png` with the
shader change. The APK build only needs the generated texture.

`tests/render/PrismBench.java` compares both paths in a 1920×1080 GLES3
pbuffer on Android. It checks that the frames are lit and change with
audio input while the clock stays fixed. The timed samples include the draw
and `glFinish`. They exclude readback, the Android compositor and playback.

From `portable/tv`, use the Android SDK and JDK above to prepare the probe.

```sh
python3 pack.py tv
mkdir -p build/probe
javac --release 8 -encoding UTF-8 -cp "$sdk:deps/chaquopy_java.jar" -d build/probe *.java tests/render/{PrismBench,CanvasBench}.java
jar cf build/probe.jar -C build/probe .
d8 --min-api 24 --lib "$sdk" --output build/probe-dex.jar build/probe.jar deps/chaquopy_java.jar
```

On a verified test device, put the dex jar, a local album cover and the
three packaged assets `prism-beam.frag`, `prism-plate.png` and `prism-light.vert`
in a temporary shell directory. From that directory run
`CLASSPATH="$PWD/probe-dex.jar" app_process /system/bin org.micro23.micropandora.tv32.PrismBench cover.png`.
Remove the temporary copy after the comparison. The probe needs no account
or installed APK.

For the Canvas fallback check, use the same dex jar with
`CLASSPATH="$PWD/probe-dex.jar" app_process /system/bin org.micro23.micropandora.tv32.CanvasBench`.
It checks two themes, panel and fullscreen bounds, silence and increasing
input levels. Both probes run offscreen. Use a read-only dex jar on newer Android versions.

### Compare measurements with Blood

[The optional tvcheck tool](tools/tvcheck/README.md) runs on the development computer. It compares two same-TV playback logs or summarizes the four timings from one or more complete PrismBench runs. Its [offline suite](tools/tvcheck/README.md#run-the-performance-and-compatibility-suite) measures audio, visualizer geometry, library indexing, CPU and peak memory. It also checks TV update and graphics policies across Android APIs 24–37. Keep each TV’s inputs separate, even when two TVs report the same GPU. Use the same image and resolution throughout a comparison. The Android build needs no Blood installation.

### Nebula render performance

Generate the local WebGL2 A/B page with `python3 tests/nebula_proxy.py /tmp/nebula.html`
(Pillow required). Open it in an isolated WebGL2 browser profile. The default
compares the historical TV release shader with the checkout shader at 1080p
and 4K in fullscreen, lyric, paused, panel, and drawer layouts. Query options:
`?scale=2,4&repeats=24`, or add `&scene=full` / `&scene=embedded`.
The page verifies framebuffer parity, including exact output with and without
the embedded scissor, and reports GPU timings where timer queries are available.
These results are shader proxies; qualify the native Android renderer separately.

For Fire TV A/B, compare identical playback and layouts at the same EGL
resolution on the same device. Collect at least 30 seconds of `MicroField`
render FPS per layout, including fullscreen with lyrics; check moving cloud
detail, palette, paused frames, and returning to the player. Verify recent
Fire TV and lower-powered hardware before promoting a TV feed. The parallel
`Visualizer pipeline` line records incoming producer cadence, TextureView
consumer callback cadence, and p95 queue delay, CPU-side draw calls, and
CPU-side EGL swap wait. It separates a starved producer from downstream
backpressure, but is not a GPU execution timer or a panel refresh measurement.

### Internet-facing TV update mirror

New Android/Fire TV builds check the first-party HTTPS TV-only manifest at
`/micro-pandora-tv/v1/latest.json`. There is no account sign-in, API token, or
Chick-Flix access involved. The mirror only serves the public original signed
TV APKs and selects an exact variant for the current ARM process ABI and OS
version. The on-device installer retains the package/signature/newer-build
checks, Android approval, and existing Install when idle behavior. Older builds
continue checking public GitHub; desktop release/update channels are separate.

On the mirror host, schedule the following command hourly with Python 3.9 or newer, a working JDK and Android SDK build-tools. Keep `sync_https_mirror.py`, `stage_https_mirror.py` and `updates.py` together outside the public directory. Run with `--dry-run` first to verify all three APKs without publishing. Use a dedicated owner-controlled directory with a private, writable parent on the same volume.

```sh
python3 -B sync_https_mirror.py "$TV_PUBLIC_ROOT" "$ANDROID_BUILD_TOOLS"
```

The job checks stable `tv-vX.Y.Z` releases independently of desktop Latest. It verifies GitHub digests, `SHA256SUMS`, the pinned signer, package, version, API 24 support and exact ABIs. It stages the two ARM APKs before switching `latest.json` atomically and keeps the prior manifest as a sibling named `<public-directory>.previous.json`. Existing APKs stay available. An error leaves the current feed in place. Investigate a nonzero exit before retrying. Publish a higher signed build for corrections. Do not replace an existing version's APKs. No device connection or GitHub credentials are needed.

To stage a mirror update offline, use the stable public GitHub `tv-vN.N.N` release REST
JSON and original APKs (both ARM splits) from that release. With a verified
Android SDK build-tools directory and JDK, run:

```sh
python3 stage_https_mirror.py release.json downloads new-public-root "$ANDROID_BUILD_TOOLS"
```

The script verifies release metadata, exact APK size/digest, package, build,
ABI, SDK, and original TV signer before assembling a small static tree. Stage
in a new owner-controlled directory. Serve only GET/HEAD for the exact manifest
and APK path pattern, with TLS, no redirects, no browsing, and no shared private
asset root. Stage APKs before atomically making the manifest available; retain
prior public files during cache drain. Never point the feed at unpublished
APKs. Release a new signed TV build to opt existing installations into the
mirror; build 1.4.49 will not switch itself. Older Android/Fire OS may still
display a confirmation prompt, even when downloads happen automatically.
