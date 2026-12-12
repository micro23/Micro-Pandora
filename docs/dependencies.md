# Desktop requirements

On stock Omarchy, use **Open Pandora** with the included Google Chrome browser. Chromium also works. Listening requires a Pandora account, internet access and service availability in your region. Micro-Pandora uses a separate browser profile and controls its media session through Quickshell. No additional package installation or server setup is required.

| Tool | What uses it |
| --- | --- |
| Chrome or Chromium | Runs Pandora in a dedicated window. Keep it open while listening. |
| Quickshell and Omarchy shell | Bar widget, mini player, full player, menus, and desktop theme. |
| Python | Run the playback, artwork, station, and lyrics helpers. |
| PipeWire’s PulseAudio service, `pactl` and `parec` (`libpulse`) | Locate the player stream and capture audio for visualizers. |
| FFmpeg | Required for native playback. With browser playback or Pithos, the visualizers can analyze audio in Python when FFmpeg is absent. |
| ImageMagick (optional) | Extract album colors and blur the backdrop. FFmpeg can handle both tasks. With only GStreamer, compatible covers still supply album colors. |
| Standard desktop tools | Bash, coreutils and Hyprland support launching and window focus. Python’s standard library handles lyrics and metadata. |

The Omarchy installer adds and enables the plugin. The visualizer and artwork tools are optional for playback. [Install and update guide](install.md)

## Publisher-configured OAuth builds

Native audio uses FFmpeg and PulseAudio or PipeWire’s PulseAudio service. The default browser opens Pandora for approval. The desktop keyring and `secret-tool` from `libsecret` save the refresh token so the player can reconnect after a restart. The publisher provides the sign-in service. [Native sign-in and availability](native-sign-in.md)

## Existing Pithos installations

If you have Pithos, Micro-Pandora can continue using its MPRIS, station APIs and stored account. This path uses Pithos’s own dependencies, including PyGObject, libsecret and a desktop Secret Service for credentials. Releases before 0.8.0 require Pithos for all playback. [Pithos guide](pithos.md)
