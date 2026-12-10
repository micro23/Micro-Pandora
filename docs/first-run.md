# First run

## Listen with the official web player

1. Open the music note on the Omarchy bar. Right-click it to open the full player.
2. Select **Open Pandora** in the full player. Chrome or Chromium opens Pandora’s site in a dedicated profile. Sign in there, even if your everyday browser already knows your account.
3. Choose a station and press play in Pandora. Once the browser publishes its media session, the Omarchy player can display track details and offer the controls available for that track.

Keep the Pandora window open while listening. Use it to search or edit stations, give feedback, sign out, and use any controls the browser doesn’t expose. The session stays in the dedicated profile for your next visit.

## Make the player yours

- Choose **Omarchy theme** in **Settings → Player theme** to keep the controls and visualizer in your desktop colors.
- Press **V** in the full player to cycle through the five visualizers, or select **Off** to stop visualizer capture.
- Press **L** to show lyrics for the current recording when available.
- Left-click the bar icon for the mini player. Press **Ctrl+/** in the full player to see its shortcuts.

## If you already use Pithos

In the public 0.9.0 release, **Settings → Playback source → Automatic** chooses Pithos when installed. Play a station directly in the panel and you can close the browser. In Pithos mode, **Settings → Save and connect** stores credentials in your desktop keyring. Use the station sidebar to pin stations to **My list** with **P**. Pins are stored in `~/.config/omarchy/omapandora-pins.json` outside the plugin directory. You can switch to the web player at any time in **Settings → Playback source → Pandora web**. [Pithos integration](pithos.md)

## Native sign-in in configured builds

The 0.9.0 code includes an OAuth source called **Micro-Pandora**. It appears when the publisher configures a live sign-in service. In a configured build, **Automatic** and a previously saved **Pandora web** preference select the built-in player. Approve access in your browser, close the tab, and select a station in the player. Public releases currently offer the web and Pithos paths above. [Native sign-in guide](native-sign-in.md)
