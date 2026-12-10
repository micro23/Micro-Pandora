# Micro-Pandora

Micro-Pandora puts Pandora on the Omarchy bar. Open the mini player for the current track, or the full player for synced lyrics and five audio visualizers. The **0.8.0** player opens Pandora’s official web app in its own Chrome or Chromium profile. Sign in with your listener account and play a station there. Omarchy supplies the browser and desktop tools. You don’t need to run a server or register a developer application.

[Install](#install) · [Screenshot gallery](https://micro23.github.io/Micro-Pandora/) · [User guides](docs/README.md) · [Releases](https://github.com/micro23/Micro-Pandora/releases)

## Features

| Feature | How to use it |
| --- | --- |
| Mini player and full player | Left-click the music note for track information and playback controls. Right-click for the full player. Track details, play/pause and skip follow the controls Pandora exposes to the desktop. |
| Five audio visualizers | Press **V** to switch between Spectrum bars, Mirror waveforms, Orbit rings, Reactor filaments, Echo trails, and Off. |
| Album or Omarchy colors | In **Settings → Player theme**, choose colors from available artwork or follow your current Omarchy theme live. |
| Synced lyrics | Press **L** for timed lyrics. When a matching recording has lyrics, follow the active words and adjust the timing for that track. |
| Stations and feedback | Open the Pandora window to find music, manage stations, and give thumbs up or down. Your account and listening history stay with Pandora. |
| Existing Pithos integration | Installations with Pithos can continue using in-panel catalog search, **My list** pins, playlist management, ratings, and the desktop keyring. |

## Install

The standard Omarchy command installs the current default branch and enables the bar widget:

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora --enable
```

For a specific **published release**, the project’s **Copy install command** checks GitHub for the latest stable tag and pins its commit. Check the displayed version. Releases in the 0.7 series use Pithos. The Marketplace shows its own reviewed snapshot and install status. [Release installer](https://micro23.github.io/Micro-Pandora/#install) · [Marketplace listing](https://omarchyplugins.com/plugin.html?id=io.github.micro23.micro-pandora) · [Install and update guide](docs/install.md)

Open the music note in the bar. On a stock install, open Pandora, sign in on Pandora’s site, and start a station. Existing Pithos setups can keep their account and station controls. Choose **Settings → Playback source → Pandora web** to try the browser player. [First run](docs/first-run.md) · [Desktop requirements](docs/dependencies.md)

Native playback with one-time browser sign-in is in development. In an OAuth-enabled build, you can close the authorization tab and play stations directly in Micro-Pandora. [Native sign-in guide and availability](docs/native-sign-in.md)

## Performance

Visualizers process smaller audio frames while preserving their spectrum levels. Large album covers use a smaller working image for the blur and retain their full display dimensions. [Changelog](CHANGELOG.md)

## Screenshots

[![Six views of Micro-Pandora showing the full player with lyrics, the bar mini player, station search, Spectrum, Orbit, and the live Omarchy theme with Echo](preview.webp)](https://micro23.github.io/Micro-Pandora/)

The [full-size gallery](https://micro23.github.io/Micro-Pandora/) shows the web player’s first run and settings, all five visualizers, and the optional Pithos station menus. Playback examples use fictional track and station data. The [player guide](docs/layout.md#screenshots) includes a walkthrough of each view.

| Listen with Pandora web | Choose a playback source |
| --- | --- |
| [![First run in the full player with the Open Pandora button](docs/screenshots/web-first-run.webp)](docs/screenshots/web-first-run.webp) | [![Web settings with Pandora sign-in and the Automatic, Pandora web and Pithos playback choices](docs/screenshots/web-settings.webp)](docs/screenshots/web-settings.webp) |

| Full player | Mini player |
| --- | --- |
| [![Full player with a pinned station sidebar, album artwork, and Spectrum underneath](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp) | [![Mini player with track artwork and playback controls](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp) |

| Add station | Player settings |
| --- | --- |
| [![Pandora catalog results with Add station buttons](docs/screenshots/add-station.webp)](docs/screenshots/add-station.webp) | [![Settings with Omarchy theme selected and the Pandora account field blank](docs/screenshots/settings.webp)](docs/screenshots/settings.webp) |

## Remove

Run `omarchy plugin remove io.github.micro23.micro-pandora` to remove the plugin and its bar widget. See the [removal guide](docs/uninstall.md) for removing the launcher and optional local data.

## Controls and privacy

- In the full player, press **V** for the next visualizer, **L** for lyrics, or **Ctrl+/** to view shortcuts. Use `[` or `]` to adjust lyric timing and `\` to reset it.
- When you enable lyrics, Micro-Pandora looks up the recording over HTTPS using its artist, title, album, and duration. [LRCLIB](https://lrclib.net)
- Web player sign-in happens at Pandora. The plugin identifies its own browser profile when reading desktop media information and sending transport commands.
- Open **Settings → App updates** to check for a new stable release and read its notes. [Pinned update instructions](docs/install.md#app-updates)

See the [user guides](docs/README.md) for setup, keyboard shortcuts, and troubleshooting. For source layout and local testing, see [Contributing](CONTRIBUTING.md).

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
