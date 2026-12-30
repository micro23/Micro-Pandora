# Micro-Pandora

**Pandora, regular & local live radio, synced lyrics, and seven reactive visualizers — built for Omarchy, macOS, Windows, Linux, Fire TV, Android TV, and iPhone/CarPlay.**

Sign in from the player, browse saved Pandora stations alongside **4,750+ live U.S. broadcasts** (both nationwide and local), read whole-phrase synced lyrics, organize collections, set a sleep timer, and watch seven GPU-accelerated visualizers move with the music — all from your bar, desktop, living room TV, or car.

[Watch the 30s commercial](#see-it-in-action) · [Platforms & versions](#platforms-and-versions) · [Install](#install) · [Live radio](#regular-and-local-live-radio) · [What's included](#features) · [Screenshots](#screenshots) · [Controls](#controls) · [Uninstall](#uninstall)

[![Micro-Pandora v1.4.73 with the station sidebar open, album artwork, Prism visualizer, and playback controls](docs/screenshots/v1.4.73/full-player.webp)](docs/screenshots/v1.4.73/full-player.webp)

---

## See it in action

Watch the **30-second commercial** highlighting the v1.4.73 desktop player, regular & local live radio, whole-phrase synced lyrics, all seven visualizers, Listening tools, and every supported operating system and version:

[![Watch the 30-second Micro-Pandora commercial](docs/screenshots/v1.4.73/commercial-poster.webp)](docs/screenshots/v1.4.73/micro-pandora-commercial.mp4)

**[▶ Play the 30-second commercial (MP4, with audio)](docs/screenshots/v1.4.73/micro-pandora-commercial.mp4)** · **[Interactive gallery & visualizer demos](https://micro23.github.io/Micro-Pandora/#demos)** · **[Release notes](CHANGELOG.md)**

---

## Platforms and versions

Release and update tracks are separate, signed, and verified against a first-party HTTPS update mirror with GitHub fallback:

| Platform | Current Version | Requirements & Notes | Download / Install |
| --- | --- | --- | --- |
| **Omarchy** | **v1.4.73** | Bar widget, mini player, and full player. Zero extra packages on stock Omarchy 4.6+. | [Stable install command](#install) · [Omarchy Marketplace](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) |
| **macOS** | **v1.4.73** | Apple silicon, macOS 26 or 27. Developer ID signed & notarized. Menu bar artwork player & Accelerate spectrum analyzer. | [`Micro-Pandora-macOS-arm64.zip`](https://github.com/micro23/Micro-Pandora/releases/tag/v1.4.73) · `SHA256SUMS-macOS` |
| **Windows x64** | **v1.4.73** | Standalone EXE (auto-manages runtime & background updates in LocalAppData), tray icon, custom title bar. ZIP also available. | [`Micro-Pandora-Windows-x64.exe`](https://github.com/micro23/Micro-Pandora/releases/latest) · [Standalone guide](portable/README.md) |
| **Linux x64** | **v1.4.73** | Standalone tarball for Ubuntu 24.04+ and compatible X11/Wayland desktops with keyring support (`secret-tool`). | [`Micro-Pandora-Linux-x64.tar.gz`](https://github.com/micro23/Micro-Pandora/releases/latest) |
| **Fire TV & Android TV** | **v1.4.82** (`tv-v1.4.82`) | ARM 32-bit (`armeabi-v7a`), 64-bit (`arm64-v8a`), or universal APK. Native remote UI, OpenGL ES effects, Bookmark pin key, Android 12+ idle updates. | [TV release `tv-v1.4.82`](https://github.com/micro23/Micro-Pandora/releases/tag/tv-v1.4.82) · [TV guide](portable/tv/README.md) |
| **iPhone, CarPlay & Watch** | **iOS 18+** | Build locally via Xcode generator. Includes Player, Drive, Stations, Station Dial & Recents widgets, Live Activity, Watch Smart Stack, and optional CarPlay Home Screen app. | [iPhone build guide](portable/README.md#build-locally) · [CarPlay & widgets](portable/README.md#iphone-and-carplay-widgets) |

> **Older macOS builds:** Self-signed builds require a one-time [manual migration](portable/README.md#open-the-player) to the Developer ID signed release.

---

## Install

**[Copy the stable install command](https://micro23.github.io/Micro-Pandora/#install)** into your Omarchy terminal. Use it to install, update, or reopen the player. It leaves your settings and sign-in intact and runs on stock Omarchy with **no additional packages**:

```bash
(
  set -e
  installer=$(mktemp)
  trap 'rm -f -- "$installer"' EXIT
  curl -qfsS --proto '=https' https://raw.githubusercontent.com/micro23/Micro-Pandora/main/helpers/release-update -o "$installer"
  python3 "$installer" ensure-omarchy
)
```

Review the stable release when prompted. You need internet access and a Pandora account where the service is available. The [Omarchy Marketplace listing](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) tracks reviewed snapshots separately. See the [installation guide](docs/install.md) for upgrades.

---

## Regular and local live radio

Micro-Pandora includes a bundled directory of **4,750+ U.S. live radio stations** — both **regular nationwide streams** (news, talk, public radio, music networks) and **local broadcasts** — right inside the same station browser and search bar as your Pandora stations:

- **Instant unified search:** Open **Stations** and search by call sign, frequency, city, genre, or name. Results combine your saved Pandora stations with live broadcasts in batches of 30 — scroll to load more.
- **Filter chips:** Browse **All**, **Pinned**, **Recent**, **Local**, or **Nationwide** in one click, and clear search and filters together. No device location permission is ever required.
- **Local region preference:** Set your preferred city or region under **Listening tools → Preferences & diagnostics → Local radio** to customize the **Local** filter for your area.
- **Pin without interrupting playback:** Press **Ctrl+P** (**⌘P** on Mac) or click the pin icon on any live station to save it to your library without changing what's playing. Live saves, pins, renames, and removals stay private on this device per listener.
- **Live song metadata & scrollable lyrics:** When a broadcast supplies track information (including public song feeds for supported networks), Micro-Pandora keeps the station logo/badge intact while showing the current song title and artist, plus scrollable matching lyrics (**Page Up / Page Down**) when lyrics are enabled.
- **Smart live playback:** **Pause** disconnects cleanly and **Play** rejoins live. Dropped streams automatically retry after 1, 2, and 4 seconds. Visualizers react smoothly to live audio.
- **Bundled station logos & broadcast towers:** Supported regional stations ship with crisp logos, and stations without logos display a color-matched broadcast tower with call sign or frequency.

| Unified station grid & filters | Live radio playback & lyrics |
| --- | --- |
| [![Station grid with Pandora stations, nationwide streams, and local radio filter chips](docs/screenshots/v1.4.73/stations.webp)](docs/screenshots/v1.4.73/stations.webp) | [![Live radio playback showing station badge, LIVE indicator, Spectrum visualizer, and scrollable lyrics](docs/screenshots/v1.4.73/live-radio.webp)](docs/screenshots/v1.4.73/live-radio.webp) |

See [how the live radio directory works](portable/README.md#live-radio-on-desktop).

---

## Features

Everything included across desktop v1.4.73 and TV v1.4.82:

- **Pandora radio + direct sign-in:** Sign in directly inside Micro-Pandora with **Check connection** and optional **Keep me signed in** (OS keyring / Keychain / DPAPI / Android Keystore). Restores your saved station library immediately while refreshing in the background. First syncs of large libraries display the first 50 stations right away.
- **Regular & local live radio:** 4,750+ U.S. broadcasts with unified search, **Local** and **Nationwide** filters, bundled logos, live song titles, and scrollable lyrics.
- **Click-anywhere station cards & collections (v1.4.71–1.4.73):** Click a card's artwork, title, or padding to play. Drag to reorder within pinned/unpinned groups (saved separately per library). Create custom **Collections** to organize stations.
- **Personal local music library:** Browse **All local files** and search up to **10,000 songs** by title, artist, album, or folder inside the Music queue. Controls stay responsive while folders scan; playback pauses cleanly at track boundaries.
- **Whole-phrase synced lyrics:** Powered by [LRCLIB](https://lrclib.net/). Displays the current phrase in crisp type with a smaller preview of the next phrase below, dynamically fitted backing plates, and per-recording timing adjustments (`[` / `]` in 50 ms steps, `\` to reset).
- **Seven GPU-accelerated visualizers + Random & Off:** **Spectrum**, **Mirror**, **Orbit**, **Starling**, **Echo**, **Nebula**, and **Prism**. Choose **Random** to shuffle all seven (or your chosen **Favorite effects** subset) every 30 seconds of playback, pick **Soft / Normal / Bold** audio response intensity, or pick **Off** to restore the full album cover backdrop.
- **Listening tools (`Ctrl+Shift+L`):** Set a **sleep timer** (15, 30, 60, or 90 min — live countdown shown in Preferences), jump back to **Recently played** (last 25 songs), open a dedicated **Lyrics** reader or **Minimal player**, organize **Stations & collections**, tune **Visualizers**, and view **Preferences & diagnostics** (live bitrate, decoder gap, frame-rate sampling, history/cache cleanup).
- **Dynamic theming:** Choose **Album cover** (samples up to 16 mirrored cover swatches; Orbit, Nebula, and Starling all follow cover lighting), **Omarchy theme**, or **Light / Dark** with an optional **scheduled automatic theme** (Light 7 am–7 pm, Dark overnight).
- **Mini player & bar widget:** Left-click the Omarchy bar music note for a compact mini player with artwork, progress, volume, thumbs, snooze, and skip. Configure bar title, artist, paused track display, and scrolling text in Omarchy settings. Survives shell restarts for up to 90 seconds without dropping your stream.
- **Global media keys & accessibility:** Works with Play/Pause, Next, Stop, Volume, and Mute even when hidden. Clear focus outlines, descriptive accessibility labels, and full-text wrapping with zero clipped endings.
- **Verified updates & rollback:** Automatic update checks against a signed HTTPS mirror with GitHub fallback, SHA-256 verification, platform checks, and rollback protection. Omarchy updates can fast-forward cleanly using signed Git bundles.

---

## Screenshots

All screenshots are captured at full desktop resolution (`1440×886`) using fictional Pandora stations, demo artwork, nationwide/generic live radio stations, and simulated audio levels.

### Players, sign-in & listening tools

| Full player (Prism + sidebar) | Mini player in Omarchy bar |
| --- | --- |
| [![Full player with Prism visualizer and station sidebar](docs/screenshots/v1.4.73/full-player.webp)](docs/screenshots/v1.4.73/full-player.webp) | [![Mini player below the Omarchy bar](docs/screenshots/v1.4.73/mini-bar.webp)](docs/screenshots/v1.4.73/mini-bar.webp) |
| **Whole-phrase synced lyrics** | **Listening tools & sleep timer** |
| [![Whole-phrase synced lyrics with Echo visualizer and next-line preview](docs/screenshots/v1.4.73/lyrics.webp)](docs/screenshots/v1.4.73/lyrics.webp) | [![Listening tools popup with active 30-minute sleep timer](docs/screenshots/v1.4.73/listening-tools.webp)](docs/screenshots/v1.4.73/listening-tools.webp) |
| **Nationwide radio filter** | **Add station search** |
| [![Nationwide live radio cards with broadcast tower badges](docs/screenshots/v1.4.73/stations-radio.webp)](docs/screenshots/v1.4.73/stations-radio.webp) | [![Pandora catalog search results with Add station buttons](docs/screenshots/v1.4.73/add-station.webp)](docs/screenshots/v1.4.73/add-station.webp) |
| **Preferences (v1.4.73)** | **Omarchy theme mode** |
| [![Preferences showing Listening, Lyrics, Player theme, Visualizer motion, and Listening tools](docs/screenshots/v1.4.73/settings.webp)](docs/screenshots/v1.4.73/settings.webp) | [![Full player matched to the active Omarchy theme](docs/screenshots/v1.4.73/omarchy-theme.webp)](docs/screenshots/v1.4.73/omarchy-theme.webp) |
| **Direct Pandora sign-in** | **Keyboard shortcuts** |
| [![Sign-in form with Check connection button](docs/screenshots/v1.4.73/sign-in.webp)](docs/screenshots/v1.4.73/sign-in.webp) | [![Keyboard shortcuts overlay](docs/screenshots/v1.4.73/shortcuts.webp)](docs/screenshots/v1.4.73/shortcuts.webp) |

### All seven visualizers + Off

| [Spectrum](docs/screenshots/v1.4.73/spectrum.webp) | [Mirror](docs/screenshots/v1.4.73/mirror.webp) |
| --- | --- |
| ![Spectrum beveled harmonic bars and peak caps](docs/screenshots/v1.4.73/spectrum.webp) | ![Mirror symmetric liquid waveforms](docs/screenshots/v1.4.73/mirror.webp) |
| **[Orbit](docs/screenshots/v1.4.73/orbit.webp)** | **[Starling](docs/screenshots/v1.4.73/starling.webp)** |
| ![Orbit 3D planet and cover-lit rings](docs/screenshots/v1.4.73/orbit.webp) | ![Starling murmuration of hundreds of banking birds](docs/screenshots/v1.4.73/starling.webp) |
| **[Echo](docs/screenshots/v1.4.73/echo.webp)** | **[Nebula](docs/screenshots/v1.4.73/nebula.webp)** |
| ![Echo 32 bars receding into rolling ridges](docs/screenshots/v1.4.73/echo.webp) | ![Nebula cover-lit drifting aurora](docs/screenshots/v1.4.73/nebula.webp) |
| **[Prism](docs/screenshots/v1.4.73/prism.webp)** | **[Off (full album backdrop)](docs/screenshots/v1.4.73/off.webp)** |
| ![Prism glass refracting light into a continuous spectrum](docs/screenshots/v1.4.73/prism.webp) | ![Full player with Off visualizer restoring the full album cover backdrop](docs/screenshots/v1.4.73/off.webp) |

Explore every view in the [player & screenshot guide](docs/layout.md) or the [interactive gallery](https://micro23.github.io/Micro-Pandora/).

---

## Controls

For Pandora tracks, both players put **Play/Pause** in the center, **Tired of this song** (sleeping note — snoozes the song while keeping your thumb rating) on its left, **Skip** on its right, and **Thumbs Down / Up** on the outer ends.

[![Mini player controls](docs/screenshots/v1.4.73/mini-player.webp)](docs/screenshots/v1.4.73/mini-player.webp)

| To do this | Shortcut |
| --- | --- |
| Pause or resume | **Space**, play button, or middle-click the bar widget |
| Skip a song | **Next**, **Ctrl+Right**, or scroll down over the widget |
| Stop & release stream | **Media Stop** key |
| Change volume / Mute | Slider, **Ctrl+Up / Ctrl+Down**, or **M** |
| Rate a track | Click Thumbs Up / Down (click again to clear) |
| Search library & live radio | **F** or **/** (words in any order, arrows + **Enter**) |
| Pin highlighted station | **Ctrl+P** (**⌘P** on Mac) |
| Reorder stations | Clear search and drag any station card or row within its pin group |
| Toggle sidebar | **S** |
| Open Listening tools | **Ctrl+Shift+L** (sleep timer, collections, recent songs, diagnostics) |
| Cycle / pick visualizer | **V** to cycle · **Alt+V** to open picker |
| Toggle / adjust lyrics | **L** · **`[`** / **`]`** (±50 ms) · **`\`** reset · **PgUp / PgDn** for live radio lyrics |
| Toggle full screen | **Ctrl+F** (**⌘F** on Mac) |
| Open Preferences | **P** |
| All shortcuts | **Ctrl+/** or `?` — see the [keyboard guide](docs/keyboard.md) |

---

## First listen & privacy

1. Right-click the music note on the Omarchy bar (or open the standalone app). Enter your Pandora email and password. Leave **Keep me signed in** checked (default) to save credentials in your desktop keyring for automatic renewal, or uncheck it to store only a session token and device ID.
2. Click **Sign in with Pandora** (use **Check connection** first to test reachability without sending credentials).
3. Click any station card, search **Stations** for Pandora or live radio, or open **Add station**. Press **Esc** from Now Playing to hide the player while music keeps playing.

**Privacy details:**
- **Account:** Credentials go directly to Pandora over HTTPS using an [unofficial Pandora interface](https://6xq.net/pandora-apidoc/rest/). Pandora may change it or ask for verification this client cannot complete. **Sign out** clears the saved session and cached library.
- **Saved stations & artwork:** Stored locally per listener for fast offline startup and cover reuse across rotating CDN URLs.
- **Live radio:** Directory searches run locally on-device with no location permission. Audio streams connect directly to the broadcaster; optional public now-playing checks send no Pandora credentials.
- **Lyrics:** Enabled by default. When the full player is open, track artist, title, album, and duration are sent to [LRCLIB](https://lrclib.net/). Turn off lyrics to cancel lookups.
- **Updates:** Checks GitHub and the signed HTTPS mirror for releases. Manage or disable automatic checks under **Preferences → App updates**.

---

## Uninstall

Choose **Preferences → Sign out** to clear your saved session, then remove the plugin:

```bash
omarchy plugin remove io.github.micro23.micro-pandora
```

See the [uninstall guide](docs/uninstall.md) for optional cleanup of the launcher shortcut and local pins.

---

## Credits

Created by [micro23](https://github.com/micro23) for the Omarchy desktop. Built on [Dankestrick's OmaPandora](https://github.com/Dankestrick/OmaPandora), which grew out of [Jeremy Langer's OmaSpotify](https://github.com/jeremylanger/omaspotify). Thank you to the Omarchy Spotify, OmaSpotify, OmaPandora, and [Pithos](https://github.com/pithos/pithos) contributors.

Powered by [Omarchy](https://omarchy.org/), [Quickshell](https://quickshell.org/), [FFmpeg](https://ffmpeg.org/), [Radio Browser](https://api.radio-browser.info/), and [LRCLIB](https://lrclib.net/). Independent project, unaffiliated with Pandora. [MIT license and original notices](LICENSE).

[Report an issue](https://github.com/micro23/Micro-Pandora/issues) · [Email micro23](mailto:micro23@gmail.com) · [Contribute and run the tests](CONTRIBUTING.md)
