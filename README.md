# Micro-Pandora

Listen to Pandora from the Omarchy bar. Left-click the music note for the mini player, or right-click for the full player with stations, lyrics, and seven visualizers. The standard plugin plays through Pithos. Publisher-configured builds also support Pandora OAuth.

[Install](#install) · [Screenshot gallery](https://micro23.github.io/Micro-Pandora/) · [User guides](docs/README.md) · [Releases](https://github.com/micro23/Micro-Pandora/releases)

[![Prism in the full player, with close-ups of Orbit, Echo and Nebula](preview.webp)](https://micro23.github.io/Micro-Pandora/)

## Features

| Feature | How to use it |
| --- | --- |
| Mini player and full player | Left-click the music note for track information and playback controls. Right-click for the full player. Play or pause, stop, skip when available, mute, and adjust volume in either player. |
| Seven audio visualizers | Press **V** or click the header pill to switch between Spectrum bars, Mirror waveforms, Orbit’s ringed planet, Reactor, Echo’s rows of peaks, Nebula’s aurora, and Prism’s eight frequency ribbons. Choose **Off** to stop capture. |
| Album or Omarchy colors | In **Settings → Player theme**, choose colors from available artwork or follow your current Omarchy theme live. |
| Synced lyrics | Press **L** for timed lyrics. Follow individual words when the recording supplies word timestamps, or whole phrases with line timestamps. Use **[** and **]** for 50 ms timing adjustments saved per track. |
| Stations and feedback | Press **S** to open or close the sidebar. Search the catalog, add a station, pin it to **My list**, and use the thumbs buttons for tracks that accept feedback. |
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

The visualizers follow bass, midrange, and treble from the playback stream. Peaks rise and settle smoothly. The selected scene stays visible while the next song connects. Switching sources pauses the previous player when it offers pause. The album backdrop uses a reduced working image for the blur while keeping the full-size cover visible. [Changelog](CHANGELOG.md)

## Screenshots

Prism splits white light into colors that grow independently with the music. Orbit wraps the spectrum around a planet, and Echo keeps earlier beats visible in its back rows. The gallery shows all seven modes with a demo recording and fictional stations. [Full-size gallery](https://micro23.github.io/Micro-Pandora/#visualizers)

| Orbit | Echo |
| --- | --- |
| [![Ringed planet in the Now Playing stage](docs/screenshots/orbit.webp)](docs/screenshots/orbit.webp) | [![Echo spectrum rows receding behind the live row](docs/screenshots/echo.webp)](docs/screenshots/echo.webp) |

| Timed lyrics | Nebula |
| --- | --- |
| [![The active lyric cue above playback](docs/screenshots/lyrics.webp)](docs/screenshots/lyrics.webp) | [![Nebula's colored aurora beneath the cover](docs/screenshots/nebula.webp)](docs/screenshots/nebula.webp) |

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
