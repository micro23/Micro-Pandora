# Standalone Micro-Pandora

The desktop app loads the original full player, mini player, shaders and service from the version selected by [manifest.json](../manifest.json). The portrait iPhone layout uses the same playback, preferences, artwork, lyrics and visualizer components. Station browsing moves to a separate touch screen. Desktop and iPhone open Preferences when signed out. Desktop and iPhone show station cards whenever no track is loaded. The desktop mini player offers a compact station grid with pinned stations first. Click to play or hold and drag to reorder within a pin group. Use the arrows and Enter to play from the keyboard. Desktop keeps your drawer preference for later use. After selection, they return to Now Playing by default. Change **Preferences → Station list** to keep the list open after a selection.

In the full desktop **Your stations** view, use **Play** to start a station or drag the body of an unfiltered card or row to change its order within its pin group. Use the pin to add or remove a station from My list.

## Live radio on desktop

In **Your stations**, type a call sign, city, frequency, genre or station name. Search combines saved matches with broadcasts in batches of 30. Scroll for more, or use **Pinned**, **Recent**, **Local** and **Nationwide**. **Add station** can show local matches while it waits for Pandora. You can keep using the player during a search. Pin or play a broadcast to keep it in the same library. **Add station** also supports adding without playing. Rename and remove saved broadcasts from **Manage**. These changes stay local to the signed-in listener. Personal Library remains separate.

Search for **local** to see the Hudson Valley group, **local rock** to narrow it, or **national** or **nationwide** for national broadcasts. A city search can identify local stations elsewhere. No location permission is needed. Saved results keep their custom names. Use **⌘P** on Mac or **Ctrl+P** elsewhere to pin the highlighted result while typing. Search uses the 13 bundled Hudson Valley logos and cached logos when available. The tower shows a call sign or frequency when known.

The full player and mini player use the station logo or a broadcast tower. Only Play and Pause control the stream. Volume and pinning remain available. Play after a pause reconnects to the live broadcast. The visualizer follows the live audio when the player supplies samples. The song controls return with Pandora. The app retries a dropped stream after 1, 2 and 4 seconds before asking you to press Play.

When a broadcast supplies a title and artist, the station keeps its own name and cover. For WPDH, WRRV and supported SomaFM and Radio Paradise channels, the player can also check the broadcaster’s public song listing about every 25 seconds during playback. These requests carry no Pandora credentials. When lyrics are enabled, the player can look up the artist and title on LRCLIB. Exact matches appear as scrollable text because a live stream has no reliable song position. Pausing or changing stations clears the song.

Station filtering uses the [bundled directory](../helpers/radio_stations.json) on the device. **Add station** can also send the search to Pandora. Images come from approved HTTPS hosts and the broadcaster serves the audio directly. The cache holds up to 256 logos or 24 MiB. On an upgrade from an older token-only sign-in, saves can be tied to that session until sign-out.

The [directory builder](../scripts/build-radio-directory.py) combines [Radio Browser](https://api.radio-browser.info/) metadata with selected broadcasters. To update the catalog, follow the snapshot instructions in the script and run `python3 scripts/build-radio-directory.py /path/to/stations.json`. Keep IDs stable and check the packaged desktop and TV copies. Availability varies by provider and location.

The [branding snapshot](../scripts/radio-branding.json) maps station IDs from Live365 and Radio.co, reviewed Securenet station codes and [SomaFM channels](https://somafm.com/channels.json) to public artwork. Keep the generator’s one-record-per-line layout with the ID first so restoring a saved selection can skip unrelated records. Check the old and new IDs, routes and logo coverage together. The device stores saved IDs and names separately from public branding.

## Open the player

- On Apple silicon, open `dist/Micro-Pandora.app`. The Micro-Pandora menu bar shows album art, play/pause, and skip while a track is active. Click the cover to open the mini player; right-click the cover or the idle Micro-Pandora icon for the app menu. Skip is shown but inactive when the station or track does not allow it. On Macs with a camera-area player, clicking either the cover or the meter there still opens the mini player. Click away or press Escape to dismiss the mini player. Use **Open player** to restore the full window and **Quit Micro-Pandora** to exit. The player window has no native title bar; drag the unused top bar to move it. Command-H and Command-W hide the player even in full screen. Playback continues while hidden. Command-M minimizes it. Press Command-F to enter or leave full screen; press F to find stations and P to open Preferences. Escape leaves full screen first, then hides the player. Audio follows the system default output, including when Bluetooth headphones connect. Developer ID releases use the project’s Apple team and keep the same app identity. To move from the older self-signed version, quit it and manually replace it with the first notarized release; its older updater rejects the new signer. Preferences are kept. macOS may ask once to let the newly signed Micro-Pandora Keychain helper read a saved login; use the regular Keychain prompt or sign in again. Development builds are ad hoc and are not release updates. Supported releases are macOS 26 and 27 on Apple silicon.
- On Windows x64, open `Micro-Pandora-Windows-x64.exe`. First launch unpacks the bundled runtime under LocalAppData. The ZIP is for older folder-based updaters. Press Escape to step back through menus and the station drawer. From Now Playing it hides the window in the tray while playback continues. Use the Windows title bar to drag, snap, minimize or maximize the player. Drag any edge or corner to resize it. You can also drag the unused toolbar space. Starting with 1.4.3, keep the app in a writable folder and use **Preferences → App updates → Install and restart** for future versions. Background downloads are on by default. The single-file updater replaces the EXE and keeps your settings.
- On Linux x86-64, extract `Micro-Pandora-Linux-x64.tar.gz` and open the `Micro-Pandora` executable inside the extracted folder. The bundle targets Ubuntu 24.04 or compatible newer Linux distributions with an X11/Wayland desktop and the system Qt audio/graphics dependencies. Install your distribution’s `secret-tool` and use an unlocked Secret Service keyring if you want remembered sign-in (Ubuntu: `libsecret-tools`; Arch: `libsecret`). Keep the extracted app in a folder you own and choose **Preferences → App updates → Update app** to install a verified update and restart. System-managed packages still use their original installer. Omarchy users can [update the separate shell plugin](../docs/install.md#app-updates).
- On iPhone, use the Xcode project described below. A development team and device signing are required to install it. For updates, install over the existing app with the same bundle identifier and Apple app-identifier prefix so it can still access its saved login. An unsigned IPA or a re-signed build using a different identity may not be able to read it.
- On Fire TV, install [the TV APK](tv/README.md) for 32-bit or 64-bit ARM. Press **Menu** to choose a visualizer and **Down** from the playback controls for full screen. The remote controls volume through the TV.

Choose **Check connection** before signing in. The app uses the plugin's unofficial Pandora interface. You need a Pandora account in a supported region. After sign-in, the app opens the station cards when no station is selected. **Keep me signed in** saves your login so the app can renew an expired session automatically. Apple platforms use Keychain and Windows uses DPAPI for the signed-in Windows user. Sign out to clear the saved session.

On Mac, the app tries your saved session at launch. If macOS asks for access, verify the request is from **Micro-Pandora Keychain** for your Pandora sign-in. Choose **Always Allow** to remember that permission. If you cancel, you can retry with **Unlock saved sign-in** in Preferences.

On Windows, click the system tray icon for the mini player, right-click for the full player, or middle-click to pause or resume. Shift-click opens the menu, including Quit.

On iPhone, open **Stations** to filter **Your stations**, search Pandora with **Add station**, or rename and remove stations with **Manage**. Hold a card to move it. In an unfiltered list, drag the six-dot handle to reorder stations within a pin group. Tap the refresh arrow to retry missing covers. Tap the station name under the album to pin or unpin it. Use the gear for Preferences.

Choose **Random** in the visualizer menu to shuffle through all seven effects. The player changes effects every 30 seconds, and pausing playback pauses the countdown.

On iPhone, a network route change leaves buffered music playing. When a download or required playback request fails, the player retries with increasing delays up to 30 seconds. Tap Pause to cancel automatic resume. Stop, sign-out and changing stations cancel the old request.

On iPhone, AVAudioPlayer prepares each validated track in memory. The playback session uses the system's long-form music route, including stereo Bluetooth when available. Headphone disconnection pauses the player. A call can resume only the interrupted track and only if iOS recommends resuming and the listener hasn't pressed Pause. A finite UIKit background task covers the end event and next download. Pandora still determines the next song or ad. Extended outages can outlast the time iOS grants.

Mac and iPhone share a 56-band Accelerate analyzer. It reads a separate copy of the decoded samples and leaves the playback signal unchanged. Other desktop platforms retain the portable analyzer. Mac Now Playing and the menu bar share a local cover decode. Compatible macOS media controls can send thumbs up and down while the current item allows ratings.

On a Mac with FFmpeg, run `python portable/stage.py` and `python portable/check_iphone_audio.py` to test the native player, spectrum analysis, track changes and both widget pause and headset toggle during a delayed server response with the Qt event loop stopped. Run `swift test --package-path portable/widgets` for widget routing and artwork checks. On a provisioned phone, listen through dimming, locking, several complete tracks and waking. Test Next and Pause from the Lock Screen and disconnect and reconnect headphones. Check resumption after a call both with and without pressing Pause.

## Build locally

The public iPhone project is a reference implementation. Device builds have their own build number and are maintained separately. Use `manifest.json` for desktop packages. The native Android TV package has independent version and build metadata in `portable/tv/AndroidManifest.xml`.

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

1. Leave the Developer ID Application identity and notarization credentials on the authorized signing Mac. Prepare the app on a build Mac using `python portable/mac.py --prepare-developer-id`. Keep the app and the matching `micro-pandora-developer-id-stage.json` together, archive the exact stage and verify its SHA-256 after transfer. Do not copy the signing key.
2. In a fresh scratch folder on the signing Mac, run `python portable/mac_developer_id.py /absolute/scratch/Micro-Pandora.app --version VERSION --identity FINGERPRINT`. This signs the Keychain helper and the nested runtime before signing the outer app, rechecks all signatures, and does not submit to Apple.
3. Run `python portable/signing_check.py --app /absolute/scratch/Micro-Pandora.app` and launch that exact app with `--smoke-test --require-keychain`. The smoke test checks helper and app trust without reading the saved login. Submit the resulting signed ZIP with Apple's `notarytool` through the authorized profile. On acceptance, staple to the app, verify the stapled ticket and Gatekeeper acceptance, create the final release ZIP with `python portable/mac_release_archive.py /absolute/scratch/Micro-Pandora.app /absolute/scratch/Micro-Pandora-macOS-arm64.zip --version VERSION`. It enforces the installed updater's exact archive layout (no `__MACOSX` or AppleDouble `._*` entries), validates the Apple ticket, Gatekeeper and pinned signatures after round-trip extraction, and prints the SHA-256. Never publish failed or merely submitted candidates.
4. For TV, provision the original keystore and password file outside the checkout. Export `JAVA_HOME`, `ANDROID_HOME`, `BUILD_TOOLS`, `TV_KEYSTORE` and `TV_PASSWORD_FILE` for the separate TV build. `python3 portable/signing_check.py --apk /path/to/app.apk` verifies the original pinned TV signer. This does not use the Apple identity.

The Developer ID app, Keychain helper and future Mac updates pin the app or helper identifier, Apple’s Developer ID certificate chain and the project team. There is no fallback to the legacy signer inside the new distribution. Maintain the old release separately until the migration package passes normal Gatekeeper verification.

### Build iPhone with CarPlay and widgets

From the current project checkout on the signing Mac, install full Xcode with the iOS 27 SDK or newer. Use the Python environment from **Build locally** above.

```sh
python portable/iphone.py --carplay --widgets
open build/iphone-carplay-widgets/deployment/ios_arm64/MicroPandora.xcodeproj
```

Select the same team for MicroPandora and MicroPandoraWidgets. Use a profile with CarPlay Audio for the app and enable the shared widget Keychain group for both targets. Choose your iPhone as the destination and run MicroPandora. To export a signed IPA, use Product → Archive, then Distribute App in Organizer. The generated project contains absolute paths and should stay on the build Mac. Regenerating it resets local signing choices.

For phone-only development without CarPlay or widgets, run `python portable/iphone.py` and open the project under `build/iphone`.

### iPhone and CarPlay widgets

Run `python portable/iphone.py --widgets` and open `build/iphone-widgets/deployment/ios_arm64/MicroPandora.xcodeproj`. Use the same team for **MicroPandora** and **MicroPandoraWidgets**. The iPhone deployment target is iOS 18. This configuration includes the widgets, Control Center actions, radio shortcuts, Live Activity and system Now Playing. It works independently of the full CarPlay app. Every `--carplay` build also includes the widgets.

Before installing, run `python portable/iphone.py --verify-widgets /path/to/MicroPandora.ipa`. The verifier accepts a signed `.app` too. It checks the signatures and profiles, native functions, App Intents metadata, version match and Keychain groups. Each target has a private group first. Only the compact playback snapshot, small cover, current station shortcuts and up to three recent stations are in the shared device-only group. The app keeps the full station list and credentials private. Signing out removes the snapshot.

In StandBy, use the small widget and authenticate before tapping the controls. [Apple requires unlocking for widget interactions](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). System Now Playing stays available on the Lock Screen and for headphones. If a widget still shows the previous song, Play and Pause control the current session. Skip and ratings require a matching track.

Apple Watch uses the iPhone’s [Now Playing session](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter). It supplies cover art, track progress and media commands; watchOS chooses which fields and controls to show. Micro-Pandora’s custom **Watch player** is on by default on iPhone unless you previously turned it off. It needs Live Activities permission and watchOS 11 or later. With the iPhone app open, start a station to see the custom cover and controls in the Watch [Smart Stack](https://developer.apple.com/videos/play/wwdc2024/10068/). The card mirrors to the iPhone Lock Screen and Dynamic Island. It offers thumbs down, snooze, play/pause, skip forward and thumbs up where available. The smallest system surfaces may show less text; VoiceOver reads the full title and artist. Turning off **Watch player** removes the app’s custom player while leaving system Now Playing alone. When both **Watch player** and **Station Live Activity** are on, Watch player takes precedence. No Watch companion install or notification service is needed.

#### Start listening in the car

1. While parked, open Micro-Pandora on iPhone and start a station. Turn on **Station Live Activity** in **Preferences** and leave **Watch player** off. Allow Live Activities on iPhone. On iOS 26 and later, the [CarPlay Dashboard](https://developer.apple.com/carplay/) can show the station and song automatically. When a shortcut or widget starts playback, it also requests the card using a [Live Activity intent](https://developer.apple.com/documentation/appintents/liveactivityintent). If the phone is still connecting or loading the song, open the app to retry the card. Stop playback, sign out or turn off the setting to end it.
2. On iPhone, open [Settings → General → CarPlay → your car → Widgets → Add Widgets](https://support.apple.com/guide/iphone/customize-widgets-iphb4d6a0bbb/ios) and select **Micro-Pandora**. Choose **Station Dial** to move between stations with the arrows and pause or resume with the center button. It uses cached station art when idle and switches to album art and progress during playback. **Player** has play/pause, next and thumbs. **Drive** has play/pause, next, station pin and snooze. **Stations** pages through the library three at a time, pins first. **Recents** shows the last three stations you played. [CarPlay widget buttons](https://developer.apple.com/documentation/widgetkit/adding-standby-and-carplay-support-to-your-widget) require a touchscreen. The Dashboard Live Activity is display-only in the car.
3. Open **Now Playing** in the car for system transport, progress and album artwork. **Preferences → Player theme** changes the phone, widgets and the artwork frame. Turn off **Frame Now Playing artwork** for the original cover. The system controls the layout, background and which remote controls appear. The app supplies play, pause, stop, next, thumbs and a station bookmark. Unavailable actions, including skips on ads, stay disabled.
4. Try “Siri, choose a station in Micro-Pandora” and say the station name when prompted. The app checks your saved stations and asks again if there is no unique match. Try “Siri, play Micro-Pandora” to resume or “Siri, play previous station in Micro-Pandora” to switch back. In Shortcuts, **Control radio** can also play the next station or first pin, pause, stop, skip, like, snooze or pin. Add **Play radio** and **Next song** in Control Center. The app also has a rectangular Lock Screen widget, larger Home Screen players with progress and a Dynamic Island presentation.
5. To start music automatically, create a personal shortcut with **Control radio → Play radio** or **Play a station by name** with a saved name. Set its [CarPlay trigger](https://support.apple.com/guide/shortcuts/travel-triggers-apd8ebfc4e8e/ios) to **Connects**. Review [automation settings](https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios) and try it while parked. The app leaves this choice to you.

#### Check the installation while parked

- Open the app once after updating. Close and reopen the vehicle's **Add Widgets** sheet and check that all five options appear under **Micro-Pandora**. If an icon is still dim during an in-place update, reconnect the CarPlay session.
- For development, verify the signed export with `--verify-carplay` or `--verify-widgets`. Both check the extension's Foundation startup, Swift widget entry and widget identifiers. Keep the Qt entry point confined to the host. In Console, filter the connected iPhone for the process `MicroPandoraWidgets` and the category `gallery` to check for preview requests.
- Confirm that a station change updates the iPhone, Now Playing and Dashboard. Use the station page arrows to play a station outside the first three. Check the pin order and toggle a rating.
- Pause during an interruption or a loss of service. Playback should stay paused after service returns. Disconnect the car and check that music pauses if the audio route falls back to the phone speaker.
- Stop playback and verify the Dashboard card ends. Start the last station from Drive. After sign-out, check the widgets clear when WidgetKit refreshes.

### CarPlay Home Screen app

The standard iPhone build sends metadata and media commands to Apple's system Now Playing screen. A launchable **Micro-Pandora** icon requires the CarPlay build and [Apple's CarPlay Audio entitlement](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development), including for a development install.

1. Check **Certificates, Identifiers & Profiles → Identifiers → io.github.micro23.micro-pandora** for **CarPlay Audio App**. If the capability is missing, [request CarPlay Audio](https://developer.apple.com/contact/carplay/) after membership activation. After approval, enable it on that App ID. Create a manual iOS development profile for the existing signing certificate and test iPhone. Download and install the profile in Xcode.
2. Run `python portable/iphone.py --carplay --widgets --carplay-profile /path/to/CarPlay.mobileprovision` with the iOS 27 SDK or newer. The deployment target is iOS 18. Open `build/iphone-carplay-widgets/deployment/ios_arm64/MicroPandora.xcodeproj`. **MicroPandora** uses the selected manual profile. **MicroPandoraWidgets** signs separately with the same team. To select the host profile by hand in **Signing & Capabilities**, omit `--carplay-profile`.
3. Build for the paired iPhone. Run `python portable/iphone.py --verify-carplay /path/to/MicroPandora.app` on the signed build before installing. An exported development IPA works too. This checks multiple scenes, native functions, signatures, profiles and the embedded widgets. To verify the phone and signing continuity, add `--device "iPhone name" --previous-app /path/to/previous/MicroPandora.app`. These options also work with `--verify-widgets`. Use `--carplay-profile` alone with the two options to check a profile before generating a new project. Keep profiles and signed device builds outside Git.
4. Sign in on iPhone and connect to CarPlay while parked. Open **Micro-Pandora** on the car's Home Screen. If the icon is hidden, check **Settings → General → CarPlay → your car → Customize** on iPhone.

For a bench test on iOS 27, run the app on the connected iPhone, select the phone in Xcode's Device Hub, then choose **Device → CarPlay Simulator**. Check the Dashboard and widget pages even when testing the widgets-only build. See [Apple's CarPlay Simulator instructions](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator).

**Stations** opens after sign-in when nothing is playing. On iOS 26 and later, the [station cards](https://developer.apple.com/documentation/carplay/cplistimagerowitemcardelement) use the iPhone's saved photos, colors, pin badges and order. Tap a card to play. **Pinned** and **Recent** open separate collections. Recent includes up to six stations. On iOS 27, the magnifying glass filters your stations by any words when the car permits the keyboard.

Tap the sliders on **Stations** to open **Manage stations**. From here, refresh your library, resume the last station, or choose **Edit pins** to pin and unpin without interrupting playback. On iOS 27, **Card size** offers **Wide** (default), **Square** and **Compact**. Turn on **Cards during playback** to keep the grid when a song is loaded. The app remembers both settings. The receiver controls the side margins and number of columns, and may require a shorter list. Add, rename, reorder and remove stations on iPhone.

The phone's **Preferences → Station list** setting controls the return to **Player** after a successful selection. With a track loaded, Stations defaults to compact rows, a current station indicator and, on iOS 26.4 and later, album colors and playback controls. The player uses [adaptive cover art](https://developer.apple.com/documentation/carplay/cplisttemplatedetailsheader) and the iPhone's thumbs down, snooze, play/pause, skip and thumbs up order where all five buttons fit. Choose **Large Art** to open Now Playing with the full cover. On smaller screens, use the expand icon beside Back. The back arrow returns to Player. Pin and Stop move below the player controls when space is tight. Earlier systems use tabs and rows. In **Now Playing**, use **Stations** to browse, the artist for Player details, the pin to save the station, and the waveform for effects. The previous-track control returns to the previous station when available.

**Visualizer** follows the iPhone selection. Choose Spectrum, Mirror, Orbit, Starling, Echo, Nebula, Prism, Random or Off. On supported iOS 27 displays, tap an effect card to switch directly. The checkmark follows your choice. The style name in the top bar opens the full menu, including Off, even when the vehicle limits the list. Tap the visualization in the iPhone player to expand or collapse it. Lyrics stay on the phone. While CarPlay is connected, its standard audio display shows original album art and native transport controls, not a moving visualizer. The iPhone's in-app effect still follows the active audio clock. When disconnected, the iPhone's **Frame Now Playing artwork** preference applies again. On compatible phone-only surfaces that request [animated artwork](https://developer.apple.com/documentation/mediaplayer/providing-animated-artwork-for-media-items), Reduce Motion and Low Power Mode disable the optional four-second artwork loop.

With the applicable CarPlay video authorization and when [the CarPlay session supports video](https://developer.apple.com/documentation/carplay/cpsessionconfiguration/supportsvideoplayback), park and choose **Player → Prepare visualizer** for the current song. Audio continues during preparation. Choose **Play visualizer** to watch the effect follow the song's audio, or **Audio only** to return to ordinary playback. The temporary movie is for one eligible track up to ten minutes long. Changing tracks or disconnecting discards it. The car and iOS control video availability. For video testing, use the **Hardware → CarPlay Simulator** app in [Additional Tools for Xcode](https://developer.apple.com/download/all/?q=additional%20tools%20for%20xcode) with **Standard Video Playback**. The standalone Xcode 27.3 tool reported video support in testing here. Device Hub’s identically named profile reported audio only. Check the Visualizer row for the current session’s capability.

## Verify

On macOS, run `python portable/check_apple_media.py` after staging to compare Accelerate with the portable analyzer and check track-specific feedback commands. Run the Orbit surface tests in a graphical session with Metal enabled. For a quick menu bar check, compile and run `tests/mac_status.m` with the command in its header.

```sh
python portable/stage.py
python portable/check.py
python portable/check.py --phone
python portable/check.py --keychain
python portable/check.py --keychain --deny
swift test --package-path portable/widgets --scratch-path "$PWD/build/swift-widget-tests"
python tests/carplay/check.py --movies
python portable/check_station_art_restart.py
python -m unittest discover -s tests
```

The first two checks use a temporary profile, simulated Pandora responses, and a muted WAV processed through Qt Multimedia. They cover sign-in, station dragging and search, pins, lyrics, visualizer input and shuffle cycles, ratings, playback, volume, and sign-out. Append `--rotation-test` to either check to time a real 30-second switch. The phone check simulates CarPlay commands, service loss and manual pause during an outage. The desktop check also exercises mini-player sizing and restoring the full window. Use `QT_QPA_PLATFORM=offscreen` for a headless run. The upstream plugin suite includes ImageMagick and Linux FIFO locking tests.

On a Mac with Xcode, `tests/carplay/check.py` checks the Objective-C bridge against the iPhone SDK, then runs navigation with local stand-ins for the car display. It covers 35 stations, short lists, card selection, search, pins, keyboard restrictions, transport controls, previous versions of CarPlay and Now Playing. The optional `--movies` check uses the Mac's local encoder to test all seven effects, Off, silent square and portrait artwork loops, and 30 fps video with synchronized audio. Use CarPlay Simulator and a parked car to check rendering and real audio.

## Platform differences

On Mac, Windows and iPhone, **Preferences → Player theme** offers album colors, light mode and dark mode. On Fire TV and Android TV, **Settings → Player background** offers **Album cover** (default), **Album colors**, **Dark mode** and **Light mode**. The audio engine follows the operating system's default output device and validates the CDN address before buffering each track in memory for decoding, with a 64 MiB limit. This can delay playback on slower connections. Device testing is still needed for Windows playback, media keys, iPhone lock-screen behavior, and Fire TV remote/audio behavior.

## Credits

The player is distributed under the [repository license](../LICENSE). Button, OpticalGlyph, PanelSlider and PanelToolTip are adapted from [Omarchy](https://github.com/omacom/omarchy/tree/c77ba594d27d8034ade8f9aa5f9f943799e8a49c) under its [MIT license](Omarchy-LICENSE). The bundled fonts include the licenses for [Adwaita Sans](fonts/Adwaita-OFL.txt) and [JetBrains Mono](fonts/JetBrainsMono-OFL.txt).
