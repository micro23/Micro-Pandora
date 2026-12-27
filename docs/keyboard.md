# Keyboard shortcuts

## Desktop media keys

Choose a station, then press **Esc** to hide the player. Omarchy can still control Micro-Pandora while you work in another window.

| Key | Action on stock Omarchy |
| --- | --- |
| Play or Pause | Toggle playback |
| Next or Alt+Play | Skip when Pandora allows it |
| Shift+Play | Switch between media sources if more than one app is open |
| Volume Up / Down | Adjust desktop volume |
| Mute | Mute or restore desktop audio |

To change just Micro-Pandora’s volume, use the slider or the player shortcuts below. Desktop controllers can also send a Stop command. The keyboard’s Stop key works when the player has focus.

## Inside the player

`Ctrl+/` or **?** in the header opens the list in the player. Use **Command+F** on Mac or **Ctrl+F** elsewhere to toggle full screen. Press **F** or **/** to find stations, and **P** to open Preferences. Pandora determines whether you can skip each track.

| Shortcut | Action |
| --- | --- |
| `Command+F` on Mac / `Ctrl+F` elsewhere | Toggle full screen |
| `F` or `/` | Find stations |
| `P` | Open Preferences outside text fields |
| `Command+P` on Mac / `Ctrl+P` elsewhere | Pin or unpin the highlighted station, including while typing in search |
| `S` | Hide or show the station sidebar |
| `Tab` / `F6` | Cycle **My list**, **Your stations**, then the **big player** |
| `↑` / `↓` | Move highlight inside the current Tab group (wraps) |
| `Enter` | Play the highlighted station (or play/pause on the big player) |
| `Space` | Play or pause |
| Media Stop key | Stop playback |
| `Ctrl+Right` | Next song |
| `Ctrl+Up` / `Ctrl+Down` | Volume |
| `M` | Mute or restore volume |
| `V` | Cycle Spectrum, Mirror, Orbit, Starling, Echo, Nebula, Prism, Random, and Off. Random shuffles the seven effects every 30 seconds. |
| `Alt+V` | Open the visualizer picker and use the arrow keys to choose a scene |
| `L` | Toggle synced lyrics |
| `[` / `]` / `\` | Delay or advance lyrics by 50 ms, or reset timing for the track |
| `Ctrl+/` | Shortcut list |
| `Command+W` on Mac / `Ctrl+W` or `Super+W` elsewhere | Close the player window and keep listening |
| `Command+Q` on Mac / `Ctrl+Shift+Q` or `Super+Q` elsewhere | Quit Micro-Pandora and stop playback, if the shortcut reaches the player |
| `Esc` | Return from station search, or close the player and keep listening |

Stock Omarchy uses both `Super+Q` and `Super+W` to close the focused window before the app receives the key. Use **Ctrl+Shift+Q** while Micro-Pandora is focused to quit the player without restarting the Omarchy shell. You can also run `omarchy-shell io.github.micro23.micro-pandora.player quitPlayer`. Reopen from the bar or app launcher when ready. Micro-Pandora does not change any system shortcuts.

**Optional: use Super+Q for Quit on Omarchy with Lua-based Hyprland.** This is a
compositor setting, not something an app update can enable by itself. It
preserves stock Super+Q for other apps and leaves Super+W alone.

1. Open the full Micro-Pandora player and find its exact window class:
   `hyprctl -j clients | jq -r '.[] | select(.title == "Micro-Pandora") | .class'`.
   If this doesn't identify a single class, don't guess; use Ctrl+Shift+Q.
2. Update the Omarchy plugin first so that its `quitPlayer` action is available.
   Save [the Lua module](examples/omarchy-super-q.lua) as
   `~/.config/hypr/micro-pandora-super-q.lua`. At the end of your personal
   `~/.config/hypr/bindings.lua`, after the stock bindings, load it with the
   class from step 1:

   ```lua
   dofile(os.getenv("HOME") .. "/.config/hypr/micro-pandora-super-q.lua")("EXACT_WINDOW_CLASS")
   ```
3. Run `hyprctl reload` and check `hyprctl configerrors`. With Micro-Pandora
   playing, test that Super+W closes only the window; reopen it and test that
   Super+Q stops playback and quits. On the Omarchy panel plugin, quitting the
   player does not quit the shell. To undo this, remove the `dofile` line and
   reload. On older Omarchy without Lua bindings, keep using Ctrl+Shift+Q.

The example uses Hyprland's [conditional bindings](https://wiki.hypr.land/configuring/core/binds/)
and [window dispatchers](https://wiki.hypr.land/configuring/core/dispatchers/).

Use **F** to search your library and live radio by words in any order. Try a call sign such as `WPDH`, `local` for the Hudson Valley, or `nationwide` for national broadcasts. The **Pinned**, **Recent**, **Local** and **Nationwide** filters narrow the station list. Scroll down for more broadcasts. Live broadcasts use Play/Pause and volume. When live lyrics appear, use **Page Up** and **Page Down** to read them. Play after a pause rejoins the live stream. For example, `jazz cafe` finds **Café Jazz Radio**. Use the arrow keys to highlight a match and **Enter** to play it. If there are no matches, **Enter** searches the Pandora catalog with the original spelling.

## Tab groups

1. **My list** — pinned stations in the top-left frame. Highlight starts on the
   first pin.
2. **Your stations** — the rest of your library. Use the arrows to scroll.
3. **Big player** — album art, visualizer, and sound bar. Space pauses here.

The progress bar shows elapsed time. Pandora radio does not support seeking or going back to a previous song.
