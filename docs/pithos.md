# Optional Pithos integration

Choose **Settings → Playback source → Pithos** to listen in Micro-Pandora with the browser closed. If Pithos is already installed, Micro-Pandora keeps its in-panel station browser, account settings, ratings, and playlist manager. Existing pins and keyring credentials continue to work.

## Life cycle

1. Open Micro-Pandora from the bar → `pithosctl launch` starts Pithos if needed
   (a second launch will **not** raise the window).
2. Hyprland can send the Pithos window to `special:pithos` so it stays off
   the regular workspaces.
3. `pithosctl` uses MPRIS (`PlayPause`, `Next`, playlists, Love/Ban/Tired).
4. **X** on Micro-Pandora → pause. If Micro-Pandora started this Pithos, it also
   sends MPRIS `Quit`, and ends that one process if it is still running a
   couple of seconds later. A Pithos you opened yourself is only paused.

Pithos is **not** in Hyprland autostart. It should not run 24/7.

## Helpers

- `pithosctl` — JSON status, station switch, ratings, launch, quit
- `cava-run` starts the FFmpeg spectrum reader on Pithos’s playback monitor.

## First login

Pithos stores the email in GSettings and the password in the desktop keyring under `io.github.Pithos.Account`. Existing Pithos credentials work in Micro-Pandora. Use **Show Pithos window** from Settings to reach the native interface.
