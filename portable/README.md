# Standalone Micro-Pandora

The desktop app loads the original full player, mini player, shaders and service from the version selected by [manifest.json](../manifest.json). The portrait iPhone layout uses the same playback, preferences, artwork, lyrics and visualizer components. Station browsing moves to a separate touch screen. Desktop and iPhone open on Stations at launch; after choosing a station, they return to Now Playing by default. Change **Preferences → Station list** to keep the list open after a selection.

## Open the player

- On Apple silicon, open `dist/Micro-Pandora.app`. Its menu bar icon shows the current artist and song, and expands to Play/Pause and Next while the app is hidden or minimized. Click the icon to show the mini player below it; click away or press Escape to dismiss it. Use **Open player** to restore the full window and **Quit Micro-Pandora** to exit. The player window has no native title bar; drag the unused top bar to move it. Closing the full window or pressing Command-W hides it and leaves playback running. Command-M minimizes it. Press Command-F to enter or leave full screen; press F to find stations and P to open Preferences. Escape leaves full screen first, then hides the player. Audio follows the system default output, including when Bluetooth headphones connect. The local build uses an ad hoc signature and has no Apple notarization. The minimum OS depends on the Python and Qt binaries used for the build.
- On Windows x64, extract the entire ZIP and open `Micro-Pandora.exe`. Keep the `app` and `runtime` directories beside it. The launcher and its dependencies are bundled. The player window has no native title bar; use the in-player controls to maximize or restore.
- On iPhone, use the Xcode project described below. A development team and device signing are required to install it.
- On Fire TV, install the arm64 APK from `dist/firetv` with Amazon's Developer Tools or Android Debug Bridge (ADB). The TV build opens the same full player in landscape; use **Up/Down** for volume, **Select** for Play/Pause, **Back** to switch between Now Playing and Stations, and **Menu** for Preferences. In Stations, use **Up/Down** and **Select** to choose a station. Its station search uses the Fire TV on-screen keyboard. Use the APK on 64-bit Fire TV devices running Fire OS 8 or later.

Choose **Check connection** before signing in. The app uses the plugin's unofficial Pandora interface. You need a Pandora account in a supported region. **Keep me signed in** also saves your login for renewal. Apple platforms use Keychain and Windows uses DPAPI for the signed-in Windows user. Sign out to clear the saved session.

On Windows, click the system tray icon for the mini player, right-click for the full player, or middle-click to pause or resume. Shift-click opens the menu, including Quit. On iPhone, tap the stations icon to search, create or pin a station. Tap the gear for Preferences. In an unfiltered library, drag the six-dot handle to rearrange stations within a pin group. Swipe elsewhere on the row to scroll.

Choose **Random** in the visualizer menu to shuffle through all seven effects. The player changes effects every 30 seconds, and pausing playback pauses the countdown.

When iPhone loses service during playback, the player holds the buffered song and resumes when connectivity returns. Tap Pause to cancel automatic resume. The player retries temporary download and playback failures with increasing delays up to 30 seconds. Stop, sign-out and changing stations cancel the old request.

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

The Mac script builds for the host architecture, checks the signature, launches a smoke test, and archives the app. The Windows script cross-compiles a GUI launcher using Zig and bundles embedded CPython 3.13 and Qt for Windows. Desktop archives go in `dist/`.

The [Qt for Python iOS deployment tool](https://doc.qt.io/qtforpython-6/deployment/deployment-pyside6-ios-deploy.html) generates a device project at `build/iphone/deployment/ios_arm64/MicroPandora.xcodeproj`. Regenerate it after moving the repository because it contains local paths. Open it in full Xcode with the iOS SDK installed, select a development team under Signing & Capabilities, choose an attached iPhone, and run. The project includes the original icon, FFmpeg frameworks, system media commands and background audio mode. Regeneration replaces local project settings.

For the native CarPlay interface, run `python portable/iphone.py --carplay`. The separate project at `build/iphone-carplay/deployment/ios_arm64/MicroPandora.xcodeproj` needs a profile with the [CarPlay audio entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.carplay-audio). The standard iPhone project retains system Now Playing and media commands. The CarPlay project adds Stations, timed lyrics, and feedback controls. On displays with room for a third tab, **Visualizers** controls the effect shown on the iPhone. The car screen shows the selected mode and the current effect in Random.

The Fire TV build uses Qt for Python's Android deployment tool and requires JDK 17 and the Android SDK/NDK. Accept the Android SDK license once, then run `python portable/firetv.py`; the APK is written to `dist/firetv/`. Install it by enabling developer options and ADB debugging on the Fire TV, connecting to its network address, then running `adb install -r <apk-file>`. No hosted build service is used.

## Verify

```sh
python portable/stage.py
python portable/check.py
python portable/check.py --phone
python -m unittest discover -s tests
```

The first two checks use a temporary profile, simulated Pandora responses, and a muted WAV processed through Qt Multimedia. They cover sign-in, station dragging and search, pins, lyrics, visualizer input and shuffle cycles, ratings, playback, volume, and sign-out. Append `--rotation-test` to either check to time a real 30-second switch. The phone check simulates CarPlay commands, service loss and manual pause during an outage. The desktop check also exercises mini-player sizing and restoring the full window. Use `QT_QPA_PLATFORM=offscreen` for a headless run. The upstream plugin suite includes ImageMagick and Linux FIFO locking tests.

## Platform differences

On Mac and Windows, **Preferences → Player theme** offers Album cover, Light mode and Dark mode. iPhone and Fire TV keep the album-cover theme. The audio engine follows the operating system's default output device and validates the CDN address before buffering each track in memory for decoding, with a 64 MiB limit. This can delay playback on slower connections. Device testing is still needed for Windows playback, media keys, iPhone lock-screen behavior, and Fire TV remote/audio behavior.

## Credits

The player is distributed under the [repository license](../LICENSE). Button, OpticalGlyph, PanelSlider and PanelToolTip are adapted from [Omarchy](https://github.com/omacom/omarchy/tree/c77ba594d27d8034ade8f9aa5f9f943799e8a49c) under its [MIT license](Omarchy-LICENSE). The bundled fonts include the licenses for [Adwaita Sans](fonts/Adwaita-OFL.txt) and [JetBrains Mono](fonts/JetBrainsMono-OFL.txt).
