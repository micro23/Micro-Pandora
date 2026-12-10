# Desktop requirements

The 0.10.0 release needs a playback source. Install the native Arch package for Pithos when using the unconfigured build. A publisher-configured OAuth build can play directly with FFmpeg. Neither source requires a listener-operated server. The following desktop tools support playback and the player interface.

| Tool | What uses it |
| --- | --- |
| Native Pithos package (unconfigured build) | Provides the desktop player, its GSettings schema, and the Python modules for station management. |
| Quickshell and Omarchy shell | Bar widget, mini player, full player, menus, and desktop theme. |
| Python | Run the playback, artwork, station, and lyrics helpers. |
| FFmpeg, PipeWire’s PulseAudio service and `pactl` (`libpulse`) | Capture playback output for the five visualizers. |
| ImageMagick | Extract a palette and build a soft backdrop when compatible artwork is available. |
| `jq` and standard shell tools | Read plugin metadata, select audio outputs, and run setup and update scripts. |

The Omarchy plugin installer adds and enables the plugin. Install the native Pithos package separately if your build requires it. The integration expects `/usr/bin/pithos`, its Python modules, and desktop settings schema. Run `helpers/setup-deps --check` from the checkout to see missing requirements. [Arch User Repository package](https://aur.archlinux.org/packages/pithos) [Install and update guide](install.md)

## Publisher-configured OAuth builds

Native audio uses FFmpeg and PulseAudio or PipeWire’s PulseAudio service. The default browser opens Pandora for approval. The desktop keyring and `secret-tool` from `libsecret` save the refresh token so the player can reconnect after a restart. The publisher provides the sign-in service. [Native sign-in and availability](native-sign-in.md)

## Existing Pithos installations

If you have Pithos, Micro-Pandora can continue using its MPRIS, station APIs and stored account. This path uses Pithos’s own dependencies, including PyGObject, libsecret and a desktop Secret Service for credentials. Releases before 0.8.0 require Pithos for all playback. [Pithos guide](pithos.md)
