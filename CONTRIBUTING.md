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

### Check station startup and rendering

Use the pinned [portable dependencies](portable/requirements.txt). Run from a disposable checkout because staging replaces `build/app`. Set `MICRO_PANDORA_TEST_COVER` to an absolute path to a real square album cover on the test machine. The restart test otherwise uses a tiny fixture that cannot establish visual quality.

```sh
export MICRO_PANDORA_TEST_COVER
test -r "${MICRO_PANDORA_TEST_COVER:?Choose a real square album cover}" || exit 1
python3 -m unittest discover -s tests -p 'test_station*.py'
python3 -m unittest discover -s tests -p 'test_full_label.py'
python3 -m unittest discover -s tests -p 'test_starling.py'
python3 -m unittest discover -s tests -p 'test_visualizer_quality.py'
./scripts/check-shaders.sh
python3 portable/check_station_art_restart.py
python3 portable/stage.py
```

Measure time to the first **selectable** station. Compare fresh and returning sessions separately. In a test account, hold the station response open and select a saved card. Confirm one play request goes through before the refresh completes. Then check sign-out, a different account, corrupt cache and an edit during refresh. A first sync and streaming require a connection. Separate OS and secure-store startup from network time. Record hardware, renderer and whether the test used a fixture or a device.

After staging, run each of `python3 portable/check.py --restore`, `--cards`, `--transport-controls` and `--visualizers` as a separate invocation. Exercise the native renderer as well as the offscreen tests. Run the [TV tests](portable/tv/README.md#tests) for the Java and Python paths. A desktop render cannot verify TV performance. Use [PrismBench](portable/tv/README.md#prism-render-performance) and check a real remote on the target device when available.

To run the [TV Activity tests](portable/tv/README.md#android-activity-tests) on GitHub, open **Actions → Player regression → Run workflow** and enable the Android Activity option. This uses the unsigned build with simulated Android versions and does not publish a release.

### Check desktop sign-out and personal music

The desktop `--restore` and `--live-radio` checks delay sign-out and deliver an old library snapshot. The player must clear the station list, history, search results and track details as soon as it accepts sign-out. Sign-in becomes available when the previous session finishes closing.

After staging in a disposable checkout, run these checks with local fixtures.

```sh
python3 portable/check_music_races.py
python3 portable/check_music_sources.py
python3 portable/check_progressive_audio.py
```

Select a different song while a folder is still opening, then repeat the selection. Only the latest choice should start. Check Pause, Resume, Stop and the end of a queue. A canceled scan should stop reading files. A truncated playlist must leave the existing queue intact. The progressive audio test requires FFmpeg and exercises interrupted playback, decoder errors and recovery from the last played position.

### Check live radio

After staging in the disposable checkout, run these offline checks.

```sh
python3 -m unittest discover -s tests -p 'test_*radio*.py'
python3 portable/check.py --live-radio
python3 portable/check.py --artwork-shutdown
python3 portable/check_radio_audio.py
python3 portable/check_progressive_audio.py
python3 portable/check_window.py
python3 portable/check_music_sources.py
```

The decoder check uses FFmpeg to make short synthetic HLS and MP3 fixtures and serves them only on loopback. The player is muted. Set `MICRO_PANDORA_TEST_LOGO` to a local square raster image to check logo rendering. WRRV deliberately uses the fallback in this test. Also check remote focus, pause and reconnect with the [TV tests](portable/tv/README.md#tests). Keep real listening results separate from these fixtures.

## Publish a release

1. Update the affected versions, [changelog](CHANGELOG.md) and install notes. Verify that the manifest points at the intended QML directory. Keep unrelated platform versions unchanged. Freeze the release commit and verify its tag. On a desktop manifest change, a commit titled `Release vX.Y.Z` now stages a draft with changelog notes. It cannot mark an empty release Latest.
2. For desktop, dispatch [native desktop packages](.github/workflows/native-desktop.yml) at the exact desktop tag and check the run SHA. Prepare the Apple silicon archive from the same revision. Follow the [signing checks](portable/README.md#release-setup-on-another-mac), verify the app and helper, test secure sign-in, notarize and staple. Verify the extracted final archive again.
3. Stage the macOS ZIP, Windows x64 EXE and ZIP, Linux x64 archive, Omarchy plugin, source and checksums in a draft. Compare packaged assets against staged output. Compare uploaded sizes and SHA-256 digests to local files. Attach `SHA256SUMS`, `SHA256SUMS-macOS` and `SHA256SUMS-Linux-Omarchy`. Follow the [signed desktop mirror checklist](docs/desktop-mirror.md#checklist-for-each-desktop-release) to sign and publish the same files and Omarchy history. Run [Stage and publish desktop releases](.github/workflows/release.yml) manually on main with the exact desktop tag. It verifies the tagged main commit, increasing version, draft assets and checksums before marking it Latest. Recheck both hosts and verify updates with each host unavailable in turn.
4. [TV distribution](portable/tv/README.md) uses its own tag and `--latest=false`. Check package ID, increasing version code, ABI and signer against the previous APK. Verify the universal and two ARM downloads, both [TV update-feed entries](portable/tv/README.md#internet-facing-tv-update-mirror) and the retained rollback copy. Check the target device identity before any authorized in-place update. Report installed version and actual playback separately.

For Marketplace updates, include the exact SHA and workflow link in the [verification request](https://github.com/omacom/omarchy-plugin-marketplace/blob/main/SUBMISSION.md).

## Update visualizer shaders

In the active QML directory, regenerate changed fragment **and vertex** bundles with the pinned Qt tools. To rebuild all bundles, run the following in Bash.

```bash
compiler=$(command -v qsb || command -v pyside6-qsb || echo /usr/lib/qt6/bin/qsb)
for source in *.frag *.vert; do
  "$compiler" --qt6 --qsbversion 64 -o "$source.qsb" "$source" || exit 1
done
```

Commit the corresponding source and baked bundles together. Run `./scripts/check-shaders.sh` at the repository root to compare every pair byte for byte, including Orbit vertex shaders and Prism. The compiler is a development tool only. The **Verify bundled visualizers** workflow records the tested commit and tool version.

## Check listening tools

After staging, run `python3 portable/check.py --cards --listening` with the offline fixtures. Open Preferences and choose Listening tools. Verify the timer immediately shows the requested duration and that replacing or canceling a timer prevents a late expiry from pausing another track. Confirm that switching listeners closes the panel and clears the in-memory list of recent songs. A history entry opens its station. It cannot request an on-demand replay.

The station organizer resolves saved IDs against the active library. Keep missing IDs during a partial refresh. Up and down controls must stay within the same pinned or unpinned group. A typed region filters the bundled directory and must never request device location. The optional local schedule uses light mode from 07:00 to 19:00. Choosing a manual theme overrides the schedule.

Run `python3 portable/check.py --visualizers` separately. Exercise the whole shuffle, two favorites and a single favorite. Changing intensity must preserve silence. Keep inactive renderers idle and test each motion setting. The software renderer can check changing pixels. Use a device trace for frame pacing and battery measurements.

Install the pinned desktop dependencies from `portable/requirements.txt`, including TinyTag. Run `python3 portable/check_music_sources.py` with Qt Multimedia available. From Music queue, open All local files and search by artist or album before playing the track. Tag scanning runs on demand and limits each file to 1 MiB of requested tag data. Unreadable or unsupported tags fall back to filenames. A blocked scan must allow Pause. Late scan results and stale queue IDs must never start another source. The desktop queue lists song names, relative folders and available tags. Keep absolute paths and playlist URLs out of QML queue rows. On leaving Personal Library, verify that the prior queue is gone.

In **Listening tools → Stations**, scroll away from the station you are playing and choose **Show current station**. Confirm the row comes into view, gets keyboard focus and keeps the same track. Try this inside a collection that omits the current station. The organizer should return to All stations without changing membership.

Open **Preferences & diagnostics** during a delayed response. Check first-byte time and downloaded bytes against the fixture. A known response length shows a percentage. An unknown length shows KiB. The cache readout reports validated files and hits during the last station library lookup. A busy cache must never delay the interface. Sign out and check that the previous listener’s activity is cleared.

The Linux integration job uses the system Python interpreter with GIO, FFmpeg, GNU coreutils and OpenSSL. It runs the detached player, media keys and update rollback cases separately and fails on a skip. Keep the normal Python discovery run for the remaining tests.

### Check listening views without a device

After staging, run `python3 portable/check.py --first-sign-in` with the offline fixture. Check empty-field focus, whitespace in credentials, opting out of saved login and retry after a failed attempt. Run `python3 portable/check.py --live-radio` for offline browsing, reset, station actions and live pause and resume. These tests use synthetic credentials and media.

During a visualizer switch, Starling and Echo must stop sampling as soon as they lose selection. Their final frame can fade for 300 ms. Hidden scenes must unload immediately. Run `python3 -m unittest discover -s tests -p 'test_visualizer_quality.py'` with the portable Qt environment for interrupted transitions and the software render budget.

Run `python3 portable/check_readability.py` with the portable Qt environment. It opens the real lyrics and minimal player views against synthetic data, switches between light and dark themes and replaces the title with a long unbroken name. It checks control placement from 320 × 568 to 1280 × 800. Pass an optional output directory to capture the narrow layouts. Repeat with `QT_FONT_DPI=132` for high-density rendering. Check system text scaling and screen readers separately on the target OS.

Run `python3 -m unittest discover -s tests -p 'test_station_view.py'` to check selection after scrolling a 1,000-row grid and clearing it on sign-out. The rotating-cover case uses the local artwork fixture described above.
