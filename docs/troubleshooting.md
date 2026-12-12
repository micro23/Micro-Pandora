# Troubleshooting

## The sign-in form is missing

Check [which build you installed](install.md). The experimental preview uses in-panel email and password sign-in. A publisher-configured build displays a pairing address and code after you select **Sign in with Pandora**. If you previously chose Pithos, select **Settings → Playback source → Micro-Pandora** to return to native playback.

## Pandora declined sign-in or playback

In the [direct sign-in preview](native-sign-in.md), select **Check connection** with both fields empty. Micro-Pandora checks whether Pandora issues a fresh sign-in cookie. This sends no account details and cannot verify a login.

- If the connection check fails, the app could not start a session. Check your network and service availability in your region.
- If Pandora requests extra verification or denies app access, direct sign-in may fail even with a valid password. Changing your password will not complete an app verification challenge.
- If you already use Pandora in a browser, the [device approval flow](native-sign-in.md#publisher-configured-oauth) can use that signed-in browser in a publisher-configured build. The direct preview has no approval service.

When reporting a problem, share the exact error text. Leave out passwords, cookies, tokens, email addresses, pairing codes and audio URLs.

For missing playback tools, run `~/.config/omarchy/plugins/io.github.micro23.micro-pandora/helpers/setup-deps --check`. The native player needs Python and FFmpeg. If the keyring is locked, unlock it to save a session across restarts. [Desktop requirements](dependencies.md)

## Bar icon does nothing

The panel must implement `open()`. Restart the shell:

```bash
omarchy restart shell
```

Confirm the plugin is enabled:

```bash
omarchy plugin list
```

## Hover still says the old tooltip / UI looks stale

`keepLoaded` services do not always pick up QML until a shell restart. Also
make sure the panel entry point listed in the installed `manifest.json`
is **not** zero bytes (that happened during development).

## Visualizer is still / not bouncing

Start playback, select a visualizer in the full player and check the selected output monitor:

```bash
~/.config/omarchy/plugins/io.github.micro23.micro-pandora/helpers/cava-run --monitor
pgrep -af spectrum-feed
```

## Pithos window keeps popping up

Choose **Settings → Hide Pithos window** in Micro-Pandora. The preference applies the next time Micro-Pandora starts the backend, too. Opening Pithos directly from the desktop can show its window.

## X does not stop Pithos

X calls `stopAndQuit`, which pauses and then quits Pithos only if Micro-Pandora
started it. A Pithos you opened yourself is paused and left running. To close
it by hand:

```bash
gdbus call --session --dest org.mpris.MediaPlayer2.io.github.Pithos --object-path /org/mpris/MediaPlayer2 --method org.mpris.MediaPlayer2.Quit
```

## Pins do not save

Press **P** on the highlighted row in **My list** or **Your stations**. Pithos saves its pins in `~/.config/omarchy/omapandora-pins.json`. Native builds keep their pins in `~/.config/omarchy/micro-pandora-native-pins.json`. Both files live outside the plugin so upgrades preserve them.

## Plugin folder as a symlink

Omarchy validation fails if the plugin directory is a symlink. Copy or git
clone into `~/.config/omarchy/plugins/<id>/`.
