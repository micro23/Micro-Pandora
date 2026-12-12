# Contributing

## Source layout

| Path | Contents |
| --- | --- |
| [manifest.json](manifest.json) | Plugin ID, bar settings, and the active QML entry points. Keep it at the repository root. |
| [qml-0.13.0/](qml-0.13.0/) | Active Quickshell bar widget, full player, and playback service. Follow the manifest when the path changes. |
| [helpers/](helpers/) | Playback, lyrics, visualizer, dependency, and update helpers, plus launcher assets. |
| [scripts/](scripts/) | Setup, local install and removal, validation, and tests. |
| [tests/](tests/) | Python helper tests and offscreen Quickshell flows for the dedicated Pandora window, optional Pithos playback, native OAuth sign-in, and setup on a desktop without a player. |
| [publisher/](publisher/README.md) | Publisher-operated native OAuth service and deployment instructions. Listeners only install the desktop plugin. |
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

Test with an existing Pithos installation, a clean profile with no playback backend, and a publisher-configured OAuth fixture. Check that starting the plugin never launches a browser. Exercise Open Pandora in the standard build and explicit OAuth sign-in in the configured build. Use the player controls to select a station, rate a track, pause and resume with the browser closed.

Check both the full-size and compact layout and use the mini and full player on a running Omarchy shell before publishing a release.

## Publish a release

Update the manifest version, the active QML directory and its entry points, and the changelog. Merge the release into `main` with a commit subject of exactly `Release vMAJOR.MINOR.PATCH`, for example `Release v0.9.0`. The release workflow publishes the tag and GitHub release at that merged commit and takes its notes from the matching changelog entry. The project’s Copy install button resolves that release to its exact commit. Submit the same commit for review to update the Marketplace listing.

## Update visualizer shaders

For visualizer shader changes, regenerate the matching `.frag.qsb`
from its `.frag` source in the active QML directory:

```bash
for shader in spectrum mirror orbit reactor echo nebula; do
  qsb --qt6 --qsbversion 64 -o "$shader.frag.qsb" "$shader.frag"
done
```

Commit both the source and the baked shader so installation requires no compiler.

Run `./scripts/check-shaders.sh` to rebuild all fragment shaders in a temporary directory. It prints SHA-256 digests for the sources, shipped files and fresh builds, then compares each pair byte for byte. The current bundles reproduce with Arch `qt6-shadertools 6.12.1-1`. The **Verify bundled visualizers** workflow records the tested commit and tool version. The compiler is a development tool only.
