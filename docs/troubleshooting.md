# Troubleshooting

## A playback button brings up the Pandora website

The public 0.9.0 release includes a web-player mode. On that release, select **Settings → Playback source → Pithos** to use an installed Pithos client. In the 0.10.0 preview, ordinary controls stay in Micro-Pandora. In a configured OAuth build, the authorization page opens when you select **Sign in with Pandora**. After approval you can close it. [First run](first-run.md)

## The player asks me to set up a playback source

The unconfigured development build needs the native Pithos package on the desktop. Check that `/usr/bin/pithos` exists and run `helpers/setup-deps --check` from the plugin directory for missing requirements. Then open **Settings → Pandora account** to connect. [Desktop requirements](dependencies.md)

## There is no Sign in with Pandora button

OAuth sign-in appears in builds configured with the publisher’s Pandora application and sign-in service. With Pithos, enter your account details directly in the panel. [Native sign-in and availability](native-sign-in.md)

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
