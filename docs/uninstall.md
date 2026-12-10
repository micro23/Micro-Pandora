# Uninstall Micro-Pandora

Close the Pandora window before removing the plugin. Sign out on Pandora first if you also want to end the listening session. Your browser profile, station pins, and optional Pithos account are stored outside the plugin directory.

## 1. Disable the bar widget

```bash
omarchy plugin disable io.github.micro23.micro-pandora
```

If that command is not available, edit `~/.config/omarchy/shell.json` and
delete the `io.github.micro23.micro-pandora` entry from `bar.layout` (usually
under `left`).

## 2. Remove the plugin files

```bash
omarchy plugin remove io.github.micro23.micro-pandora
omarchy restart shell
```

Pinned stations live outside the plugin:

```bash
rm -f ~/.config/omarchy/omapandora-pins.json
```

## 3. Remove the launcher entry and icon

If you installed the launcher, remove the files under your data directory:

```bash
rm -f -- "${XDG_DATA_HOME:-$HOME/.local/share}/applications/io.github.micro23.MicroPandora.desktop"
rm -f -- "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps/io.github.micro23.MicroPandora.png"
```

## 4. Web player profile

To clear this app’s saved login and browsing data, close its Pandora window and remove the dedicated profile folder `${XDG_DATA_HOME:-$HOME/.local/share}/io.github.micro23.micro-pandora.web` in your file manager. This step permanently deletes the local browser data for Micro-Pandora.

## 5. Stop Pithos if it is still running

```bash
gdbus call --session --dest org.mpris.MediaPlayer2.io.github.Pithos --object-path /org/mpris/MediaPlayer2 --method org.mpris.MediaPlayer2.Quit
```

## 6. Optional window rules

If you added Micro-Pandora / Pithos rules to `~/.config/hypr/hyprland.lua`, delete
those `o.window(...)` blocks and run `hyprctl reload`.

## 7. Optional packages

```bash
omarchy pkg drop pithos
```

This step is only for listeners who separately installed Pithos and want to remove it.

## 8. Optional source checkout

Your git clone of Micro-Pandora is **not** removed by the steps
above. Delete that folder yourself if you want the source gone too.
