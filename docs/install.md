# Install Micro-Pandora

## Development preview

The experimental native player is on [`improve/player-controls`](https://github.com/micro23/Micro-Pandora/tree/improve/player-controls). For a fresh install, [review the preview](https://github.com/micro23/Micro-Pandora/tree/improve/player-controls) and copy this command.

```bash
git clone --branch improve/player-controls --single-branch https://github.com/micro23/Micro-Pandora.git Micro-Pandora-preview && ./Micro-Pandora-preview/scripts/setup.sh
```

The preview installer copies the plugin, enables it and adds the launcher. Setup leaves an existing Git-managed plugin in place and stops if the plugin ID is already installed that way. Right-click the music note and follow the [first-run guide](first-run.md). The [native sign-in guide](native-sign-in.md) covers the limits of this experimental build.

## Default branch and releases

The standard Omarchy command installs the current **default branch**. Use the instructions from that version, which may have different playback requirements.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora --enable
```

The [project site](https://micro23.github.io/Micro-Pandora/#install) offers a command pinned to the latest stable release. The [Marketplace](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) reviews specific commits and controls its own install button. Check the version and commit on each listing before installing.

## Check out a reviewed commit

Copy the full 40-character commit SHA for the version you intend to install from the [Omarchy Marketplace verification record](https://plugins.omarchy.org/plugin.html?id=io.github.micro23.micro-pandora) or the [release notes](https://github.com/micro23/Micro-Pandora/releases). Use the Marketplace’s verified SHA when you want the reviewed snapshot. The version and SHA can differ from GitHub’s latest branch head.

```bash
reviewed_commit='PASTE_THE_FULL_COMMIT_SHA_HERE'
[[ "$reviewed_commit" =~ ^[0-9a-f]{40}$ ]] &&
  git clone --no-checkout https://github.com/micro23/Micro-Pandora.git &&
  cd Micro-Pandora &&
  git fetch --no-tags origin "$reviewed_commit" &&
  test "$(git rev-parse --verify 'FETCH_HEAD^{commit}')" = "$reviewed_commit" &&
  git checkout --detach "$reviewed_commit" &&
  test "$(git rev-parse HEAD)" = "$reviewed_commit"
```

When you are ready to install the checked-out version, run `./scripts/setup.sh`. Setup checks the required tools, enables the plugin, and adds the launcher entry. The dependency guide lists what you need for each playback source. [Desktop requirements](dependencies.md)

For development, `./scripts/install.sh` copies the plugin payload from a local checkout. It stops if a managed installation contains local edits or the destination is already a Git checkout. When replacing a managed copy it prints the backup directory.

## Upgrade from v0.5.9 or earlier

Starting with v0.5.10, Micro-Pandora uses `io.github.micro23.micro-pandora`. To move an
existing Micro-Pandora installation from the former OmaPandora ID:

1. Disable the old player with `omarchy plugin disable io.github.dankestrick.omapandora`.
2. Follow the [pinned installation steps](#check-out-a-reviewed-commit).
   Setup enables the new ID and
   updates the launcher entry.
3. If you customized the old bar widget, reapply those settings to the new
   widget. In custom shortcuts for Micro-Pandora, replace
   `io.github.dankestrick.omapandora` with `io.github.micro23.micro-pandora`.
   For Omarchy Config Sync, sync the new plugin and updated bindings from
   the upgraded device, then apply them on the other devices.
4. Once you have verified the new player, remove the old plugin with
   `omarchy plugin remove io.github.dankestrick.omapandora` if you no
   longer use it.

Selecting Pithos lets you reuse the existing Pithos pins and credentials. Native playback has its own pins and sign-in.

## App updates

**Settings → App updates → Check for updates** announces new stable releases. **Copy release link** copies the GitHub URL to your clipboard. You choose the version and commit to install from the terminal.

On v0.7.25 and later, the installed helper accepts the release version and the full commit SHA from the review record or release notes:

```bash
release_version='PASTE_VERSION_WITHOUT_V_HERE'
reviewed_commit='PASTE_THE_FULL_COMMIT_SHA_HERE'
plugin="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/io.github.micro23.micro-pandora"
"$plugin/helpers/release-update" install "$release_version" "$reviewed_commit" &&
  omarchy restart shell
```

The helper verifies the fetched commit and manifest version. It fast-forwards clean Git installations and keeps a complete backup when replacing a copied installation. Credentials, pins, and widget settings live outside the replaced directory.

For an older copy, use the [pinned checkout steps](#check-out-a-reviewed-commit) and run `./scripts/setup.sh` from that checkout. For an older Git installation already using the current plugin ID, fetch the full reviewed SHA from the plugin directory, verify `FETCH_HEAD^{commit}` matches that SHA, and run `git merge --ff-only --no-overwrite-ignore "$reviewed_commit"` before restarting the shell. Older plugin IDs use the migration above.
