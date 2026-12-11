# Micro-Pandora

Micro-Pandora brings Pandora to the Omarchy bar. Left-click the music note for the mini player, or right-click for artwork, synced lyrics, seven visualizers, and playback controls. The **0.12.1 release** keeps playback, stations, and ratings inside Micro-Pandora. It uses an installed Pithos client or a publisher-configured Pandora OAuth connection. The published 0.9.0 release also includes an older web-player mode. [0.9.0 release guide](https://github.com/micro23/Micro-Pandora/tree/v0.9.0#readme)

[Install](#install) · [Screenshot gallery](https://micro23.github.io/Micro-Pandora/) · [User guides](docs/README.md) · [Releases](https://github.com/micro23/Micro-Pandora/releases)

## Features

| Feature | How to use it |
| --- | --- |
| Mini player and full player | Left-click the music note for track information and playback controls. Right-click for the full player. Play or pause, stop, skip when available, mute, and adjust volume in either player. |
| Seven audio visualizers | Press **V** or click the header pill to switch between Spectrum bars, Mirror waveforms, Orbit rings, Reactor filaments, Echo 3D ridges, Nebula aurora, Prism caustics, and Off. |
| Album or Omarchy colors | In **Settings → Player theme**, choose colors from available artwork or follow your current Omarchy theme live. |
| Synced lyrics | Press **L** for timed lyrics. When a matching recording has lyrics, follow the active words and adjust the timing for that track. |
| Stations and feedback | Search the catalog, add a station, pin it to **My list**, and use the thumbs buttons for tracks that accept feedback. |
| Existing Pithos integration | Installations with Pithos can continue using in-panel catalog search, **My list** pins, playlist management, ratings, and the desktop keyring. |

## Install

The Omarchy command below installs the current default branch and enables the bar widget. To play from this release without publisher-configured OAuth, the desktop also needs the native Pithos package. [Desktop requirements](docs/dependencies.md)

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora --enable
```

For a specific **published release**, the project’s **Copy install command** checks GitHub for the latest stable tag and pins its commit. Check the displayed version. The Marketplace shows its own reviewed snapshot and install status. [Release installer](https://micro23.github.io/Micro-Pandora/#install) · [Marketplace listing](https://omarchyplugins.com/plugin.html?id=io.github.micro23.micro-pandora) · [Install and update guide](docs/install.md)

## Choose how to listen

| Playback source | How it works |
| --- | --- |
| **Pithos** | Open **Settings → Pandora account** to connect an existing Pithos account or save your Pandora email and password in the desktop keyring. Choose a station in Micro-Pandora. |
| **Micro-Pandora** in publisher-configured builds | Select **Sign in with Pandora**, approve access, and close the authorization tab. The built-in player handles the audio, artwork, station list, and playback controls. |

**Automatic** selects a configured OAuth player or the installed Pithos client. A saved web-player selection follows the available player after upgrading. If no playback source is available, the panel shows setup information. [First run](docs/first-run.md) · [Native sign-in](docs/native-sign-in.md)

## Performance

The visualizer follows the active playback source. Switching sources pauses the previous player when it offers pause. The album backdrop uses a reduced working image for the blur while keeping the full-size cover visible. [Changelog](CHANGELOG.md)

## Screenshots

[![Seven views of Micro-Pandora 0.9.0 showing synced lyrics, the bar mini player, playback and theme settings, station search, Spectrum, Orbit, and Echo with Omarchy colors](preview.webp)](https://micro23.github.io/Micro-Pandora/)

The gallery shows the mini and full players, all five visualizers, Pithos station menus, and the OAuth screen in a publisher-configured build. The screenshots use fictional stations and tracks. [Full-size gallery](https://micro23.github.io/Micro-Pandora/) · [Player guide](docs/layout.md#screenshots)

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
- Pithos stores your account password in the desktop keyring. In an OAuth build, the browser opens only when you choose to authorize Micro-Pandora. Play, station changes, and ratings stay inside the app.
- Open **Settings → App updates** to check for a new stable release and read its notes. [Pinned update instructions](docs/install.md#app-updates)

See the [user guides](docs/README.md) for setup, keyboard shortcuts, and troubleshooting. For source layout and local testing, see [Contributing](CONTRIBUTING.md).

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
