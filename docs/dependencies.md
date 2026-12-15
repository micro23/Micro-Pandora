# Desktop requirements

Micro-Pandora runs inside Omarchy. Its [manifest](../manifest.json) declares zero additional package dependencies. A stock desktop already supplies the playback tools. You still need a Pandora account, a network connection, and access to Pandora in your region.

| Desktop component | What it does |
| --- | --- |
| Omarchy shell and Quickshell | Host the bar widget, panels, theme, and background service. |
| Python 3 | Run the included Pandora client and helpers with the standard library. No pip packages are required. |
| Omarchy’s Python GIO bindings (`python-gobject`) and session D-Bus | Connect the player to the desktop media keys through MPRIS. Playback and in-player controls also work without these bindings. |
| FFmpeg and PipeWire’s PulseAudio service | Decode and play the station stream. |
| `pactl` and `parec` from libpulse | Identify and monitor Micro-Pandora’s own playback stream for visualizers. |
| ImageMagick or FFmpeg | Read cover colors and prepare the blurred backdrop. |
| Desktop keyring with `secret-tool`, when available | Remember the Pandora session across restarts. Without it you can sign in for the current session. |

## Playback during shell restarts

The shell talks to a single native player through private named pipes in `$XDG_RUNTIME_DIR/micro-pandora-player`. Commands and playback state travel in memory. The player waits up to 90 seconds for a replacement shell, then exits. This does not install a system service, add a startup entry or save a listening history.

The player queues up to 256 KiB of compressed audio from the current track in memory and requests a 300 ms output buffer. The desktop audio service sets the playback pace. While the shell is busy, pending position updates collapse to the latest state. The current song’s decoder timings stay in memory and reset when the song changes.

## Optional launcher entry

Only **Preferences → Add to app launcher** calls [the launcher helper](../helpers/setup-deps) with `--launcher`. It uses Bash and standard desktop tools to create the following files under `$XDG_DATA_HOME`, which defaults to `~/.local/share`.

- `applications/io.github.micro23.MicroPandora.desktop`
- `icons/hicolor/256x256/apps/io.github.micro23.MicroPandora.png`

The helper preserves custom entries and existing icons. It can migrate an exact match for the older stock desktop entry. The helper’s `--check` and `--require` modes only check for Python and FFmpeg. It never installs packages, requests administrator privileges, or runs during plugin installation. [Remove the launcher files](uninstall.md).

## Developer tools

The shader files ship ready to use. Only developers rebuilding shaders need the Qt shader compiler.

[Installation](install.md) · [Account and network access](native-sign-in.md) · [Troubleshooting](troubleshooting.md)
