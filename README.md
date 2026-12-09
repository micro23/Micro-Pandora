# Micro-Pandora

Micro-Pandora is a Pandora radio player for the Omarchy desktop. Open a mini player from the bar or bring up the full player for lyrics, visualizers, and stations. Pithos handles playback in the background.

[Install](#install) · [Screenshots](https://micro23.github.io/Micro-Pandora/) · [User guides](docs/README.md) · [Releases](https://github.com/micro23/Micro-Pandora/releases)

## Features

| Feature | What you can do |
| --- | --- |
| Bar mini player and full player | See album art and track details, pause, skip, rate tracks, adjust volume, and mark a track as tired. |
| Word-synced lyrics | Follow the active word as you listen, adjust the timing for an individual track, or turn lyrics off. |
| Five audio visualizers | Choose Spectrum bars, Mirror waveforms, Orbit rings, Reactor filaments, Echo trails, or Off. |
| Two theme modes | Follow the current Omarchy theme live in both players, or derive the player colors from each album cover. |
| Station library and catalog search | Pin favorites to **My list**, filter your library, and add Pandora stations by artist, song, or genre. |
| Playlist management | Select and remove unwanted stations in bulk. QuickMix stays protected. |
| Keyboard controls and release checks | Switch visualizers, toggle the station sidebar, pin stations, and view available release notes without leaving the player. |

## Install

Open [Copy install command](https://micro23.github.io/Micro-Pandora/#install) on the project site and paste the command into an Omarchy 4.5 or newer terminal. Each click checks for the latest stable GitHub release and pins its exact commit. Setup handles missing packages, enables the bar widget, and adds Micro-Pandora to the launcher.

**Playback requires Pithos**, which Omarchy may prompt you to install from the AUR. The visualizers and album-cover effects use FFmpeg and ImageMagick from the standard Omarchy install. The Marketplace listing uses manual setup while Pithos is required. [Dependency details](docs/dependencies.md)

Open **Micro-Pandora** from the launcher and sign in. The [installation guide](docs/install.md#2-check-out-the-reviewed-commit) also covers installing the exact snapshot verified by the Marketplace. For an existing installation, see the [update instructions](docs/install.md#app-updates).

## Performance

Visualizers process smaller audio frames while preserving their spectrum levels. Large album covers use a smaller working image for the blur and retain their full display dimensions. [Changelog](CHANGELOG.md)

## Screenshots

[![Six views of Micro-Pandora showing the full player with lyrics, the bar mini player, station search, Spectrum, Orbit, and the live Omarchy theme with Echo](preview.webp)](https://micro23.github.io/Micro-Pandora/)

The [full-size gallery](https://micro23.github.io/Micro-Pandora/) has all 15 screenshots with demo playback and station data. The [player guide](docs/layout.md#screenshots) includes a walkthrough of each view.

| Full player | Mini player |
| --- | --- |
| [![Full player with a pinned station sidebar, album artwork, and Spectrum underneath](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp) | [![Mini player with track artwork and playback controls](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp) |

| Add station | Player settings |
| --- | --- |
| [![Pandora catalog results with Add station buttons](docs/screenshots/add-station.webp)](docs/screenshots/add-station.webp) | [![Settings with Omarchy theme selected and the Pandora account field blank](docs/screenshots/settings.webp)](docs/screenshots/settings.webp) |

## Remove

Run `omarchy plugin remove io.github.micro23.micro-pandora` to remove the plugin and its bar widget. See the [removal guide](docs/uninstall.md) for removing the launcher and optional local data.

## Use

- Left-click the music note in the bar for the mini player. Right-click for the full player.
- On first use, enter your Pandora email and password in **Settings**, then choose **Save and connect**. The password stays in the desktop keyring on that computer.
- Pithos runs on a hidden workspace by default. **Settings → Show Pithos window** opens the native interface when you need it.
- Use **Stations → Add station** to search the Pandora catalog. Press **Ctrl+B** to show or hide the station sidebar, and **P** to pin a station.
- In **Settings → Player theme**, choose **Omarchy theme** or **Album cover**. Press **V** to cycle through the visualizer choices.
- Press **L** to toggle lyrics, `[` or `]` to adjust timing, and `\` to reset. When enabled in the full player, lyrics lookups send the track’s artist, title, album, and duration over HTTPS to [LRCLIB](https://lrclib.net).
- Open **Settings → App updates** to check for new releases and view their notes. Use the [pinned update instructions](docs/install.md#app-updates) when you’re ready to install.
- Open **Settings → Edit playlists** to select and remove unwanted stations. QuickMix is protected, and the station list refreshes after deletion.

See the [user guides](docs/README.md) for setup, keyboard shortcuts, and troubleshooting. For source layout and local testing, see [Contributing](CONTRIBUTING.md).

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
