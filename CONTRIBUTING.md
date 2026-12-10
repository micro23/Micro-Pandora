# Contributing

## Source layout

| Path | Contents |
| --- | --- |
| [manifest.json](manifest.json) | Plugin ID, bar settings, and the active QML entry points. Keep it at the repository root. |
| [qml-0.8.0/](qml-0.8.0/) | Active Quickshell bar widget, full player, and playback service. Follow the manifest when the path changes. |
| [helpers/](helpers/) | Playback, lyrics, visualizer, dependency, and update helpers, plus launcher assets. |
| [scripts/](scripts/) | Setup, local install and removal, validation, and tests. |
| [tests/](tests/) | Python helper tests and the offscreen QML smoke test. |
| [docs/](docs/README.md) | User guides and the screenshot gallery site. The root [preview.webp](preview.webp) is the Marketplace preview. |

The QML path changes when a release needs a fresh Quickshell cache. Carry the active directory forward with the manifest entry points and use [release tags](https://github.com/micro23/Micro-Pandora/tags) to find older sources.

## Develop and test

1. Edit in your clone of this repository.
2. Copy into the live plugin folder:

   ```bash
   ./scripts/install.sh
   ```

   Do not symlink. Omarchy rejects a plugin folder that is a symlink.
3. `omarchy restart shell` if the keepLoaded service looks stale.
4. Run `./scripts/test.sh` before you push. It checks the helper contracts and runs the QML smoke tests on an isolated D-Bus session.

Exercise a stock installation with the official Pandora web player and an existing Pithos setup. For the web player, check that unrelated browser sessions keep playing when you use Micro-Pandora controls. Sign in on Pandora’s site and never include account details or browser profile data in fixtures or screenshots.

Check both the full-size and compact layout and use the mini and full player on a running Omarchy shell before publishing a release.

Publish stable releases with a `vMAJOR.MINOR.PATCH` tag and the matching version in `manifest.json`. Set the GitHub release target to the full commit SHA (for example, `gh release create "$tag" --target "$commit" --notes-file notes.md`) or use an immutable GitHub release. The Copy Install button checks that the tag resolves to that exact commit and follows new stable releases without a site edit.

For Orbit and Reactor shader changes, regenerate the matching `.frag.qsb`
from its `.frag` source in the active QML directory:

```bash
qsb --qt6 --qsbversion 64 -o reactor.frag.qsb reactor.frag
qsb --qt6 --qsbversion 64 -o orbit.frag.qsb orbit.frag
```

Commit both the source and the baked shader so installation requires no compiler.
