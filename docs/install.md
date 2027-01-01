# Install and update Micro-Pandora

## Install

Copy this command into a terminal on a current stock Omarchy desktop.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Review the source and confirm any prompt from Omarchy. This installs from the repository’s default branch and enables the plugin. The player runs on [software supplied by Omarchy](dependencies.md). There is no second installer or package setup step.

Right-click the music note in the bar, sign in to Pandora, and pick a station. You need internet access and a Pandora account where the service is available. [First listen](first-run.md) · [Account and privacy](native-sign-in.md)

The [project site](https://micro23.github.io/Micro-Pandora/#install) copies the command above. The [Marketplace](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) reviews exact commits separately. Check its listed version if you install from there.

## App updates

If you already installed the GitHub repository with Omarchy, review and apply updates with Omarchy’s normal update prompt:

```bash
omarchy plugin update io.github.micro23.micro-pandora
```

Micro-Pandora 1.0 handles playback itself. Older playback preferences are ignored. If you used another player, sign in inside Micro-Pandora once. A previous external account stays with its original app.

In **Preferences → App updates**, check for updates, then choose **Update app**. On Omarchy it applies only the offered stable GitHub tag, validates it with Omarchy, and reloads the plugin. A locally modified checkout, custom source, or non-Git install needs its normal manual update path. If the plugin installs but the shell cannot reload it, use the shell restart below. On standalone Linux x86-64, **Update app** verifies the release bundle and restarts the app if it runs from a folder you own. For system-managed copies, use the original installation tool.

On Apple silicon, **Install update** downloads and verifies the Mac release, then replaces and relaunches the app. **Release notes** opens the changelog. Automatic checks are on by default and can be turned off. On Windows, download the [single EXE](https://github.com/micro23/Micro-Pandora/releases/latest/download/Micro-Pandora-Windows-x64.exe) to a writable folder. Older folder installs continue to use the ZIP updater. Starting with 1.4.3, Windows checks at launch and every 12 hours and downloads verified updates in the background. Choose **Install and restart** when ready. Turn off **Auto-download** to check manually. Fire TV and Android TV check a [separate TV release feed](../portable/tv/README.md#internet-facing-tv-update-mirror). Use **Settings → App updates** to check now. Approve the system installer if prompted. Update iPhone and CarPlay builds through [Xcode](../portable/README.md#build-locally).

If an older interface is still in memory after updating, restart the shell. The first restart from 1.0.3 or earlier interrupts playback. Start a station once in the updated player and [future shell restarts can reconnect](troubleshooting.md#restarting-the-shell-while-listening).

```bash
omarchy restart shell
```

[About the desktop tools](dependencies.md) · [Troubleshooting](troubleshooting.md) · [Uninstall](uninstall.md)
