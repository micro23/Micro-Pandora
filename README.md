# Micro-Pandora

Listen to Pandora from the Omarchy bar. Left-click the music note for the mini player or right-click for the full player with synced lyrics and seven visualizers.

**Development preview.** This branch adds experimental sign-in inside Micro-Pandora and native FFmpeg playback using stock Omarchy packages. Live playback has yet to be verified. Pandora may change its [unofficial REST interface](https://6xq.net/pandora-apidoc/rest/) or decline access to this client.

[Install](#install) · [Screenshot gallery](https://micro23.github.io/Micro-Pandora/) · [User guides](docs/README.md) · [Releases](https://github.com/micro23/Micro-Pandora/releases)

[![Prism in the full player, with close-ups of Orbit, Echo and Nebula](preview.webp)](https://micro23.github.io/Micro-Pandora/)

## Features

| Feature | How to use it |
| --- | --- |
| Mini player and full player | Left-click the music note for track information and playback controls. Right-click for the full player. Play or pause, stop, skip when available, mute, and adjust volume in either player. |
| Seven audio visualizers | Press **V** or click the header pill to switch between Spectrum bars, Mirror waveforms, Orbit’s ringed planet, Reactor, Echo’s rows of peaks, Nebula’s aurora, and Prism’s eight frequency ribbons. Choose **Off** to stop capture. |
| Album or Omarchy colors | In **Settings → Player theme**, choose colors from available artwork or follow your current Omarchy theme live. |
| Synced lyrics | Press **L** for timed lyrics. Follow individual words when the recording supplies word timestamps, or whole phrases with line timestamps. Use **[** and **]** for 50 ms timing adjustments saved per track. |
| Stations and feedback | Press **S** to show your stations, **Ctrl+F** to search and **P** to pin a station. Use the thumbs buttons when available. |
| Existing Pithos integration | Installations with Pithos can continue using in-panel catalog search, **My list** pins, playlist management, ratings, and the desktop keyring. |

## Install

For this preview, use the [development branch instructions](docs/install.md#development-preview). The standard Omarchy command follows the repository’s default branch. The [Marketplace](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) and [release installer](https://micro23.github.io/Micro-Pandora/#install) can each point to a different version with different playback requirements.

## Start listening

Right-click the music note, enter your Pandora email and password, then select **Sign in with Pandora**. If Pandora accepts the sign-in, select a station in the full player. This path requires no browser, Pithos or publisher service. A failed sign-in leaves you in the player.

- Existing [Pithos](docs/pithos.md) users can select it under **Settings → Playback source**.
- Optional [OAuth builds](docs/native-sign-in.md#publisher-configured-oauth) display a device code and an address you can visit on your phone.

[First run](docs/first-run.md) · [Desktop requirements](docs/dependencies.md)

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
- Direct sign-in sends your email and password only to `www.pandora.com` over HTTPS. Micro-Pandora never saves your password. If available, the desktop keyring retains a session token. Use **Settings → Sign out** to clear it. [Session details](docs/native-sign-in.md)
- Optional Pithos uses its own keyring entry for the password. [Remove saved data](docs/uninstall.md)
- Open **Settings → App updates** to check for a new stable release and copy its release link. [Pinned update instructions](docs/install.md#app-updates)

See the [user guides](docs/README.md) for setup, keyboard shortcuts, and troubleshooting. For source layout and local testing, see [Contributing](CONTRIBUTING.md).

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
