# Remove Micro-Pandora

Open **Preferences → Pandora account → Sign out** first to clear the saved session and request sign-out from Pandora. Resolve any keyring error before removing the player.

```bash
omarchy plugin remove io.github.micro23.micro-pandora
```

If you used **Add to app launcher**, you can remove the shortcut and its icon separately.

```bash
rm -f -- "${XDG_DATA_HOME:-$HOME/.local/share}/applications/io.github.micro23.MicroPandora.desktop"
rm -f -- "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps/io.github.micro23.MicroPandora.png"
```

If you also want to discard your local **My list** pins, delete `~/.config/omarchy/micro-pandora-native-pins.json`. This leaves your stations on Pandora intact.

[Install again](install.md)
