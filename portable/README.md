# Standalone Micro-Pandora

The desktop app loads the original full player, mini player, shaders and service from the version selected by [manifest.json](../manifest.json). The portrait iPhone layout uses the same playback, preferences, artwork, lyrics and visualizer components. Station browsing moves to a separate touch screen. Desktop and iPhone open Preferences when signed out. Desktop and iPhone show station cards whenever no track is loaded. The desktop mini player offers a compact station grid with pinned stations first. Click to play or hold and drag to reorder within a pin group. Use the arrows and Enter to play from the keyboard. Desktop keeps your drawer preference for later use. After selection, they return to Now Playing by default. Change **Preferences → Station list** to keep the list open after a selection.

## Open the player

- On Apple silicon, open `dist/Micro-Pandora.app`. Click either the album artwork or the meter beside the camera to open the mini player centered below them. With no island, click the single menu bar icon. Right-click for the app menu. Click away or press Escape to dismiss the mini player. Use **Open player** to restore the full window and **Quit Micro-Pandora** to exit. The player window has no native title bar; drag the unused top bar to move it. Closing the full window or pressing Command-W hides it and leaves playback running. Command-M minimizes it. Press Command-F to enter or leave full screen; press F to find stations and P to open Preferences. Escape leaves full screen first, then hides the player. Audio follows the system default output, including when Bluetooth headphones connect. Mac releases use a stable project signing certificate for Keychain continuity. They are not Apple notarized. Run `python portable/mac.py --release` on the signing Mac. It fails if the project identity is unavailable. Development builds elsewhere use ad hoc signing and can prompt again after a rebuild. Supported releases are macOS 26 and 27 on Apple silicon.
- On Windows x64, open `Micro-Pandora-Windows-x64.exe`. First launch unpacks the bundled runtime under LocalAppData. The ZIP is for older folder-based updaters. Press Escape to step back through menus and the station drawer. From Now Playing it hides the window in the tray while playback continues. Use the Windows title bar to drag, snap, minimize or maximize the player. Drag any edge or corner to resize it. You can also drag the unused toolbar space. Starting with 1.4.3, keep the app in a writable folder and use **Preferences → App updates → Install and restart** for future versions. Background downloads are on by default. The single-file updater replaces the EXE and keeps your settings.
- On Linux x86-64, extract `Micro-Pandora-Linux-x64.tar.gz` and open the `Micro-Pandora` executable inside the extracted folder. The bundle targets Ubuntu 24.04 or compatible newer Linux distributions with an X11/Wayland desktop and the system Qt audio/graphics dependencies. Install your distribution’s `secret-tool` and use an unlocked Secret Service keyring if you want remembered sign-in (Ubuntu: `libsecret-tools`; Arch: `libsecret`). Omarchy users can continue using the separate shell plugin and its update flow.
- On iPhone, use the Xcode project described below. A development team and device signing are required to install it. For updates, install over the existing app with the same bundle identifier and Apple app-identifier prefix so it can still access its saved login. An unsigned IPA or a re-signed build using a different identity may not be able to read it.
- On Fire TV, install [the TV APK](tv/README.md) for 32-bit or 64-bit ARM. Press **Menu** to choose a visualizer and **Down** from the playback controls for full screen. The remote controls volume through the TV.

Choose **Check connection** before signing in. The app uses the plugin's unofficial Pandora interface. You need a Pandora account in a supported region. After sign-in, the app opens the station cards when no station is selected. **Keep me signed in** saves your login so the app can renew an expired session automatically. Apple platforms use Keychain and Windows uses DPAPI for the signed-in Windows user. Sign out to clear the saved session.

On Mac, the app tries your saved session at launch. If macOS asks for access, verify the request is from **Micro-Pandora Keychain** for your Pandora sign-in. Choose **Always Allow** to remember that permission. If you cancel, you can retry with **Unlock saved sign-in** in Preferences.

On Windows, click the system tray icon for the mini player, right-click for the full player, or middle-click to pause or resume. Shift-click opens the menu, including Quit. On iPhone, hold a launch card to move it. Open **Preferences → Manage stations** to rename or confirm removal of one or more stations. Tap the stations icon to search, create or pin a station. Tap the gear for Preferences. In an unfiltered library, drag the six-dot handle to rearrange stations within a pin group. Swipe elsewhere on the row to scroll.

Choose **Random** in the visualizer menu to shuffle through all seven effects. The player changes effects every 30 seconds, and pausing playback pauses the countdown.

On iPhone, a network route change leaves buffered music playing. When a download or required playback request fails, the player retries with increasing delays up to 30 seconds. Tap Pause to cancel automatic resume. Stop, sign-out and changing stations cancel the old request.

On iPhone, AVAudioPlayer prepares each validated track in memory. The playback session uses the system's long-form music route, including stereo Bluetooth when available. Headphone disconnection pauses the player. A call can resume only the interrupted track and only if iOS recommends resuming and the listener hasn't pressed Pause. A finite UIKit background task covers the end event and next download. Pandora still determines the next song or ad. Extended outages can outlast the time iOS grants.

On a Mac with FFmpeg, run `python portable/stage.py` and `python portable/check_iphone_audio.py` to test the native player, spectrum analysis, track changes and widget pause during a delayed server response with the Qt event loop stopped. Run `swift test --package-path portable/widgets` for widget routing and artwork checks. On a provisioned phone, listen through dimming, locking, several complete tracks and waking. Test Next and Pause from the Lock Screen and disconnect and reconnect headphones. Check resumption after a call both with and without pressing Pause.

## Build locally

Run these commands from the repository root on a Mac with Python 3.12 and the Apple command line tools. The preview and Mac build use `build/app`. The Windows and iOS scripts stage the app separately and cache target runtimes locally.

```sh
python3.12 -m venv .venv
source .venv/bin/activate
python -m pip install -r portable/requirements.txt
python portable/stage.py
python build/app/main.py
python build/app/main.py --phone
```

Close each preview before starting the next one. Run the following commands to package or regenerate individual targets.

```sh
python portable/mac.py
python portable/windows.py
python portable/iphone.py
python portable/firetv.py
```

On Linux x86-64 run `python portable/linux.py` with the same Python 3.12 environment to bundle Linux-native Qt and Python. The Mac script builds for the host architecture, checks the signature, launches a smoke test, and archives the app. The Windows script cross-compiles a GUI launcher using Zig and bundles embedded CPython 3.13 and Qt for Windows. Desktop archives go in `dist/`.

The [Qt for Python iOS deployment tool](https://doc.qt.io/qtforpython-6/deployment/deployment-pyside6-ios-deploy.html) generates a device project at `build/iphone/deployment/ios_arm64/MicroPandora.xcodeproj`. Regenerate it after moving the repository because it contains local paths. Open it in full Xcode with the iOS SDK installed, select a development team under Signing & Capabilities, choose an attached iPhone, and run. The project includes the original icon, FFmpeg frameworks, system media commands and background audio mode. Regeneration replaces local project settings.

Build the [universal Fire TV APK](tv/README.md#build) with JDK 17 and Android SDK 35. The earlier arm64-only Qt build remains available as a separate developer target through `python portable/firetv.py`.

### Release setup on another Mac

Fetch the latest source and check for local edits before updating. Recreate the Python 3.12 environment above from `portable/requirements.txt`. Use full Xcode for the iPhone build and the [TV toolchain](tv/README.md#build) for Android. Check the active SDK with `xcrun --sdk iphoneos --show-sdk-version`. Run these checks independently on each Apple silicon release Mac.

1. Provision the existing dedicated Mac signing keychain and its unlock file in `~/Library/Application Support/micro23/MacReleaseSigning/`. Use a trusted encrypted transfer between your machines. Protect the folder with owner-only access. Keep secrets out of Git, shell arguments, logs and shared build archives.
2. Provision the original TV keystore and password file outside the checkout. Set `TV_KEYSTORE` and `TV_PASSWORD_FILE` to their absolute paths. Keep both together as a pair and preserve the originals. The generated development key has the same certificate name as the release key.
3. Export `JAVA_HOME` for JDK 17, `ANDROID_HOME` for the Android SDK and `BUILD_TOOLS` for the installed SDK build-tools directory. Run `python3 portable/signing_check.py` to check the Mac identity and TV certificate. An inaccessible or locked keychain can prevent this check. The final signed builds are the definitive test. If a newer Xcode changes the Keychain helper’s code identity, set `MICROPANDORA_SIGNED_HELPER` to the helper in the previous trusted signed release. The build checks both its original certificate and pinned code hash before reusing it.
4. Build and verify the app and every APK locally before publishing.

```sh
python portable/mac.py --release
bash portable/tv/build.sh
python3 portable/signing_check.py --app dist/Micro-Pandora.app \
  --apk portable/tv/build/tv/tv.apk \
  --apk portable/tv/build/arm64-v8a/tv.apk \
  --apk portable/tv/build/armeabi-v7a/tv.apk
```

The Mac check uses the updater’s designated requirement. The TV check verifies the signature and compares the certificate SHA-256 with the published v1.4.16 signer. A missing or mismatched signer blocks in-place updates. Recover the original identity from a known working Mac or secure backup before publishing.

### Build iPhone with CarPlay and widgets

From the latest `main` checkout on the signing Mac, install full Xcode with the iOS 26.4 SDK or newer. Use the Python environment from **Build locally** above.

```sh
python portable/iphone.py --carplay --widgets
open build/iphone-carplay-widgets/deployment/ios_arm64/MicroPandora.xcodeproj
```

Select the same team for MicroPandora and MicroPandoraWidgets. Use a profile with CarPlay Audio for the app and enable the shared widget Keychain group for both targets. Choose your iPhone as the destination and run MicroPandora. To export a signed IPA, use Product → Archive, then Distribute App in Organizer. The generated project contains absolute paths and should stay on the build Mac. Regenerating it resets local signing choices.

For phone-only development without CarPlay or widgets, run `python portable/iphone.py` and open the project under `build/iphone`.

### iPhone and CarPlay widgets

Run `python portable/iphone.py --widgets` and open `build/iphone-widgets/deployment/ios_arm64/MicroPandora.xcodeproj`. Use the same development team for **MicroPandora** and **MicroPandoraWidgets**. The app writes a compact snapshot of playback, cover art and the first three stations to a dedicated device-only Keychain group. Account credentials stay in the app's private group. Sign-out removes the snapshot.

Open the app once on iPhone, sign in and start a station. On iOS 26 or later, while parked, open **Settings → General → CarPlay → your car → Widgets → Add Widgets** and choose **Micro-Pandora**. You can also test both widgets from the iPhone Home Screen.

- **Player** shows artwork, song and artist in small and medium sizes. Use the controls for play/pause, next or thumbs up/down. When idle it offers station shortcuts.
- **Stations** shows the first three entries in your iPhone station order, with pins first. Pin or reorder stations in the app to change the shortcuts.

In StandBy, use the small widget and authenticate before tapping the controls. [Apple requires unlocking for widget interactions](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). System Now Playing stays available on the Lock Screen and for headphones. If a widget still shows the previous song, Play and Pause control the current session. Skip and ratings require a matching track.

Apple Watch uses the iPhone’s [Now Playing session](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter). It supplies cover art, track progress and media commands. When a track has no distinct artist, the station name can fill the second line. watchOS chooses which fields and controls to show. For a single player, leave **Preferences → Watch player** off. To see custom art, play/pause, thumbs up and next in the [Smart Stack](https://developer.apple.com/videos/play/wwdc2024/10068/), allow Live Activities for Micro-Pandora and turn Watch player on while the iPhone app is open. Requires watchOS 11 or later. The iPhone mirrors this Live Activity on its own Lock Screen and Dynamic Island. The system can still show Now Playing. Switching Watch player off removes the app’s Live Activity. Track artwork and commands update from the player, including while the phone window is inactive. No Watch companion install or notifications service is needed.

In the full CarPlay app, use the visualizer list to change the effect on the iPhone. Select Random again to advance to another effect. The dashboard uses native list controls and keeps animation on the phone.

[CarPlay widget buttons](https://developer.apple.com/documentation/widgetkit/adding-standby-and-carplay-support-to-your-widget) work on touchscreen displays. Other vehicles can display the widgets. The system controls the widget background and refresh timing. Widgets work independently of the CarPlay Home Screen app.

To include the widgets and the full CarPlay app together, run `python portable/iphone.py --carplay --widgets`. Open `build/iphone-carplay-widgets/deployment/ios_arm64/MicroPandora.xcodeproj` and use the CarPlay signing steps below.

### CarPlay Home Screen app

The standard iPhone build sends metadata and media commands to Apple's system Now Playing screen. A launchable **Micro-Pandora** icon requires the CarPlay build and [Apple's CarPlay Audio entitlement](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development), including for a development install.

1. [Request CarPlay Audio](https://developer.apple.com/contact/carplay/). After approval, enable **CarPlay Audio App** on the App ID `io.github.micro23.micro-pandora` and generate a new iOS development profile that includes the test iPhone.
2. Run `python portable/iphone.py --carplay` with the iOS 26.4 SDK or newer. Open `build/iphone-carplay/deployment/ios_arm64/MicroPandora.xcodeproj` and select that profile under **Signing & Capabilities**. The same app contains both the iPhone and CarPlay interfaces.
3. Install directly from Xcode or export a development IPA. Before transferring a sideload build, run `python portable/iphone.py --verify-carplay /path/to/MicroPandora.ipa` on the signing Mac. This checks the compiled scene, native functions, signature and embedded profile.
4. Sign in on iPhone and connect to CarPlay while parked. Open **Micro-Pandora** on the car's Home Screen. If the icon is hidden, check **Settings → General → CarPlay → your car → Customize** on iPhone.

CarPlay opens **Stations** after sign-in if no station is selected. **Player** includes shortcuts in your station order. During playback, iOS 26.4 and later use a [native media header](https://developer.apple.com/documentation/carplay/cplisttemplatedetailsheader) with cover art, adaptive album colors and playback controls. Older versions use rows. Controls include play/pause, next, thumbs up/down, snooze and pinning. **Stations** shares the phone's pins and order. **Lyrics** follows the current track when lyrics are enabled. **Visualizers** selects the iPhone effect, including Random. The animation stays on iPhone. On cars with fewer tabs, the remaining pages are accessible from Player.

## Verify

```sh
python portable/stage.py
python portable/check.py
python portable/check.py --phone
python portable/check.py --keychain
python portable/check.py --keychain --deny
swift test --package-path portable/widgets --scratch-path "$PWD/build/swift-widget-tests"
python -m unittest discover -s tests
```

The first two checks use a temporary profile, simulated Pandora responses, and a muted WAV processed through Qt Multimedia. They cover sign-in, station dragging and search, pins, lyrics, visualizer input and shuffle cycles, ratings, playback, volume, and sign-out. Append `--rotation-test` to either check to time a real 30-second switch. The phone check simulates CarPlay commands, service loss and manual pause during an outage. The desktop check also exercises mini-player sizing and restoring the full window. Use `QT_QPA_PLATFORM=offscreen` for a headless run. The upstream plugin suite includes ImageMagick and Linux FIFO locking tests.

## Platform differences

On Mac and Windows, **Preferences → Player theme** offers Album cover, Light mode and Dark mode. iPhone keeps the album-cover theme. Fire TV offers the three themes in Settings. The audio engine follows the operating system's default output device and validates the CDN address before buffering each track in memory for decoding, with a 64 MiB limit. This can delay playback on slower connections. Device testing is still needed for Windows playback, media keys, iPhone lock-screen behavior, and Fire TV remote/audio behavior.

## Credits

The player is distributed under the [repository license](../LICENSE). Button, OpticalGlyph, PanelSlider and PanelToolTip are adapted from [Omarchy](https://github.com/omacom/omarchy/tree/c77ba594d27d8034ade8f9aa5f9f943799e8a49c) under its [MIT license](Omarchy-LICENSE). The bundled fonts include the licenses for [Adwaita Sans](fonts/Adwaita-OFL.txt) and [JetBrains Mono](fonts/JetBrainsMono-OFL.txt).
