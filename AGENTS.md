# Platform implementation guidance

## Release continuity

- Keep setup reproducible on each development Mac. Sync source, pinned dependencies and build instructions through GitHub. Keep signing material outside Git and use a secure private transfer to provision a new Mac.
- Run `python3 portable/signing_check.py` early on each release machine. Verify final Mac and TV signatures against the pinned release identities. Never publish a development signature as an update. See [release setup](portable/README.md#release-setup-on-another-mac).

## Apple platforms

- For macOS and iPhone work, prefer Apple-native APIs and frameworks wherever they fit the feature. Use native APIs for platform integration, media, performance-sensitive work, and system UI behavior when they provide a good fit.
- Keep existing cross-platform architecture where it serves the project, and bridge to native Apple APIs for platform-specific capabilities instead of reimplementing those capabilities in a less-native layer.
- Check current Apple platform APIs and deployment-target availability before choosing an implementation.
