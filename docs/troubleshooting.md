# Troubleshooting

## I still see the old settings

Check that you installed the current version from the [GitHub repository](install.md#app-updates). The Marketplace can list an earlier reviewed commit. Version 1.0 opens the built-in Pandora account form directly. If the shell kept the previous version loaded after an update, run `omarchy restart shell` when ready to interrupt playback.

## Restarting the shell while listening

While you edit the desktop or restart the shell, the native player keeps playing independently. When the bar returns it reconnects to the current track, position, volume, artwork and stations. Paused music stays paused, and a stopped station waits for **Play**.

If the shell stays closed for 90 seconds, the player shuts down. Choose a station again after a longer outage or a new login. To silence playback immediately before disabling the plugin, press the **Media Stop** key or sign out first.

This requires the private runtime directory that Omarchy creates for your login. Without it, playback is tied to the open shell. The first restart after upgrading from 1.0.3 or earlier still stops the previous player.

## Audio quality and playback gaps

Open **Preferences** during a song. **Current song** shows the bitrate from Pandora, or an estimate marked **≈** when the player knows the file size and duration. **Output** reports the active device’s sample rate and Bluetooth codec when available. Reopen Preferences after switching devices to refresh it.

Micro-Pandora prefers High for Pandora playback by default on desktop, iPhone (including CarPlay audio), and Android/Fire TV. Pandora chooses the stream your plan and device can receive; playback uses the supported lower quality when High isn’t offered. Requesting High selects a source stream, not an upsampling mode, and it does not change your Pandora account settings. If High is off in Pandora, turn it on in [Pandora’s audio quality settings](https://help.pandora.com/s/article/Audio-quality), then start a new song. Standalone Apple Watch and the offline Samsung preview do not stream Pandora independently.

If a song cuts out and resumes, check Preferences before the track changes. **Longest decoder update gap** appears if FFmpeg went at least 0.8 seconds between progress reports during playback. The measurement ignores pauses and resets on each song. It can help narrow down where playback stalled, but it cannot detect every audible dropout. If the sound cuts out while progress stays steady, try the same song on another output.

## The music note is missing

Check that the plugin is enabled and that **Micro-Pandora** is in the bar layout. An existing install can be enabled again with `omarchy plugin enable io.github.micro23.micro-pandora`. Right-click the note to open the full player.

## My account details are correct but sign-in fails

Use **Preferences → Check connection** first. If that fails, check your network and whether Pandora is available in your region. If it succeeds, check the email address, any extra spaces, and the message from Pandora. A verification challenge or temporary service failure can prevent sign-in even with a correct password. Wait before retrying if Pandora asks you to. Never paste your password, cookies, or session tokens into an issue.

## Pandora keeps asking me to sign in

In **Preferences → Pandora account**, **Keep me signed in** is checked by default so your email and password are saved in your desktop keyring and expired sessions renew automatically. If you signed in earlier with it unchecked, sign out and sign back in with the box checked. Signing out stops playback and clears the saved login.

If Preferences says the login could not be saved, check that your desktop keyring is unlocked and `secret-tool` is available. If you just updated and the checkbox is missing on the sign-in form, the previous player may still be running. Log out of the desktop and back in when convenient. [Sign-in details](native-sign-in.md)

## Playback is silent or Next is unavailable

If the song timer advances in silence, open **Preferences** and check **Output**. Look for a muted player, a muted device or a stream using a different output from the desktop default. If only Micro-Pandora is silent, press the **Media Stop** key and then **Play** to open a fresh stream for the station. This may restart the song.

If every app is silent, lower the volume before switching to another device. Test the built-in speakers. If needed, run `omarchy restart audio` from the desktop terminal when you can briefly interrupt audio and microphone access in all apps. Select the desired output again and resume playback. On a customized desktop, check the [audio requirements](dependencies.md).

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

[Open an issue](https://github.com/micro23/Micro-Pandora/issues) with the installed version shown in Preferences, what you clicked, what you expected, and what happened. Crop account details and personal information out of screenshots.
