# Install and update Micro-Pandora

## Install

Copy this command into a terminal on a current stock Omarchy desktop.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Review the source and confirm any prompt from Omarchy. This uses the repository’s default branch and enables the plugin. The player runs on [software supplied by Omarchy](dependencies.md). There is no second installer or package setup step.

Right-click the music note in the bar, sign in to Pandora, and pick a station. You need internet access and a Pandora account where the service is available. [First listen](first-run.md) · [Account and privacy](native-sign-in.md)

The [project site](https://micro23.github.io/Micro-Pandora/#install) copies the command above. The [Marketplace](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) reviews exact commits separately. Check its listed version if you install from there.

## App updates

If you already installed the GitHub repository with Omarchy, update the existing plugin.

```bash
omarchy plugin update io.github.micro23.micro-pandora
```

Micro-Pandora 1.0 handles playback itself. Older playback preferences are ignored. If you used another player, sign in inside Micro-Pandora once. A previous external account stays with its original app.

In **Preferences → App updates**, choose **Review in terminal** on Omarchy. The version shown is the latest stable GitHub release. Omarchy shows the changes on the repository’s default branch, which may include newer commits. Review the diff and confirm to apply it, or decline to keep your current version. Restart the shell if prompted after updating.

On Apple silicon, **Install update** downloads and verifies the Mac release, then replaces and relaunches the app. **Release notes** opens the changelog. Automatic checks are on by default and can be turned off. On Windows, download the [single EXE](https://github.com/micro23/Micro-Pandora/releases/latest/download/Micro-Pandora-Windows-x64.exe) to a writable folder. Older folder installs continue to use the ZIP updater. Starting with 1.4.3, Windows checks at launch and every 12 hours and downloads verified updates in the background. Choose **Install and restart** when ready. Turn off **Auto-download** to check manually. On Fire TV and Android TV, use **Settings → App updates** or install the signed `Micro-Pandora-FireTV.apk` from the same release. Update iPhone and CarPlay builds through [Xcode](../portable/README.md#build-locally).

If an older interface is still in memory after updating, restart the shell. The first restart from 1.0.3 or earlier interrupts playback. Start a station once in the updated player and [future shell restarts can reconnect](troubleshooting.md#restarting-the-shell-while-listening).

```bash
omarchy restart shell
```

[About the desktop tools](dependencies.md) · [Troubleshooting](troubleshooting.md) · [Uninstall](uninstall.md)
