# Micro-Pandora

Micro-Pandora brings Pandora radio to the Omarchy desktop. Use the bar mini player for quick controls, or open the full player for timed lyrics, audio visualizers, and station management. Both players can take their colors from the album cover or follow the current Omarchy theme. Pithos handles playback.

## Screenshots

[![Full player with a pinned station sidebar, album artwork, and Spectrum underneath](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp)

| Mini player | Synced lyrics |
| --- | --- |
| [![Mini player with track artwork and playback controls](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp) | [![Timed lyric ticker with the active word highlighted](docs/screenshots/lyrics.webp)](docs/screenshots/lyrics.webp) |

| Spectrum | Mirror |
| --- | --- |
| [![Spectrum frequency bars and peak markers](docs/screenshots/spectrum.webp)](docs/screenshots/spectrum.webp) | [![Mirror’s layered waveforms](docs/screenshots/mirror.webp)](docs/screenshots/mirror.webp) |
| **Orbit** | **Reactor** |
| [![Orbit’s bass-reactive rings](docs/screenshots/orbit.webp)](docs/screenshots/orbit.webp) | [![Reactor’s luminous filaments](docs/screenshots/reactor.webp)](docs/screenshots/reactor.webp) |
| **Echo** | **Off** |
| [![Echo’s perspective trail of frequency bands](docs/screenshots/echo.webp)](docs/screenshots/echo.webp) | [![Full player with visualizers off](docs/screenshots/off.webp)](docs/screenshots/off.webp) |

| Station library | Add station |
| --- | --- |
| [![Searchable station library with pin controls](docs/screenshots/stations.webp)](docs/screenshots/stations.webp) | [![Pandora catalog results with Add station buttons](docs/screenshots/add-station.webp)](docs/screenshots/add-station.webp) |
| **Player settings** | **Playlist manager** |
| [![Settings with Omarchy theme selected and the Pandora account field blank](docs/screenshots/settings.webp)](docs/screenshots/settings.webp) | [![Playlist manager with station checkboxes and a delete button](docs/screenshots/playlist-manager.webp)](docs/screenshots/playlist-manager.webp) |
| **Omarchy theme** | **Keyboard shortcuts** |
| [![Full player matching a violet Omarchy palette](docs/screenshots/omarchy-theme.webp)](docs/screenshots/omarchy-theme.webp) | [![Keyboard shortcuts overlay](docs/screenshots/shortcuts.webp)](docs/screenshots/shortcuts.webp) |

Screenshots use fictional playback and station data. See the [full screenshot gallery](https://micro23.github.io/Micro-Pandora/) and [layout guide](docs/layout.md).

## Install

Micro-Pandora supports Omarchy 4.5 and 4.6+. The Omarchy Plugins marketplace
install command is:

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Omarchy installs and enables the plugin, but it deliberately does not execute
plugin setup scripts or install system packages. To complete a fresh install
with missing dependencies and the app launcher, paste this command:

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable && "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/io.github.micro23.micro-pandora/scripts/setup.sh"
```

If you already added the plugin, run only the setup helper:

```bash
~/.config/omarchy/plugins/io.github.micro23.micro-pandora/scripts/setup.sh
```

Alternatively, install everything from a source checkout:

```bash
git clone https://github.com/micro23/Micro-Pandora.git && cd Micro-Pandora && ./scripts/setup.sh
```

Setup uses Omarchy’s package tools. It may prompt for your password or ask you
to review the Pithos AUR package. Dependencies are listed in `manifest.json`
and explained in [the dependency guide](docs/dependencies.md).

If you downloaded the old v0.7.3 archive, do not run its setup or update scripts; use the current checkout instead. If you installed Micro-Pandora before v0.5.10, follow the [upgrade steps](docs/install.md#upgrade-from-v059-or-earlier) to switch to the current plugin ID and keep your pinned stations.

## Remove

Run `omarchy plugin remove io.github.micro23.micro-pandora` to remove the plugin and its bar widget. See the [removal guide](docs/uninstall.md) for removing the launcher and optional local data.

## Use

- Left-click the music note in the bar for the mini player. Right-click for the full player.
- On first use, enter your Pandora email and password in **Settings**, then choose **Save and connect**. The password stays in the desktop keyring on that computer.
- Pithos runs on a hidden workspace by default. **Settings → Show Pithos window** opens the native interface when you need it.
- Browse or filter **Your stations**. Use the pin next to a station (or press **P**) to keep it in **My list**. Open **Stations → Add station** to search the Pandora catalog by artist, song, or genre and add a result. Press **Ctrl+B** to show or hide the station sidebar.
- The full player has play, pause, skip, thumbs up/down, "tired of song", volume, and mute controls, all centered symmetrically under the artwork. Progress is read-only because Pandora doesn’t offer seeking here.
- **♪ Lyrics** follows the current line or word and keeps the active cue centered over the play button. Use `[` and `]` for per-track timing adjustments, or `\` to reset. Lookups run while the full player is open and lyrics are enabled. They send the track’s artist, title, album, and duration over HTTPS to [LRCLIB](https://lrclib.net). Press **L** or use **Settings → Synced lyrics** to turn off lookups.
- The mini player on the Omarchy bar gives you a quick centered popup card with track details, album art, station badge, volume, and thumbs/tired controls.
- In **Settings → Player theme**, choose **Omarchy theme** to match the desktop in both players and follow theme changes live. **Album cover** is the default and colors the player from each track's artwork.
- Track and album titles automatically hide `(Explicit)` tags for a cleaner look.
- Choose **Spectrum** for frequency bars and peak markers, **Mirror** for reflecting waveforms, **Orbit** for bass-driven rings, **Reactor** for filaments that respond to bass, mids, and treble, or **Echo** for recent audio trails. **Off** stops the visualizer while Pandora keeps playing. Press **V** to cycle through the choices.
- Open **Settings → App updates** to check for a release and install it when you’re ready. Background checks can be turned off there.
- Open **Settings → Edit playlists** to select and remove unwanted stations. QuickMix is protected, and the station list refreshes after deletion.

See [installation](docs/install.md), [keyboard shortcuts](docs/keyboard.md), and [troubleshooting](docs/troubleshooting.md) for more.

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com). You can also open an issue on [GitHub](https://github.com/micro23/Micro-Pandora/issues).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
