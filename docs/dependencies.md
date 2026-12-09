# Dependencies

Declared in `manifest.json` as well.

| Name | Package | Required | Why |
| --- | --- | --- | --- |
| [**Pithos**](https://github.com/pithos/pithos) | `pithos` | Yes | Pandora has no public hobby OAuth like Spotify. Pithos logs in, holds the station list, and plays audio. Micro-Pandora talks to it over MPRIS. |
| **FFmpeg** | Already on Omarchy (`ffmpeg`) | For the visualizer | Samples the PipeWire playback monitor. |
| **ImageMagick** | Already on Omarchy (`imagemagick`) | For album theming | Samples the artwork and renders the blurred backdrop. |
| **PyGObject** | `python-gobject` | Yes | Reads Pithos settings and communicates with the desktop keyring. |
| **Secret Service** | `libsecret` and a desktop keyring such as `gnome-keyring` | For sign-in | Stores the Pandora password where Pithos already looks for it. |
| **Omarchy** | Omarchy desktop | Yes | Quickshell host (`omarchy-shell`), bar, theme colors. |
| **PipeWire / Pulse** | already on Omarchy | Yes | Pithos playback and visualizer capture. |

## Install

Run `./scripts/setup.sh` from a [pinned checkout](install.md#2-check-out-the-reviewed-commit) to install the missing packages and register Micro-Pandora in the launcher. To install packages manually:

```bash
omarchy pkg add ffmpeg imagemagick python-gobject libsecret
omarchy pkg aur add pithos
```

Pithos is only in the AUR, not the official Arch repos, so it installs with
`omarchy pkg aur add`. Both commands skip anything already installed.
Install `gnome-keyring` if the session has no existing Secret Service provider.

## Runtime extras (usually already installed)

- `pactl` (libpulse) and `jq` find Pithos’s playback monitor or the default output.

## What Micro-Pandora does **not** use

- Spotify / OmaSpotify AuthManager
- A Pandora developer client id
- Chromium or a webview
