# Micro-Pandora

Micro-Pandora is a Pandora radio player for the Omarchy desktop. Open a mini player from the bar or bring up the full player for lyrics, visualizers, and stations. Pithos handles playback in the background.

[Install Micro-Pandora](#install) · [Browse all 15 screenshots](https://micro23.github.io/Micro-Pandora/) · [Keyboard shortcuts](docs/keyboard.md)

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

Copy this command into a terminal on Omarchy 4.5 or 4.6+. It fetches the pinned [v0.7.25 release](https://github.com/micro23/Micro-Pandora/releases/tag/v0.7.25), installs missing dependencies, enables the bar widget, and adds Micro-Pandora to the launcher. Omarchy may ask you to approve the Pithos AUR package.

```bash
bash -c 'set -eu
  commit=b9503aa2ecca422db3ff3bef4a959aed5470bc86
  setup_dir=$(mktemp -d)
  trap "rm -rf -- \"\$setup_dir\"" EXIT
  git -C "$setup_dir" init -q
  git -C "$setup_dir" fetch --quiet --depth=1 --no-tags https://github.com/micro23/Micro-Pandora.git "$commit"
  test "$(git -C "$setup_dir" rev-parse --verify "FETCH_HEAD^{commit}")" = "$commit"
  git -C "$setup_dir" checkout --quiet --detach "$commit"
  "$setup_dir/scripts/setup.sh"'
```

Open **Micro-Pandora** from the launcher and sign in. For an existing installation, see the [update instructions](docs/install.md#app-updates).

## Screenshots

[![Six views of Micro-Pandora showing the full player with lyrics, the bar mini player, station search, Spectrum, Orbit, and the live Omarchy theme with Echo](preview.webp)](https://micro23.github.io/Micro-Pandora/)

Open the [full-size gallery](https://micro23.github.io/Micro-Pandora/) or choose a view below. The screenshots use demo playback and station data.

| Full player | Mini player |
| --- | --- |
| [![Full player with a pinned station sidebar, album artwork, and Spectrum underneath](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp) | [![Mini player with track artwork and playback controls](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp) |

### Lyrics and visualizers

| Synced lyrics | Spectrum |
| --- | --- |
| [![Timed lyric ticker with the active word highlighted](docs/screenshots/lyrics.webp)](docs/screenshots/lyrics.webp) | [![Spectrum frequency bars and peak markers](docs/screenshots/spectrum.webp)](docs/screenshots/spectrum.webp) |
| **Mirror** | **Orbit** |
| [![Mirror’s layered waveforms](docs/screenshots/mirror.webp)](docs/screenshots/mirror.webp) | [![Orbit’s bass-reactive rings](docs/screenshots/orbit.webp)](docs/screenshots/orbit.webp) |
| **Reactor** | **Echo** |
| [![Reactor’s luminous filaments](docs/screenshots/reactor.webp)](docs/screenshots/reactor.webp) | [![Echo’s perspective trail of frequency bands](docs/screenshots/echo.webp)](docs/screenshots/echo.webp) |

See the [player with visualizers off](docs/screenshots/off.webp).

### Stations, settings, and themes

| Station library | Add station |
| --- | --- |
| [![Searchable station library with pin controls](docs/screenshots/stations.webp)](docs/screenshots/stations.webp) | [![Pandora catalog results with Add station buttons](docs/screenshots/add-station.webp)](docs/screenshots/add-station.webp) |
| **Player settings** | **Playlist manager** |
| [![Settings with Omarchy theme selected and the Pandora account field blank](docs/screenshots/settings.webp)](docs/screenshots/settings.webp) | [![Playlist manager with station checkboxes and a delete button](docs/screenshots/playlist-manager.webp)](docs/screenshots/playlist-manager.webp) |
| **Omarchy theme** | **Keyboard shortcuts** |
| [![Full player matching a violet Omarchy palette](docs/screenshots/omarchy-theme.webp)](docs/screenshots/omarchy-theme.webp) | [![Keyboard shortcuts overlay](docs/screenshots/shortcuts.webp)](docs/screenshots/shortcuts.webp) |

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

See [installation](docs/install.md), [keyboard shortcuts](docs/keyboard.md), the [layout guide](docs/layout.md), and [troubleshooting](docs/troubleshooting.md) for more.

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
