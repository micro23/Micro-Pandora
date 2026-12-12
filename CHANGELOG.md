# Changelog

## Unreleased

- Added a password-free connection check. The player distinguishes missing sign-in cookies, requests for extra verification and ambiguous access denials. It can request the public page headers when the initial check omits the cookie.
- Added experimental direct Pandora sign-in and native FFmpeg playback on stock Omarchy. Live service compatibility is unverified. The player opens no browser and uses Pithos only when explicitly selected.
- Publisher-configured OAuth builds display a pairing address and code for manual approval on another device.
- Added artwork and audio fallbacks, improved matching for timed lyrics in multiple languages, and fixed delayed volume feedback after muting.
- Native playback resumes a paused station without restarting the song. Press Play to retry after a stream failure. In-panel station search accepts words in any order and ignores accents.

## [0.13.0] - 2026-12-11

- All seven visualizers follow the playback stream with smooth attacks and releases. The selected scene stays visible as capture reconnects between songs.
- Prism splits one white beam into eight frequency ribbons. Bass reaches along the red end and treble along the violet end. Orbit’s tilted rings now render on older OpenGL drivers.
- Echo’s back rows carry the spectrum peaks from earlier beats. Nebula’s cloud folds brighten with the music while the stars hold their positions.
- Lyrics follow the playback clock and recording timestamps. Word-timed recordings highlight individual words, line-timed recordings keep phrases together, and timing can be adjusted per track in 50 ms steps.
- Press **S** to open or close the station sidebar. [Keyboard shortcuts](docs/keyboard.md) · [Visualizer gallery](docs/layout.md#screenshots)

## [0.12.1] - 2026-12-11

- Center the Play/Pause button horizontally in the mini player transport bar, matching the full player's symmetric button layout.

## [0.12.0] - 2026-12-11

- Completely redesign **Reactor** into clean dual harmonic waveforms, a center vocal resonance ribbon, restrained beat shock rings, and delicate treble glints that stay tranquil when quiet and swell naturally with the music.
- Add live vocal and synced-lyric reactivity across all seven visualizers (`lyricPulse`, `lyricPresence`, and midrange vocal focus) alongside unclipped spectral headroom across **Spectrum**, **Mirror**, **Orbit**, **Reactor**, **Echo**, **Nebula**, and **Prism**.
- Extract vivid, saturation-preserving visualizer swatches (`viz0`–`viz4`) from album artwork so deep reds, golds, and blues stay vibrant over backdrops without washing out UI text contrast, and fix hex-string gradient interpolation for **Orbit** and **Spectrum**.

## [0.11.1] - 2026-12-11

- Fix Spectrum, Mirror, Reactor, Echo, Nebula, and Prism shaders for strict GLSL 120 / NVIDIA drivers by removing implicit integer-to-float casts, bitwise `&`, and dynamic vector indexing.

## [0.11.0] - 2026-12-11

- Add **Nebula** (domain-warped cosmic aurora ribbons and stardust) and **Prism** (faceted Voronoi crystal caustics and volumetric dispersion rays) visualizers.
- Upgrade **Spectrum**, **Mirror**, **Orbit**, **Reactor**, and **Echo** to high-resolution GPU shaders with volumetric bloom, 3D perspective ridges, smooth frame-rate envelope tracking, and software scene-graph fallbacks.
- Replace the wide header visualizer strip with a compact single-pill dropdown menu showing the active mode and opening cleanly on click.
- Keep the play button, lyrics ticker, album hero, and visualizers strictly centered on the window whether the stations sidebar is open or collapsed.
- Preserve cached stations when deleting playlists while Pithos restarts to sync the updated station list.

## [0.10.0] - 2026-12-10

- Open Pandora’s website only for an explicit sign-in in an OAuth-enabled build. Play, Stop, station search, ratings and settings all stay in the player.
- Use the installed Pithos account or configured native OAuth player for saved web playback preferences. A desktop that needs a playback backend shows the requirements inside Micro-Pandora.
- Add Stop to the full and mini players. In native playback, Play after Stop starts the selected station again.
- The standard package requires native Pithos. Direct OAuth playback requires a publisher-configured sign-in service and Pandora-approved application credentials. [Playback requirements](docs/dependencies.md)

## [0.9.0] - 2026-12-10

- Switch playback sources in Settings. The player pauses the previous source it controls and clears its track, so the bar and visualizer follow the selected source.
- Keep station pins when updating or changing sources. In-panel edits are atomic and preserve other station changes saved at the same time. Existing Pithos pins stay in their original file.
- Include a native player for publisher-configured Pandora OAuth builds. After browser approval, it can play stations directly, apply feedback, and restore a listener’s session from the desktop keyring.
- Stock installations use Pandora web or an existing Pithos installation. Native sign-in requires approved application credentials and a deployed publisher service. [Playback sources](https://github.com/micro23/Micro-Pandora/blob/v0.9.0/docs/first-run.md) · [Native sign-in](https://github.com/micro23/Micro-Pandora/blob/v0.9.0/docs/native-sign-in.md)

## 0.8.0

- Fresh installations can play Pandora in a dedicated Chrome or Chromium window using the listener’s Pandora account. The plugin can be enabled with the standard Omarchy install command on a stock desktop.
- Show the web player’s available media information and controls in the bar and full player. Use Pandora’s window for its station library and ratings.
- Keep the Pithos integration for existing listeners, including in-panel station search, pins and playlist management.
- Check for base desktop tools during project setup and avoid installing packages or starting keyring services.

## [0.7.27] - 2026-12-09

- Reduce visualizer CPU use and the amount of audio data passed between processes. Spectrum levels and all five visualizer modes stay the same.
- Speed up large album-cover backdrops while keeping the displayed dimensions and palette.
- Clarify the Pithos requirement and the difference between the project’s pinned install command and Marketplace setup.

## [0.7.26] - 2026-12-09

- Feed all five visualizers from FFmpeg on the Omarchy playback monitor. The separate Cava package is no longer required.
- Generate album palettes and blurred backgrounds with Omarchy’s ImageMagick. Cover processing accepts local raster images and uses bounded decoding. The separate Pillow package is no longer required.
- Make the project’s Copy Install button resolve the latest stable GitHub release and verify its exact commit.
- Keep the active player source, feature overview, and full screenshot guide easy to find.

## [0.7.25] - 2026-12-09

- Keep release checks in Settings and require an explicit commit SHA for installation or updates.
- Exchange copied plugin directories atomically and preserve the complete previous copy.
- Limit playlist deletion time, protect QuickMix in the backend, and report only confirmed removals as successful.

## [0.7.24] - 2026-12-09

- Refresh the README, gallery, and Marketplace preview with current visualizers, station menus, lyrics, and both player themes.
- Link to GitHub Issues from the gallery and keep the maintainer’s contact address in the README.

## [0.7.23] - 2026-12-09

- Add a saved **Player theme** preference. Choose **Omarchy theme** to follow the desktop palette live in the full and mini players, or **Album cover** to use the current artwork's colors.
- Fix **Add station** by loading Pithos's station list before creating the station.

## [0.7.22] - 2026-12-04

- Rebuild Orbit around a luminous gyroscope with album colored comet trails, a floating ring deck, dancing spectrum pillars, and overlapping bass waves. It stays centered with the station sidebar open and renders through a single GPU shader.
- Give Reactor independent midrange and treble response, with stronger filament motion and brighter sparks on quick high-frequency hits.

## [0.7.21] - 2026-12-04

- Enhance Echo with a live row of lights, beat transients preserved in its trail, and perspective guides tinted by the album palette.
- Replace Prism with Reactor, a GPU effect with luminous filaments and outward bursts driven by bass. Move Mirror and Orbit off Canvas.
- Smooth consecutive rapid lyric cues, improve estimates for dense verses, and prefer word timestamps when they match the recording.
- Recover audio capture after transient errors and retry temporary lyric lookup failures. Match lyrics and saved timing to the recording.
- Skip station lists and unchanged artwork on routine playback polls. Refresh stations on demand and less frequently in the background.

## [0.7.20] - 2026-12-04

- Replace Aurora and Pulse with Prism, a faceted sculpture, and Echo, a perspective view of recent audio. Both render with Qt Quick items and use the album palette. Move Off to the end of the picker while preserving saved settings.
- Glide into the next lyric on the playback clock so each new word reaches the play button at its cue.

## [0.7.19] - 2026-12-04

- **Preserve saved visualizer settings**: Keep Off at its existing mode index so upgrades retain users' previous preference while adding Aurora and Pulse.

## [0.7.18] - 2026-12-04

- **Centered and expanded visualizers**: Anchor every visualizer to the full player transport so the open stations sidebar cannot shift its center. Add Aurora ribbons and Pulse rings, with album/theme palette colors, eased shared audio levels, and bounded canvas rendering.

## [0.7.17] - 2026-12-04

- **Centered active-word glide**: Keep the live word centered on the play control and ease the complete lyric strip left at each cue, leaving upcoming words visible. This removes the mid-word drift from the active highlight while retaining smooth transitions.

## [0.7.16] - 2026-12-04

- **Steadier lyrics and full-line theme**: Smooth clock corrections by adjusting playback rate instead of jumping lyric time, update the ticker from one frame clock, pixel-center the play cue, and tint past and upcoming words with the album palette around a brighter active-word capsule and accent rail.

## [0.7.15] - 2026-12-04

- **Smooth lyric ticker motion**: Interpolate the lyric tape between word timestamps on the playback clock, letting upcoming words glide through the play-button cue instead of snapping the row at each word.

## [0.7.14] - 2026-12-04

- **Exact play-button lyric alignment and bigger lookahead**: Position the live word from the play control's real coordinates, retry alignment if Qt is still creating its delegate, and preload more upcoming words so lyrics stay continuous across the viewport.

## [0.7.13] - 2026-12-04

- **Centered, uninterrupted lyrics**: Use a virtualized word list so lyrics stay in place as they scroll off the left edge, center each live word over the play control with a smooth cue transition, and strengthen the accent capsule and text spacing.

## [0.7.12] - 2026-12-04

- **Play-button lyric alignment**: Center the active lyric crossing point on the full-player play control. Advance lyric time by 0.20 seconds (up from 0.10) to reduce the small perceived playback lag while retaining per-track sync nudges.

## [0.7.11] - 2026-12-04

- **Continuous right-to-left lyrics ticker**: Show upcoming words across line boundaries, move the bounded text window in larger chunks, interpolate the whole tape between word timestamps, and add a themed active-word glow marker. The ticker moves continuously with playback instead of re-centering the row at each word.

## [0.7.10] - 2026-12-04

- **Live word cue restored**: Keep the full current lyric line visible and underline/color the active word using explicit LRCLIB timing when present or the existing estimated word timing otherwise. The phrase remains fixed in place as the active cue advances.

## [0.7.9] - 2026-12-04

- **Repository-wide Qt 6.12 compatibility**: Qualify the legacy `qml-0.7.5/NameBackdrop.qml` palette reference so Marketplace scans across archived versioned QML trees no longer report a bare `Color` reference. Runtime entry points continue to use the stable lyric rendering introduced in 0.7.8.

## [0.7.8] - 2026-12-04

- **Stable, readable synced lyrics**: Keep the current lyric line centered instead of sliding a word ticker on every syllable, and wrap long lines cleanly. Remove edge fades and dimming so the full line stays readable. Enforce monotonic lyric timestamps to prevent duplicate or out-of-order LRC entries from moving the active cue backward. Highlight individual words only when the source supplies word-level timestamps; otherwise keep the accurately timed lyric line stable rather than presenting estimated word timing as exact.

## [0.7.7] - 2026-12-04

- **Bounded synced lyrics**: Limit LRCLIB input length, rows, repeated timestamps, inline word tags, and per-word text. Cap generated lyric words and render only a moving 31-word window around the active word.


## [0.7.6] - 2026-12-04

- **Omarchy 4.5 / 4.6+ compatibility**: Qualify the Qt 6.12 palette reference with `Commons.Color` and close the bar popup when Omarchy reports that the bar is covered by a fullscreen window.
- **Marketplace installation docs**: Document the copyable Omarchy plugin command and the follow-up setup helper for dependencies and launcher registration.
- **Dependency metadata**: Declare PyGObject in the plugin manifest.


## [0.7.5] - 2026-12-02

- **Smarter LRCLIB Lyric Matching & Scoring**: Normalized curly quotes/dashes and stripped additional remaster/anniversary/edition tags before fallback lookup; ranked candidates by studio album/title match, strict duration tolerance, line density, and enhanced `<mm:ss.xx>` ELRC word timing while penalizing karaoke, live, instrumental, remix, tribute, sped-up, and cover variants; preserved `&`/comma band names in full-text fallback.
- **Tighter Lyric Sync & Musical Phrasing**: Tightened MPRIS playback position polling to `100ms`, blended moderate clock drift (`0.12s`–`0.65s`) smoothly instead of letting drift linger, added a `0.10s` lead, weighted word durations by syllable count, punctuation pauses, function words, and final-note holds, and inserted `♪` instrumental rest markers across `>= 3.0s` inter-line gaps.
- **Per-Track Sync Nudge & Shortcuts**: Added persisted per-track lyric sync offsets (`-5.0s` to `+5.0s`), an on-hover/on-nudge `- / +0.00s / +` control pill on `LyricsStage`, and `[` / `]` / `\` keyboard shortcuts (documented in the shortcuts help modal).

## [0.7.4] - 2026-12-02

- **Search & Add Pandora Stations**: Search Pandora's catalog for artists, songs, and genre stations directly inside Micro-Pandora (`+` in the sidebar, header, or the **Add station** tab in Stations) and create and play new stations in one click.
- **Header Pill Layout Fix**: Fixed `lyricsTogglePill` and `headerActionsPill` overlapping with neighboring controls when expanding or collapsing the stations sidebar or resizing the window.
- **LRCLIB Privacy Gating & Disclosure**: Strictly gate LRCLIB lyrics lookups on `lyricsOn` and `lyricsPanelVisible`, cancel in-flight lookups immediately when disabled or closed, add a **Synced lyrics** control in Settings, and document track metadata transmission in the README, tooltip, and Settings.
- **Lyrics Sync & Visual Redesign**: Fixed LRC multi-timestamp, `[offset:]`, inline `<mm:ss.xx>` word tag, and unsorted line parsing; improved `helpers/lyrics` matching for multi-artist credits and versioned titles; and redesigned `LyricsStage` with an active-word highlight pill, line-break dots, smooth edge fades, binary-search lookup, and clock resync.
- **UI, Visualizer & Caching Polish**: Added `protectedCenterX` visualizer centering, unified frosted header pills, `PlayerSettings` theming/wrapping fixes, `BarWidget` mini-player keyboard navigation, atomic pin writes, and disk caching for album palettes.
- Setup and updates preserve existing OmaPandora installations and the shared Quickshell cache. Config Sync recovery keeps a backup of the previous Micro-Pandora copy.

## [0.7.3] - 2026-11-23

- **Perfect Lyrics Centering**: The active singing words are centered precisely to the full window and album artwork (accounting for sidebar offset), fixing the issue where lyrics appeared off-center to the right.
- **Robust Lyrics Matching & State**:
  - Lyrics now update immediately on every song change, clearing old lyrics and cancelling stale background requests so songs never keep previous lyrics.
  - Added smart title cleaning in lyrics search (removes features, live tags, remasters, and explicit markers) so tracks that failed exact lookup find their lyrics.
  - Gracefully handles instrumental and unlisted songs without getting stuck or repeatedly re-querying.
- **Clean Installation & Cache Invalidation**:
  - Setup and in-app updates now automatically purge Quickshell's compiled QML bytecode cache (`~/.cache/quickshell/qmlcache`), preventing machines from loading stale cached versions.
  - Automatically cleans up legacy `io.github.dankestrick.omapandora` installations to prevent plugin and MPRIS conflicts.
  - Added `--clean` option to installer and safe automatic recovery in setup scripts.

## [0.7.2] - 2026-11-23

- Show synced lyrics automatically in the full player when a track has a match. Use **L** or **♪ Lyrics** to change the preference.
- Start lyrics lookup when the full player has track metadata, even while playback status is still catching up. Distinguish a missing match from a failed lookup.
- Load the updated QML from a version-specific path so Omarchy picks up the new player.
- Recover Config Sync copies with missing install records and keep the previous plugin files in a backup.

## [0.7.1] - 2026-11-23

### Added
- **Live Synced Lyrics**: Added synced lyrics screenshot and documentation for real-time scrolling lyrics (`L` toggle).
- **Centered Player Controls**: Play/pause and transport controls are anchored directly in the center of the player window (`anchors.centerIn: parent`).
- **Sidebar Centering Lock**: The Now Playing hero (album art and track metadata) stays centered in the full window when the stations sidebar opens or closes.
- **Matched Thumbs Down Icon**: Switched thumbs down to outline icon (`󰔒`) matching unselected thumbs up styling (`󰔔`).
- **Sleepy Note Tired Icon**: Updated "Tired of this song" button to a sleepy music note icon (`󰎆`).
- **Mini Player Refinements**: Centered title, artist, album, and live playback indicator in a rounded station pill badge; removed redundant top-right thumbs up button.
- **Dynamic Space Reclamation**: Full vertical space is reclaimed by the visualizer when lyrics are hidden (`parent.height * 0.48`), with tighter padding when lyrics are active.
- **Explicit Tag Stripping**: Track and album titles automatically strip `(Explicit)` and `(Explicit Version)` tags to conserve space.
- **Keyboard Shortcut**: Pin/unpin station key set to `P` on the keyboard (`Qt.Key_P`), reflected in documentation and cheat sheets.


## v0.6.5

- Show full song titles in the main player. Long titles wrap and can be scrolled when the player is compact.
- Place synced lyrics directly below the visualizer. The active word highlights in place as the row scrolls horizontally.

## v0.6.3

- Synced lyrics in the full player: tap the **♪ Lyrics** pill in the header to turn them on. When the song has timed lyrics on lrclib.net, words slide along the top of the stage and the current word drops big into the middle, then floats back up when the next one comes. The visualizer stays but gives the lyrics room. Lyrics are only fetched while the full player is open.

## v0.6.2

- Add a Playlist Manager to Settings: browse all Pandora stations with a search box, check the ones you want gone, and delete them in one step. QuickMix is locked and cannot be removed. The list refreshes automatically after deletion.
- Fix Pithos Preferences and Stations dialogs being hidden by the Hyprland window rule. They now float on the active workspace instead of being sent to a special workspace.

## v0.6.1

- Register the launcher only during setup or on request in Settings. Keep customized launcher entries and migrate the original stock entry during registration.

## v0.6.0

- Turn the visualizer off from the header or when cycling with V. Off gives the album artwork more space while music keeps playing.
- Give Orbit bass-driven ripples, tilting inner rings, counter-rotating satellites, and treble sparks.
- Check for stable releases in Settings, get a desktop notification when one is available, and install it when you choose.

## v0.5.10

- Give Micro-Pandora its own Omarchy plugin ID for marketplace installation. The upgrade guide covers existing bar widgets, shortcuts, and synced installs.

## v0.5.9

- Lighten the full-player backdrop blur so contours in the album artwork read more clearly.

## v0.5.8

- Restore the full-window, softened album backdrop. Keep it visible until the next cover is ready.

## v0.5.7

- Fit the whole original cover into the full-player backdrop and hold it in place until the next cover is ready.

## v0.5.6

- Let the full-player album silhouette show through by fading the stage color wash away when the cover loads.

## v0.5.5

- Rank album hues by their visible area so the dominant color leads the stage and main controls.
- Give playback, stations, progress, volume and artwork their own accent colors. Draw the full five-color palette in Spectrum, Mirror and Orbit.

## v0.5.4

- Keep the backdrop at its intended opacity when switching from the original cover to the high-resolution blur.

## v0.5.3

- Keep the album silhouette visible when Omarchy still holds an older service in memory. Use the original cover until the high-resolution blur is available.

## v0.5.2

- Soften the full-player album silhouette with lower opacity and a high-resolution blur made from the original cover.
- Draw from up to seven album swatches for surfaces, text, stations, playback, volume, and visualizer accents. Limited-color covers keep their own shades.
- Keep the outgoing cover behind the incoming one throughout the fade.
- Center Orbit on a level ring and balance bass peaks and moving arcs across both sides.

## v0.5.1

- Restore the current album cover as a soft, full-window silhouette behind the player, with smooth cover changes and readable controls in all three visualizers.
- Keep the selected station and visualizer labels legible over different album palettes.

## v0.5.0

- Rebuild the full and mini players around album-tinted surfaces, larger artwork, and a unified transport. Crossfade covers once the next image is ready.
- Redesign Spectrum and Mirror with sharper peaks, brighter ribbons, and more visible reflections.
- Make Orbit rotate and lift on bass hits, with counter-rotating sweeps and expanding pulses.
- Add a sliding visualizer picker, album lighting, track transitions, and a labeled Stations control.
- Remember the station sidebar and selected visualizer across restarts.
- Hide and restore the station sidebar from the header or with Ctrl+B.
- Load the updated player and bar widget after an upgrade through versioned QML entry points.

## v0.4.0

- Add Pandora sign-in to Settings using Pithos’s desktop keyring format.
- Start Pithos on a hidden workspace and add a persistent show/hide control.
- Register a Micro-Pandora app launcher with a Settings action and add one-command dependency setup.
- Give Spectrum shaded peaks, Mirror a pair of animated ribbons, and Orbit a set of segmented rings that respond to playback.
- Carry the album palette through the mini player, artwork frame, station list, and playback controls. Keep the last cover visible until the next one is ready.

## v0.3.0

- Add Mirror and Orbit visualizers. Press V or click the visualizer name to cycle through views without interrupting playback.
- Follow Pithos’s audio output when it differs from the default or changes during a song.
- Fix station search and keyboard volume shortcuts, and add feedback for playback and visualizer errors.
- Switch between the mini and full player from either view. Give the mini player the same typography and album accents.

## v0.2.0

- Rename the player to Micro-Pandora. Keep the plugin ID, pins, and IPC targets compatible with existing installs.
- Theme both players from the current cover, with readable cover-derived text and accents, a blurred cover backdrop, and gradient artwork frames.
- Center the larger artwork and track details over a shaded spectrum that rises around the cover.
- Restyle the station sidebar, active station indicator, and playback deck with the album palette.
- Prefer packaged Cava on Arch so a synced older user binary cannot shadow it.

## 0.1.2

- New look: a faint OMAPANDORA, in the font of the Omarchy logo, repeats
  in diagonal rows behind the full player and the mini player. It uses the
  theme's accent color, so it changes with the theme.
- Fixed: the full player could get stuck open but treated as closed (no big
  album art, flat visualizer, Esc not closing, the bar icon opening the mini
  player on top). Moving the window to another monitor briefly hides it, and
  that hide was taken as a close. The window now moves only when it is on the
  wrong monitor, and a hide during the move no longer closes the player.
- `scripts/install.sh` only replaces a plugin folder it created itself. It no
  longer writes into or deletes files from an `omarchy plugin add` checkout or
  any other folder at the plugin path.
- `scripts/install.sh` also stops if its own folder has a file it did not
  install or a file changed since, so nothing you added there is deleted. It
  records each installed file's SHA-256 in `.omapandora-dev-install` and removes
  only those files from the old copy.
- Pinned stations: if `omapandora-pins.json` exists but can't be read, pinning
  is paused and the player says so, instead of replacing the file.
- `docs/uninstall.md` removes the plugin with `omarchy plugin remove` instead
  of `rm -rf`.
- Pins are saved by the helper as a private (0600) file, and it also refuses
  to replace a pins file it can't read.
- Album art loads only from Pithos's local cache (`file://`), with a size
  limit on every image; the shell never fetches art over the network.
- Pithos is started from `/usr/bin/pithos` instead of the first `pithos` on
  `$PATH`.
- Fixed: opening the player twice while Pithos was still starting could
  record the PID of a second copy that exits at once, so X only paused the
  Pithos OmaPandora had started. The helper no longer starts a second copy
  and records a PID only if that process keeps running.
- `cava-run` gives `pactl` a 3-second time limit, and pipes cava its config
  instead of writing a temp file, so a shell restart can't leave one behind.
- Docs: the command to quit Pithos uses its real bus name,
  `org.mpris.MediaPlayer2.io.github.Pithos`.
- `scripts/uninstall.sh` runs `omarchy plugin remove` once and shows its errors.

## 0.1.1

- The full player opens on the monitor your mouse is on, not always workspace 3.
- Scrolling on the bar icon skips to the next song while the mini player is open.
- README: bar clicks, bar settings, keybind commands, and troubleshooting.

## 0.1.0

- First public layout: `qml/`, `helpers/`, `docs/`, `scripts/`.
- Bar widget, mini player, full player, Pithos backend, cava visualizer.
