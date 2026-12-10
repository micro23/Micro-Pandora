# Install Micro-Pandora

For the 0.10.0 preview, install the native Pithos package or use a build configured by the publisher for Pandora OAuth. The public 0.9.0 release also offered browser playback. [0.9.0 installation guide](https://github.com/micro23/Micro-Pandora/blob/v0.9.0/docs/install.md) [Playback sources and first run](first-run.md)

## 1. Add the plugin

The standard Omarchy installer clones the repository’s current default branch and enables the plugin. The preview becomes available through this command once its changes reach the default branch.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora --enable
```

Open the music note in the bar. Right-click for the full player. The optional app launcher entry can be added from Settings. [First run](first-run.md)

The project site also offers a **Copy install command** for the latest stable GitHub release. Its button verifies the tag’s exact commit and displays the version before you paste. This path adds the app launcher entry during setup. [Latest stable release installer](https://micro23.github.io/Micro-Pandora/#install)

Marketplace verification applies to the individual commit shown on the plugin listing. The Marketplace handles the review and availability of its own install button. [Marketplace listing](https://omarchyplugins.com/plugin.html?id=io.github.micro23.micro-pandora)

## 2. Check out the reviewed commit

Copy the full 40-character commit SHA for the version you intend to install from the [Omarchy Marketplace verification record](https://omarchyplugins.com/plugin.html?id=io.github.micro23.micro-pandora) or the [release notes](https://github.com/micro23/Micro-Pandora/releases). Use the Marketplace’s verified SHA when you want the reviewed snapshot. The version and SHA can differ from GitHub’s latest branch head.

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
2. Follow the [pinned installation steps](#2-check-out-the-reviewed-commit).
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

The new player reads the same pinned-station file and Pithos credentials.

## App updates

**Settings → App updates → Check for updates** announces new stable releases and opens their notes. You choose the version and commit to install from the terminal.

On v0.7.25 and later, the installed helper accepts the release version and the full commit SHA from the review record or release notes:

```bash
release_version='PASTE_VERSION_WITHOUT_V_HERE'
reviewed_commit='PASTE_THE_FULL_COMMIT_SHA_HERE'
plugin="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/io.github.micro23.micro-pandora"
"$plugin/helpers/release-update" install "$release_version" "$reviewed_commit" &&
  omarchy restart shell
```

The helper verifies the fetched commit and manifest version. It fast-forwards clean Git installations and keeps a complete backup when replacing a copied installation. Credentials, pins, and widget settings live outside the replaced directory.

For an older copy, use the [pinned checkout steps](#2-check-out-the-reviewed-commit) and run `./scripts/setup.sh` from that checkout. For an older Git installation already using the current plugin ID, fetch the full reviewed SHA from the plugin directory, verify `FETCH_HEAD^{commit}` matches that SHA, and run `git merge --ff-only --no-overwrite-ignore "$reviewed_commit"` before restarting the shell. Older plugin IDs use the migration above.
