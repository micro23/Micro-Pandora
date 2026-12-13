# Troubleshooting

## I still see the old settings

Check that you installed the current version from the [GitHub repository](install.md#app-updates). The Marketplace can list an earlier reviewed commit. Version 1.0 opens the built-in Pandora account form directly. If the shell kept the previous version loaded after an update, run `omarchy restart shell` when ready to interrupt playback.

## The music note is missing

Check that the plugin is enabled and that **Micro-Pandora** is in the bar layout. An existing install can be enabled again with `omarchy plugin enable io.github.micro23.micro-pandora`. Right-click the note to open the full player.

## My account details are correct but sign-in fails

Use **Settings → Check connection** first. If that fails, check your network and whether Pandora is available in your region. If it succeeds, check the email address, any extra spaces, and the message from Pandora. A verification challenge or temporary service failure can prevent sign-in even with a correct password. Wait before retrying if Pandora asks you to. Never paste your password, cookies, or session tokens into an issue.

If you need to sign in after every restart, check that your desktop keyring is unlocked and `secret-tool` is available. The player can still run for the current session. [Sign-in details](native-sign-in.md)

## Playback is silent or Next is unavailable

Check the player’s own mute state and volume, then the desktop audio output. If playback stopped, press **Play** to open a fresh stream for the selected station. On a customized desktop, check the [audio requirements](dependencies.md).

If Next reports HTTP 403 while songs change normally on their own, [update to 1.0.1 or later](install.md#app-updates) and reopen the player. Version 1.0.1 sends the request through the signed-in playback session.

**Next** and **Ctrl+Right** ask Pandora to skip. The player disables the button while a request is pending or when the track cannot be skipped. If Pandora refuses the skip, the player keeps the current song and shows a message. Ratings also depend on the current track.

## The keyboard controls another app

Start a station and press **Shift+Play** to switch the media source to Micro-Pandora. Try **Play/Pause**, then **Next** on a song with the skip button enabled. On keyboards without Next, use **Alt+Play**. Desktop volume keys affect all apps. **Ctrl+Up**, **Ctrl+Down** and **M** in the player affect only Micro-Pandora.

If the player never appears as a media source, reload the shell after updating and start a station again. On a customized desktop, check that the [stock desktop components](dependencies.md) are available. The player registers as `org.mpris.MediaPlayer2.micro_pandora` on the session bus when a station is selected and releases the name when you sign out.

## There are no lyrics or the timing is off

Open the full player and press **L** to enable lyrics. Some recordings have no match or only line timing. Use `[` and `]` to adjust the timing by 50 ms per press, or press `\` to reset the correction for this track.

## A visualizer is still

Play a station in the full player and press **V** to choose an active mode. **Off** stops the stream monitor. On a customized system check `pactl info` and `command -v parec`. The monitor follows the player stream, so other desktop audio should not drive the effect. Rendering can vary with your graphics backend.

## Report a problem

[Open an issue](https://github.com/micro23/Micro-Pandora/issues) with the installed version shown in Settings, what you clicked, what you expected, and what happened. Crop account details and personal information out of screenshots.
