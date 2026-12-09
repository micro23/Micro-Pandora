# Micro-Pandora

Micro-Pandora is a Pandora player for the Omarchy desktop. Open it from the launcher or use the mini player on the bar. The full player enlarges the current album cover into a soft backdrop behind the sharp artwork and live visualizer. Both players pick up the album’s colors. Sign in from Micro-Pandora’s Settings and use Pithos as the playback backend.

## Screenshots

| Mini player | Full player |
| --- | --- |
| [![Mini player popup card with centered track details](docs/screenshots/mini-player.webp)](docs/screenshots/mini-player.webp) | [![Full player with station sidebar and centered controls](docs/screenshots/full-player.webp)](docs/screenshots/full-player.webp) |

| Live Synced Lyrics | Orbit Visualizer |
| --- | --- |
| [![Live synced lyrics with active line highlighting](docs/screenshots/lyrics.webp)](docs/screenshots/lyrics.webp) | [![Orbit rings below album artwork](docs/screenshots/orbit.webp)](docs/screenshots/orbit.webp) |

| Spectrum | Mirror |
| --- | --- |
| [![Spectrum with violet neon street cover art](docs/screenshots/spectrum.webp)](docs/screenshots/spectrum.webp) | [![Mirror with green ocean cover art](docs/screenshots/mirror.webp)](docs/screenshots/mirror.webp) |

| Orbit | Off |
| --- | --- |
| [![Orbit with lavender planet cover art](docs/screenshots/orbit.webp)](docs/screenshots/orbit.webp) | [![Off with terracotta desert cover art](docs/screenshots/off.webp)](docs/screenshots/off.webp) |

| Playlist manager |
| --- |
| [![Playlist manager showing a checkbox list of Pandora stations with a search box and delete button](docs/screenshots/playlist-manager.webp)](docs/screenshots/playlist-manager.webp) |

See the [screenshot gallery](https://micro23.github.io/Micro-Pandora/) and the [player layout guide](docs/layout.md#screenshots).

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
- Select a station in the sidebar. Use the pin next to the station name (or press **P**) to keep it in **My list**. Press **Ctrl+B** or click the sidebar icon to hide or show the station column.
- The full player has play, pause, skip, thumbs up/down, "tired of song", volume, and mute controls, all centered symmetrically under the artwork. Progress is read-only because Pandora doesn’t offer seeking here.
- The full player shows synchronized lyrics when **♪ Lyrics** is enabled and the full player is open, sending the current track's artist, title, album, and duration over HTTPS to [lrclib.net](https://lrclib.net). Press **L**, click **♪ Lyrics**, or toggle **Synced lyrics** in **Settings** to turn lookups off (or close the full player to stop and cancel any in-flight request); when lyrics are turned off, the audio visualizer smoothly expands to claim the full stage.
- The mini player on the Omarchy bar gives you a quick centered popup card with track details, album art, station badge, volume, and thumbs/tired controls.
- In **Settings → Player theme**, choose **Omarchy theme** to match the desktop in both players and follow theme changes live. **Album cover** is the default and colors the player from each track's artwork.
- Track and album titles automatically hide `(Explicit)` tags for a cleaner look.
- Choose **Spectrum**, **Mirror**, **Orbit**, **Reactor**, **Echo**, or **Off** in the header. Press **V** to cycle through the modes. Pandora keeps playing in **Off** mode.
- Open **Settings → App updates** to check for a release and install it when you’re ready. Background checks can be turned off there.
- Open **Settings → Edit playlists** to browse all your Pandora stations, check the ones you want removed, and delete them in one step. Pandora's website and apps make this painfully slow — the playlist manager does it in seconds. QuickMix is locked. The list refreshes automatically after deletion.

See [installation](docs/install.md), [keyboard shortcuts](docs/keyboard.md), and [troubleshooting](docs/troubleshooting.md) for more.

## Contact

For problems, feedback, or questions about Micro-Pandora, email [micro23@gmail.com](mailto:micro23@gmail.com).

## Credits

Micro-Pandora is based on [OmaPandora by Dankestrick](https://github.com/Dankestrick/OmaPandora), which was built on [OmaSpotify](https://github.com/jeremylanger/omaspotify). See the [MIT license](LICENSE) for the original copyright notices.
