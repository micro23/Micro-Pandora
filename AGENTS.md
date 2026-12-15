# Platform implementation guidance

## Apple platforms

- For macOS and iPhone work, prefer Apple-native APIs and frameworks wherever they fit the feature. Use native APIs for platform integration, media, performance-sensitive work, and system UI behavior when they provide a good fit.
- Keep existing cross-platform architecture where it serves the project, and bridge to native Apple APIs for platform-specific capabilities instead of reimplementing those capabilities in a less-native layer.
- Check current Apple platform APIs and deployment-target availability before choosing an implementation.
