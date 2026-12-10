# Desktop requirements

The public 0.9.0 release plays Pandora on a stock Omarchy desktop using the browser and media tools below. Listeners sign in with their Pandora account. The standard install needs no listener-operated server or separate package installation on stock Omarchy.

| Tool | What uses it |
| --- | --- |
| Google Chrome or Chromium | The dedicated Pandora web window handles login, station selection and playback. Omarchy includes Chrome. Chromium is also supported on desktops that use it instead. |
| Quickshell and Omarchy shell | Bar widget, mini player, full player, menus, and desktop theme. |
| Python | Launch the dedicated browser and run the artwork, audio and lyrics helpers. |
| FFmpeg, PipeWire’s PulseAudio service and `pactl` (`libpulse`) | Capture playback output for the five visualizers. |
| ImageMagick | Extract a palette and build a soft backdrop when compatible artwork is available. |
| `jq` and standard shell tools | Read plugin metadata, select audio outputs, and run setup and update scripts. |

For a fresh installation, **Automatic** chooses an available backend. You can switch explicitly between **Pandora web** and **Pithos** in **Settings → Playback source**. The project installer checks the required desktop tools. On a customized system, `helpers/setup-deps --check` prints missing items. [Install and update guide](install.md)

## Publisher-configured OAuth builds

Native audio uses FFmpeg and PulseAudio or PipeWire’s PulseAudio service. The default browser opens Pandora for approval. The desktop keyring and `secret-tool` from `libsecret` save the refresh token so the player can reconnect after a restart. The publisher provides the sign-in service. [Native sign-in and availability](native-sign-in.md)

## Existing Pithos installations

If you have Pithos, Micro-Pandora can continue using its MPRIS, station APIs and stored account. This path uses Pithos’s own dependencies, including PyGObject, libsecret and a desktop Secret Service for credentials. Releases before 0.8.0 require Pithos for all playback. [Pithos guide](pithos.md)
