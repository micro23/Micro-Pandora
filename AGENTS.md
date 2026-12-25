# Platform implementation guidance

## Before changing the player

Use the public `micro23/Micro-Pandora` main branch for macOS, Windows, Linux, Omarchy, Fire TV and Android TV. Check the remote, branch and dirty files before editing. Fetch the target branch and compare it with the latest release. The phone app has separate source history. Port shared fixes deliberately and test each implementation.

- Restore sign-in first. A returning listener with a matching saved library must be able to choose a station while the live refresh is still blocked. Show the first 50 results of a large new library promptly. Never expose another account's rows, let a late response undo an edit, or start playback from cached credentials alone.
- Saved station artwork should survive a restart and refreshed public artwork links. Keep cover loading asynchronous. Test search, list/grid switches and sign-out. Keep personal artwork, account details and cache files out of Git.
- Show the complete station, track, artist, album and lyric text. Test long credits at narrow and fullscreen sizes. Use wrapping, additional space or readable scrolling where needed. No ellipses or clipped endings.
- Keep Starling's hundreds of small, equal-sized European starlings. Bass drives waves through the flock, mids influence turns and treble changes wingbeats. Keep Prism's continuous spectral fan, glass and reflection readable on real dark, pale and monochrome album covers. Test all seven effects, Random, Off, pause and resume. Avoid background rendering by hidden effects.

Run the [player regression checks](CONTRIBUTING.md#check-station-startup-and-rendering) before shipping changes to these paths. Keep audio, effects and hidden UI off the station-list startup path. TV uses a separate renderer. Preserve its [Prism texture, live light meshes and shader fallback](portable/tv/README.md#prism-render-performance), remote focus and Back navigation.

## Release continuity

- Keep setup reproducible on each development Mac. Sync source, pinned dependencies and build instructions through GitHub. Keep signing material outside Git and use a secure private transfer to provision a new Mac.
- Run `python3 portable/signing_check.py` early on each release machine. Verify final Mac and TV signatures against the pinned release identities. Never publish a development signature as an update. See [release setup](portable/README.md#release-setup-on-another-mac).

## Apple platforms

- For macOS and iPhone work, prefer Apple-native APIs and frameworks wherever they fit the feature. Use native APIs for platform integration, media, performance-sensitive work, and system UI behavior when they provide a good fit.
- Keep existing cross-platform architecture where it serves the project, and bridge to native Apple APIs for platform-specific capabilities instead of reimplementing those capabilities in a less-native layer.
- Check current Apple platform APIs and deployment-target availability before choosing an implementation.
