# Desktop requirements

Micro-Pandora runs inside Omarchy. Its [manifest](../manifest.json) declares zero additional package dependencies. A stock desktop already supplies the playback tools. You still need a Pandora account, a network connection, and access to Pandora in your region.

| Desktop component | What it does |
| --- | --- |
| Omarchy shell and Quickshell | Host the bar widget, panels, theme, and background service. |
| Python 3 | Run the included Pandora client and helpers with the standard library. No pip packages are required. |
| FFmpeg and PipeWire’s PulseAudio service | Decode and play the station stream. |
| `pactl` and `parec` from libpulse | Identify and monitor Micro-Pandora’s own playback stream for visualizers. |
| ImageMagick or FFmpeg | Read cover colors and prepare the blurred backdrop. |
| Desktop keyring with `secret-tool`, when available | Remember the Pandora session across restarts. Without it you can sign in for the current session. |

The optional launcher entry uses Bash and the desktop’s standard file tools. The shader files ship ready to use. Only developers rebuilding shaders need the Qt shader compiler.

[Installation](install.md) · [Account and network access](native-sign-in.md) · [Troubleshooting](troubleshooting.md)
