# Install Micro-Pandora

Micro-Pandora is an Omarchy shell plugin. It uses **Pithos** for Pandora login
and playback, plus FFmpeg and ImageMagick from Omarchy's base install.

For a fresh installation, use [Copy install command](https://micro23.github.io/Micro-Pandora/#install) and paste it into an Omarchy terminal. Each click checks for the latest stable GitHub release and confirms the release’s exact commit. The command checks that commit and the manifest version before running setup and keeps the normal package prompts.

The Marketplace listing uses manual setup because Pithos is an AUR package. Marketplace verification applies to the exact commit shown on the listing. Use the steps below to install that snapshot or another specific release.

## 1. Omarchy

You need a working Omarchy desktop (Hyprland + `omarchy-shell`). Check:

```bash
omarchy plugin list
```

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

Review `scripts/setup.sh` and `helpers/setup-deps` in that checkout. When you are ready to install the checked-out version, run `./scripts/setup.sh`. It installs missing dependencies, copies and enables the plugin, and adds the app to the launcher.

## 3. Dependencies

For manual package installation:

```bash
omarchy pkg add ffmpeg imagemagick python-gobject libsecret
omarchy pkg aur add pithos
```

Pithos is only in the AUR, not the official Arch repos, so it installs with
`omarchy pkg aur add`. Both commands skip anything already installed.
Install `gnome-keyring` if the session has no existing Secret Service provider.

Confirm:

```bash
command -v pithos
command -v ffmpeg
```

Details: [dependencies.md](dependencies.md)

For a local development copy, `./scripts/install.sh` copies the manifest, active QML, and helpers from the checkout you are working in. It stops if the installed copy has edits, missing files, or an existing Git checkout. Copied installations use a same-filesystem exchange and keep the entire previous directory at the backup path printed by the installer.

## 4. Optional window rules

In `~/.config/hypr/hyprland.lua` you can park Pithos off-screen and float the
player:

```lua
o.window("^(io\\.github\\.Pithos|[Pp]ithos)$", {
  workspace = "special:pithos silent",
  no_initial_focus = true,
})

o.window({ title = "^Micro-Pandora$" }, {
  float = true,
  center = true,
})
```

Then:

```bash
hyprctl reload
```

## 5. Sign in

1. Click the music-note icon on the bar (opens Micro-Pandora).
2. Open **Settings** and enter the email and password for your Pandora account.
3. Choose **Save and connect**. Your password is stored in the desktop keyring on this machine.
4. **Show Pithos window** is available in Settings if you need Pithos’s native interface.

Next: [first-run.md](first-run.md)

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
