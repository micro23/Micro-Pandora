# Micro-Pandora

**Pandora radio in the Omarchy bar, by [micro23](https://github.com/micro23).** Sign in from the player, pick a station, and keep listening while you work. Open the full player for synced lyrics, album colors, and seven visualizers that follow the music.

[Install](#install) · [Controls](#controls) · [Screenshots](docs/layout.md#screenshots) · [Troubleshooting](docs/troubleshooting.md) · [Uninstall](#uninstall) · [Credits](#credits)

[![Micro-Pandora with the station sidebar open, album art, and playback controls](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp)

## Install

**[Copy the install command](https://micro23.github.io/Micro-Pandora/#install)** or paste it into an Omarchy terminal from here. The player runs on stock Omarchy with **no additional packages**. Sign-in and streaming are built in.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Review the source when Omarchy prompts you. You need internet access and a Pandora account where the service is available. The [Marketplace listing](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) shows which commit it has reviewed. See the [installation guide](docs/install.md) for upgrades.

## First listen

1. Right-click the music note on the bar. Enter your Pandora email and password. Leave **Keep me signed in** checked (on by default) to save them in your desktop keyring for automatic sign-in. Select **Sign in with Pandora**.
2. Choose a station, or select **Add station** to search Pandora and start a new one.
3. Press **Esc** from Now Playing to hide the player and keep listening. Left-click the music note for the mini player.

You can restart the Omarchy shell while listening. The player keeps the stream open for up to 90 seconds while the bar reconnects. Paused music stays paused. [How shell restarts work](docs/troubleshooting.md#restarting-the-shell-while-listening)

Use **Check connection** to test the connection before entering your account details. Direct sign-in uses an [unofficial Pandora interface](https://6xq.net/pandora-apidoc/rest/). Pandora may change it or ask for verification this client cannot complete.

| Sign in inside Micro-Pandora | Listen from the bar |
| --- | --- |
| [![Sign-in form and Check connection](docs/screenshots/sign-in.webp)](docs/screenshots/sign-in.webp) | [![The mini player under the Omarchy music note](docs/screenshots/mini-bar.webp)](docs/screenshots/mini-bar.webp) |

## Controls

Once a station is playing, use your keyboard’s **Play/Pause** and **Next** keys even with both players hidden. If several apps are playing, press **Shift+Play** to switch media sources in Omarchy. The volume and mute keys control desktop sound.

| To do this | Use |
| --- | --- |
| Pause or resume | **Space**, the play button, or middle-click the bar widget |
| Skip a song | **Next**, **Ctrl+Right**, or scroll down over the widget. Pandora controls skip availability. |
| Stop playback | **Stop** releases the audio stream. Press **Play** to reconnect to the selected station. |
| Change volume | Drag the slider, use **Ctrl+Up** or **Ctrl+Down**, or press **M** to mute and restore |
| Rate a track | Click a thumb when feedback is available. Click it again to remove the rating. |
| Find a station | **Ctrl+F** searches your library. Type words in any order, then use the arrow keys and **Enter**. |
| Keep a favorite handy | Press **P** on a highlighted station to add it to **My list**. Press again to unpin. |
| Make more room for artwork | **S** toggles the sidebar. Settings stays at the top right and at the bottom of the open sidebar. |
| See all shortcuts | **Ctrl+/** or the help button opens the [keyboard guide](docs/keyboard.md) |

[![Station search and pin controls](docs/screenshots/stations.webp)](docs/screenshots/stations.webp)

## Lyrics and visualizers

Press **L** to follow the lyrics. The phrase you’re singing stays in place, with the next phrase underneath. When the recording has word timestamps, the highlight follows each word. For line-timed recordings, short lines can share a page and long lines wrap or turn at a phrase break. Use `[` and `]` to adjust timing in 50 ms steps. The player remembers the correction for that recording. Press `\` to reset it.

[Watch the singalong timing demo](https://micro23.github.io/Micro-Pandora/screenshots/singalong.mp4)

[![Current and upcoming lyrics beneath the Mirror visualizer](docs/screenshots/lyrics.webp)](docs/screenshots/lyrics.webp)

Press **V** to cycle through scenes or **Alt+V** to choose one. **Off** stops visualizer capture while your station keeps playing. Under **Settings → Player theme**, choose colors from the album cover or follow your live Omarchy theme. Album mode samples up to 16 colors directly from the artwork. Each half shows the same colors in order of their share of the cover. A 60% green cover gives green the outer 30% on each side. The rarest shade meets in the middle. Dark bars use an edge from a nearby album shade. Charcoal covers keep their neutral tones even when there is a bright accent elsewhere in the art. In Orbit, a moon circles the planet’s marbled surface while bass hits travel through the dust rings. Prism keeps its rainbow. Bass opens the red end of the fan, treble opens the violet end, a new note sends a pulse down its own ray, and loud chords open the whole rainbow vertically.

| [Spectrum](docs/screenshots/spectrum.webp) | [Mirror](docs/screenshots/mirror.webp) | [Orbit](docs/screenshots/orbit.webp) |
| --- | --- | --- |
| ![Frequency bars](docs/screenshots/spectrum.webp) | ![Reflected waves](docs/screenshots/mirror.webp) | ![Ringed planet](docs/screenshots/orbit.webp) |
| **[Starling](docs/screenshots/starling.webp)** | **[Echo](docs/screenshots/echo.webp)** | **[Nebula](docs/screenshots/nebula.webp)** |
| ![Banking starlings](docs/screenshots/starling.webp) | ![Perspective trail](docs/screenshots/echo.webp) | ![Soft aurora](docs/screenshots/nebula.webp) |

[Prism](docs/screenshots/prism.webp) splits the music into eight colored ribbons. [Watch all seven modes in motion](https://micro23.github.io/Micro-Pandora/screenshots/visualizers.mp4) or [explore the player settings](docs/layout.md). Screenshots use fictional stations, demo artwork and simulated audio levels. Rendering varies by graphics backend.

## Settings and privacy

Micro-Pandora requests high quality when your account supports it. Open **Settings** during a song to see its bitrate and the active output format when available. [Understanding audio quality and playback gaps](docs/troubleshooting.md#audio-quality-and-playback-gaps)

- **Account.** Micro-Pandora sends your credentials directly to Pandora over HTTPS. By default, **Keep me signed in** stores your session and login in the desktop keyring to renew expired sessions; uncheck it before signing in to store only a session token and device ID. **Sign out** removes the saved session and login. [Sign-in details](docs/native-sign-in.md)
- **Lyrics.** Lyrics are on by default. While enabled with the full player open, the app sends the track’s artist, title, album, and duration to [LRCLIB](https://lrclib.net/). Closing the player or disabling lyrics cancels lookups.
- **Desktop.** Choose **Add to app launcher** in Settings. The bar widget can display the title, artist, paused tracks, or scrolling text. [Desktop tools and audio](docs/dependencies.md)
- **Updates.** The player checks GitHub for releases. In Settings you can copy a release link or turn off automatic checks. [Updating](docs/install.md#app-updates)

## Uninstall

Choose **Settings → Sign out** to clear the saved session, then remove the plugin.

```bash
omarchy plugin remove io.github.micro23.micro-pandora
```

The [uninstall guide](docs/uninstall.md) covers optional cleanup of the launcher shortcut and local pins.

## Credits

I created Micro-Pandora for my Omarchy desktop. I built on [Dankestrick’s OmaPandora](https://github.com/Dankestrick/OmaPandora), which grew out of [Jeremy Langer’s OmaSpotify](https://github.com/jeremylanger/omaspotify). Thank you to the original Omarchy Spotify, OmaSpotify, and OmaPandora contributors for the foundation, and to [Pithos](https://github.com/pithos/pithos) for the earlier playback integration.

Micro-Pandora runs inside [Omarchy](https://omarchy.org/) with [Quickshell](https://quickshell.org/). [FFmpeg](https://ffmpeg.org/) handles native playback. The Pandora API documentation community and LRCLIB made the direct client and timed lyrics possible.

This is an independent project, unaffiliated with Pandora. [MIT license and original notices](LICENSE).

[Report an issue](https://github.com/micro23/Micro-Pandora/issues) · [Email micro23](mailto:micro23@gmail.com) · [Contribute and run the tests](CONTRIBUTING.md)
