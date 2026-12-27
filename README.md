# Micro-Pandora

**Pandora radio in the Omarchy bar, by [micro23](https://github.com/micro23).** Sign in from the player, pick a station, and keep listening while you work. Open the full player for synced lyrics, album colors, and seven visualizers that follow the music.

Find macOS (Apple silicon), Windows x64, Fire TV and Android TV downloads on [GitHub Releases](https://github.com/micro23/Micro-Pandora/releases). Use the [iPhone project generator](portable/README.md#build-locally) to build the app with [Player, Drive, Stations and Recents widgets](portable/README.md#iphone-and-carplay-widgets). The separate [CarPlay Home Screen app](portable/README.md#carplay-home-screen-app) requires Apple's CarPlay Audio entitlement.

[Install](#install) · [Controls](#controls) · [Lyrics and visualizers](#lyrics-and-visualizers) · [Screenshots](docs/layout.md#screenshots) · [Troubleshooting](docs/troubleshooting.md) · [Uninstall](#uninstall) · [Credits](#credits)

[![Micro-Pandora with the station sidebar open, album art, and playback controls](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp)

**[What's new](CHANGELOG.md)** · Get the standalone Mac and Windows apps. Snooze a song with the sleeping note, sing along with a two-phrase lyric display, and watch Echo’s taller bars rise over the last few beats. [See the players in action](https://micro23.github.io/Micro-Pandora/#demos)

## Install

**[Copy the stable install command](https://micro23.github.io/Micro-Pandora/#install)** into your Omarchy Terminal. Use it to install, update, or reopen the player. It leaves settings and sign-in alone and runs on stock Omarchy with **no additional packages**.

Review the stable release when prompted. You need internet access and a Pandora account where the service is available. The [Marketplace listing](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) shows which commit it has reviewed. See the [installation guide](docs/install.md) for upgrades.

## macOS and Windows

Release and update tracks are separate:

- **macOS (Apple silicon, macOS 26 or 27)** uses the [1.4.69 desktop release](https://github.com/micro23/Micro-Pandora/releases/tag/v1.4.69). Select **Micro-Pandora-macOS-arm64.zip** and **SHA256SUMS-macOS**. Older self-signed builds require the [one-time manual migration](portable/README.md#open-the-player) to the Developer ID build.
- **Windows x64, Linux x64 and Omarchy** use the [stable desktop release](https://github.com/micro23/Micro-Pandora/releases/latest). Open the Windows EXE directly. It manages its runtime in LocalAppData. The ZIP remains available for existing folder installations. See the [standalone player guide](portable/README.md) and [Omarchy installation guide](docs/install.md).
- **Fire TV and Android TV (ARM)** use [TV 1.4.80](https://github.com/micro23/Micro-Pandora/releases/tag/tv-v1.4.80) on the separate TV update channel. See the [TV guide](portable/tv/README.md) for APK selection and updates.

The desktop apps share the stations, playback, lyrics, visualizers and settings of the Omarchy player.

## First listen

1. Right-click the music note on the bar. Enter your Pandora email and password. Leave **Keep me signed in** checked (on by default) to save them in your desktop keyring for automatic sign-in. Select **Sign in with Pandora**.
2. Choose a station, or select **Add station** to search Pandora. Choose **Add** to save it and keep listening, or **Add & play** to switch immediately.
3. Press **Esc** from Now Playing to hide the player and keep listening. Left-click the music note for the mini player.

You can restart the Omarchy shell while listening. The player keeps the stream open for up to 90 seconds while the bar reconnects. Paused music stays paused. [How shell restarts work](docs/troubleshooting.md#restarting-the-shell-while-listening)

Use **Check connection** to test the connection before entering your account details. Direct sign-in uses an [unofficial Pandora interface](https://6xq.net/pandora-apidoc/rest/). Pandora may change it or ask for verification this client cannot complete.

| Sign in inside Micro-Pandora | Listen from the bar |
| --- | --- |
| [![Sign-in form and Check connection](docs/screenshots/sign-in.webp)](docs/screenshots/sign-in.webp) | [![The mini player under the Omarchy music note](docs/screenshots/mini-bar.webp)](docs/screenshots/mini-bar.webp) |

## Live radio on desktop

After signing in, open **Stations** and try **WPDH**, **WRRV**, **Poughkeepsie**, **101.5**, **NPR** or **KEXP**. The same search returns saved stations and U.S. broadcasts. Browse **Pinned**, **Recent**, **Local** (Hudson Valley) or **Nationwide**. Scroll to load more results in groups of 30. No location permission is needed. Pin a live result to save it without changing playback, or press Play to save it and listen. **Add station** can also find broadcasts. The cover shows the station logo when available. WPDH, WRRV and the other Hudson Valley logos ship with the app.

**Pause** disconnects and **Play** rejoins the current broadcast. Visualizers work during live playback. When a station identifies the song, the player shows its title and artist alongside the station. With lyrics enabled, matching words appear in a scrollable view. Broadcasts have no reliable song clock. Live saves, pins, renames and removals are local to the signed-in listener on this device. Individual broadcasts may contain ads or be unavailable in some locations. See [how the directory works](portable/README.md#live-radio-on-desktop).

## Controls

For Pandora tracks, both players put **Play/Pause** in the center. The sleeping note on its left means **Tired of this song**. It asks Pandora to give the track a break while keeping your thumb rating. Use **Skip** on the right to move on just this once. The thumbs sit at the two ends.

[![Mini player with thumbs down, Tired of this song, Pause, Skip and thumbs up](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp)

Once a station is playing, use your keyboard’s **Play/Pause** and **Next** keys even with both players hidden. If several apps are playing, press **Shift+Play** to switch media sources in Omarchy. The volume and mute keys control desktop sound.

| To do this | Use |
| --- | --- |
| Pause or resume | **Space**, the play button, or middle-click the bar widget |
| Skip a song | **Next**, **Ctrl+Right**, or scroll down over the widget. Pandora controls skip availability. |
| Stop playback | Press the **Media Stop** key to release the audio stream. Press **Play** to reconnect to the selected station. |
| Change volume | Drag the slider, use **Ctrl+Up** or **Ctrl+Down**, or press **M** to mute and restore |
| Rate a track | Click a thumb when feedback is available. Click it again to remove the rating. |
| Find a station | Press **F** to search your library and live radio. Type words in any order, then use the arrow keys and **Enter**. |
| Manage stations | Choose **Preferences → Manage stations** or **Stations → Manage**. Pandora edits apply to your account. Live radio edits stay on this device. Switch stations before removing the one in use. |
| Reorder stations | In the full desktop player, clear the search field and drag the station card or row itself. The Play and pin buttons keep their own actions, and pinned stations stay together at the top. Your order is saved on this device. |
| Toggle full screen | Press **Command+F** on Mac or **Ctrl+F** elsewhere. |
| Open Preferences | Press **P**. |
| Make more room for artwork | **S** toggles the sidebar. Preferences stays at the top right and at the bottom of the open sidebar. |
| See all shortcuts | **Ctrl+/** or the help button opens the [keyboard guide](docs/keyboard.md) |

[![Station search and pin controls](docs/screenshots/stations.webp)](docs/screenshots/stations.webp)

## Lyrics and visualizers

Press **L** to toggle lyrics. Read the current phrase in one color with a smaller preview underneath. Fast lines stay together, and long verses break into phrases that fit your screen. The shading hugs the words and disappears when the lyrics end.

Use `[` and `]` to adjust timing in 50 ms steps. The player remembers the correction for that recording. Press `\` to reset it.

Press **V** to cycle through the options or **Alt+V** to pick one. Choose **Random** to shuffle all seven visualizers, switching every 30 seconds of playback. Each one appears once before the next shuffle. **Off** stops visualizer capture while the station keeps playing.

- **Echo** gives its 32 live bars more room to rise. Follow a beat from the bars into the rolling ridges below.
- **Orbit** sends bass pulses through the rings as a moon circles the planet. **Starling** sends a wave through hundreds of starlings on a drum hit.
- **Prism** keeps its rainbow. Bass opens the red end and treble opens the violet end. Loud chords spread the whole fan vertically.

Under **Preferences → Player theme**, choose **Album cover** or **Omarchy theme**. The player samples up to 16 cover colors. Each side mirrors the palette, with dominant shades at the edges and rare accents near the center. A cover that’s 60% green gives green the outer 30% on each side.

| [Spectrum](docs/screenshots/spectrum.webp) | [Mirror](docs/screenshots/mirror.webp) | [Orbit](docs/screenshots/orbit.webp) |
| --- | --- | --- |
| ![Frequency bars](docs/screenshots/spectrum.webp) | ![Reflected waves](docs/screenshots/mirror.webp) | ![Ringed planet](docs/screenshots/orbit.webp) |
| **[Starling](docs/screenshots/starling.webp)** | **[Echo](docs/screenshots/echo.webp)** | **[Nebula](docs/screenshots/nebula.webp)** |
| ![Banking starlings](docs/screenshots/starling.webp) | ![Echo’s 32 bars and rolling ridges](docs/screenshots/echo.webp) | ![Soft aurora](docs/screenshots/nebula.webp) |

[Prism](docs/screenshots/prism.webp) uses eight frequency bands to animate a continuous spectrum. [Watch all seven modes in motion](https://micro23.github.io/Micro-Pandora/screenshots/visualizers.mp4) or [explore the player settings](docs/layout.md). Screenshots use fictional stations, demo artwork and simulated audio levels. Rendering varies by graphics backend.

## Preferences and privacy

Micro-Pandora requests high quality when your account supports it. Open **Preferences** during a song to see its bitrate and the active output format when available. [Understanding audio quality and playback gaps](docs/troubleshooting.md#audio-quality-and-playback-gaps)

- **Account.** Micro-Pandora sends your credentials directly to Pandora over HTTPS. By default, **Keep me signed in** stores your session and login in the desktop keyring to renew expired sessions; uncheck it before signing in to store only a session token and device ID. **Sign out** removes the saved session and login. [Sign-in details](docs/native-sign-in.md)
- **Saved stations.** After the first full sync, the player opens the last station list as soon as it restores your saved sign-in. You can pick a station while Pandora checks for changes. A private local file holds station names, IDs, edit restrictions and public cover paths. Sign out to clear it. Playing a station still needs a connection.
- **Lyrics.** Lyrics are on by default. With lyrics enabled and the full player open, the app sends the track’s artist, title, album, and duration to [LRCLIB](https://lrclib.net/). Turning off lyrics cancels lookups.
- **Desktop.** Choose **Add to app launcher** in Preferences. The bar widget can display the title, artist, paused tracks, or scrolling text. [Desktop tools and audio](docs/dependencies.md)
- **Updates.** The player checks GitHub for releases. Open **Preferences → App updates** to view release notes, review plugin changes in an Omarchy terminal, install Mac updates, or turn off automatic checks. [Updating](docs/install.md#app-updates)

## Uninstall

Choose **Preferences → Sign out** to clear the saved session, then remove the plugin.

```bash
omarchy plugin remove io.github.micro23.micro-pandora
```

The [uninstall guide](docs/uninstall.md) covers optional cleanup of the launcher shortcut and local pins.

## Credits

I created Micro-Pandora for my Omarchy desktop. I built on [Dankestrick’s OmaPandora](https://github.com/Dankestrick/OmaPandora), which grew out of [Jeremy Langer’s OmaSpotify](https://github.com/jeremylanger/omaspotify). Thank you to the original Omarchy Spotify, OmaSpotify, and OmaPandora contributors for the foundation, and to [Pithos](https://github.com/pithos/pithos) for the earlier playback integration.

Micro-Pandora runs inside [Omarchy](https://omarchy.org/) with [Quickshell](https://quickshell.org/). [FFmpeg](https://ffmpeg.org/) handles native playback. The Pandora API documentation community and LRCLIB made the direct client and timed lyrics possible.

This is an independent project, unaffiliated with Pandora. [MIT license and original notices](LICENSE).

[Report an issue](https://github.com/micro23/Micro-Pandora/issues) · [Email micro23](mailto:micro23@gmail.com) · [Contribute and run the tests](CONTRIBUTING.md)
