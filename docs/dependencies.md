# Dependencies

On a stock Omarchy installation, **Pithos** is the extra package required for Pandora login and playback. Omarchy supplies the visualizer, artwork, and keyring tools. The manifest lists the package dependencies used by the plugin.

| Name | Package | Required | Why |
| --- | --- | --- | --- |
| [**Pithos**](https://github.com/pithos/pithos) | `pithos` from the AUR | Yes | Signs in to Pandora and plays the station. Micro-Pandora controls Pithos over MPRIS. |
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

## Native playback preview

The direct Pandora backend is being developed in a separate draft. It uses stock Omarchy packages and requires an approved Pandora application and HTTPS sign-in service for live playback. The stable installation uses Pithos. [Native Pandora draft](https://github.com/micro23/Micro-Pandora/pull/11)
