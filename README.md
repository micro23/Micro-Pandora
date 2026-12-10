# Micro-Pandora

Micro-Pandora brings Pandora to the Omarchy bar. Left-click the music note for the mini player, or right-click for artwork, synced lyrics, five visualizers, and playback controls. The **0.9.0** release uses Pandora’s web player on a stock Omarchy desktop and supports existing Pithos installations for listening with the browser closed.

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

For a specific **published release**, the project’s **Copy install command** checks GitHub for the latest stable tag and pins its commit. Check the displayed version. The Marketplace shows its own reviewed snapshot and install status. [Release installer](https://micro23.github.io/Micro-Pandora/#install) · [Marketplace listing](https://omarchyplugins.com/plugin.html?id=io.github.micro23.micro-pandora) · [Install and update guide](docs/install.md)

## Choose how to listen

| Playback source | How it works |
| --- | --- |
| **Pandora web** | Choose **Open Pandora**, sign in, and start a station in the dedicated Chrome or Chromium window. Keep that window open while listening. |
| **Pithos** | On a desktop with Pithos installed, choose a station in Micro-Pandora and listen with the browser closed. Existing Pithos credentials and pins carry forward. |
| **Micro-Pandora** in publisher-configured builds | Approve the player in your default browser, close the tab, and play stations directly. The public 0.9.0 build has no live OAuth service configured, so this choice is hidden. |

Choose **Settings → Playback source** to switch. In the public release, **Automatic** uses Pithos when installed and Pandora web on stock Omarchy. Listeners need a Pandora account and the desktop tools for their chosen source. Hosting and developer credentials are publisher concerns. [First run](docs/first-run.md) · [Desktop requirements](docs/dependencies.md) · [Native sign-in](docs/native-sign-in.md)

## Performance

The visualizer follows the active playback source. Switching sources pauses the previous player when it offers pause. The album backdrop uses a reduced working image for the blur while keeping the full-size cover visible. [Changelog](CHANGELOG.md)

## Screenshots

[![Seven views of Micro-Pandora 0.9.0 showing synced lyrics, the bar mini player, playback and theme settings, station search, Spectrum, Orbit, and Echo with Omarchy colors](preview.webp)](https://micro23.github.io/Micro-Pandora/)

The [full-size gallery](https://micro23.github.io/Micro-Pandora/) includes all five visualizers, stock web setup, Pithos station menus, and the sign-in screen available in publisher-configured builds. Playback examples use fictional track and station data. The [player guide](docs/layout.md#screenshots) includes a walkthrough of each view.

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
