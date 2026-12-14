# Contributing to Micro-Pandora

Start with [manifest.json](manifest.json). It declares the three entry points in [qml-1.1.1](qml-1.1.1/) and the settings exposed in the Omarchy bar editor.

- [helpers](helpers/) contains the Pandora client, session handling, audio playback and analysis, artwork, lyrics, launcher, and release checks.
- [mini](mini/) shares playback controls between the service and replacement bars. Keep its path stable when versioning the QML directory.
- [tests](tests/) contains offline Python tests and offscreen Quickshell flows for the full player, mini player, sign-in, and upgrades.
- [docs](docs/README.md) contains the user guides and the GitHub Pages gallery. [preview.webp](preview.webp) is the Marketplace image.

## Test a change

From the project root on Omarchy, run the suite with a working session bus.

```bash
./scripts/test.sh
```

The suite validates the manifest and text rendering, runs the Python tests, and installs an isolated checkout with the Omarchy CLI. A temporary home, simulated shell IPC, test account responses, and synthetic audio keep it separate from your own player. The upgrade case sets an obsolete playback preference and checks that the old player is never invoked.

Check the bar, compact and full layouts, station selection, feedback, skip handling, mute, lyrics, and visualizers. Report live listening separately from fixture tests. Keep credentials, tokens, and private listening history out of fixtures and screenshots. Maintain the standard Omarchy install path and the empty dependency list.

## Publish a release

Update the manifest, its versioned QML paths, the screenshot gallery, and [changelog](CHANGELOG.md). Push the release to `main` with the exact subject `Release vMAJOR.MINOR.PATCH`. The release workflow checks the manifest and publishes the matching changelog entry at that commit.

Confirm the release, the Pages install command, and the hosted byte comparisons for the release commit. Include the exact SHA and workflow link in the [Marketplace verification request](https://github.com/omacom/omarchy-plugin-marketplace/blob/main/SUBMISSION.md).

## Update visualizer shaders

For visualizer shader changes, regenerate the matching `.frag.qsb`
from its `.frag` source. Run this in the active QML directory.

```bash
for shader in spectrum mirror orbit echo nebula; do
  qsb --qt6 --qsbversion 64 -o "$shader.frag.qsb" "$shader.frag"
done
```

Commit both the source and the baked shader so installation requires no compiler.

Run `./scripts/check-shaders.sh` to rebuild all fragment shaders in a temporary directory. It prints SHA-256 digests for the sources, shipped files and fresh builds, then compares each pair byte for byte. The current bundles reproduce with Arch `qt6-shadertools 6.12.1-1`. The **Verify bundled visualizers** workflow records the tested commit and tool version. The compiler is a development tool only.
