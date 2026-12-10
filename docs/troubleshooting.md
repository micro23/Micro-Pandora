# Troubleshooting

## Pandora opens but the panel has no track

Start a station in the Pandora window opened by Micro-Pandora. Sign in there on first use. It uses a separate browser profile, so a song playing in an ordinary browser tab belongs to a different session. Leave the Pandora window open while listening. If Pandora doesn’t publish a track title or offer a transport action, use the control in its window.

## Pandora asks me to sign in

Use your normal Pandora listener account on Pandora’s site. On an existing Pithos installation, Micro-Pandora’s Settings instead uses the Pithos account in your desktop keyring. [First run](first-run.md)

## There is no Micro-Pandora playback source in Settings

This is expected in the public 0.9.0 release. Native OAuth appears in builds with a publisher-configured sign-in service. To listen with the browser closed on a desktop that already has Pithos, select **Settings → Playback source → Pithos**. [Native sign-in and availability](native-sign-in.md)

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
