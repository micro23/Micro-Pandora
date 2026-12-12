# Desktop requirements

The development preview uses stock Omarchy packages. Direct sign-in needs a Pandora account, internet access and service availability in your region. The experimental client has yet to be verified against live Pandora. [Sign-in details](native-sign-in.md)

| Tool | What uses it |
| --- | --- |
| Quickshell and Omarchy shell | Bar widget, mini player, full player, menus, and desktop theme. |
| Python | Run the playback, artwork, station, and lyrics helpers. |
| PipeWire’s PulseAudio service, `pactl` and `parec` (`libpulse`) | Locate the player stream and capture audio for visualizers. |
| FFmpeg | Required for native playback. With Pithos, the visualizers can analyze audio in Python when FFmpeg is absent. |
| ImageMagick (optional) | Extract album colors and blur the backdrop. FFmpeg can handle both tasks. With only GStreamer, compatible covers still supply album colors. |
| Desktop keyring and `secret-tool` (optional) | Save the native session token across restarts. Without a usable keyring, sign-in lasts for the current session. |
| Standard desktop tools | Bash, coreutils and Hyprland support launching and window focus. Python’s standard library handles lyrics and metadata. |

The Omarchy installer adds and enables the plugin. The visualizer and artwork tools are optional for playback. [Install and update guide](install.md)

Native audio uses FFmpeg with PulseAudio or PipeWire’s PulseAudio service. Direct sign-in requires no publisher service. Only [OAuth builds](native-sign-in.md#publisher-configured-oauth) use a publisher’s sign-in service.

## Existing Pithos installations

If you have Pithos, Micro-Pandora can continue using its MPRIS, station APIs and stored account. This path uses Pithos’s own dependencies, including PyGObject, libsecret and a desktop Secret Service for credentials. Releases before 0.8.0 require Pithos for all playback. [Pithos guide](pithos.md)
