# Player and screenshots

Micro-Pandora is a Quickshell plugin with three entry points declared in [manifest.json](../manifest.json).

| Kind | File | Role |
| --- | --- | --- |
| Service | `Service.qml` | Playback source, audio controls, lyrics, and saved preferences |
| Bar widget | `BarWidget.qml` | Music-note icon and mini player on the Omarchy bar |
| Panel | `Panel.qml` | Full player, station browser, and settings |

## Bar

- Default section: **left**
- Left-click the music note to open the mini player.
- Right-click for the full player or middle-click to play and pause.

## Floating window

Hyprland can float and center a window titled `Micro-Pandora`.

The header holds the sidebar toggle, visualizer picker, lyrics switch, mini player button, and shortcuts.

### Stations and settings

In web mode, use the dedicated Pandora window to search, create and switch stations or leave feedback. The in-panel station browser is available with Pithos and in publisher-configured native builds. Pithos additionally supports playlist management. [Native account and availability](native-sign-in.md)

- **Search stations** opens the library filter. Choose **Add station** there to search the Pandora catalog.
- **My list** — pinned stations (Tab group 1)
- **Your stations** — remaining stations (Tab group 2)
- **Settings** includes the player theme, Pandora account, Pithos controls, playlist manager, lyrics, and app updates.

Press **Ctrl+B** or click the header’s sidebar icon to give the stage the full window width. Search and Settings move into the header while the sidebar is hidden.

### Main (right)

The stage centers the album cover, track details, and active station. Choose a visualizer mode in the header or press **V** to cycle through Spectrum, Mirror, Orbit, Reactor, Echo, and Off. The timed lyric ticker highlights the current cue above the play button. At shorter window sizes the artist and track move beside the cover.

### Footer

Use the large **Play/Pause** button in the full or mini player. **Stop** sits beside it, followed by **Skip**. In native mode, Pause keeps your place. Stop releases the audio and clears the current track. Press Play again to start the selected station with a fresh stream.

In web and Pithos mode, Stop silences playback and Play can resume the same track. For Chrome, Micro-Pandora keeps the dedicated media session paused so the Play button still works from either player. Controls dim when the source does not offer an action for the current track. Thumbs are available through Pithos and native playback. In web mode, use the Pandora window to rate a song.

## Theme

**Settings → Player theme** switches the full and mini players between **Album cover** and **Omarchy theme**. The choice persists across restarts.

- **Album cover** uses swatches from the current cover for the controls, stage, and visualizers. A softened copy of the artwork fills the full-player backdrop.
- **Omarchy theme** uses the desktop’s live foreground, background, and accent colors for the player and visualizers. The track cover remains visible as artwork.

## Screenshots

The [screenshot gallery](https://micro23.github.io/Micro-Pandora/) shows the web player, both player sizes, all visualizer modes and the Pithos menus. Track and station examples use fictional data.

### Web player on first run

Choose **Open Pandora** to sign in on Pandora’s website and start a station. **Settings → Playback source** lets you select the web player even if Pithos is installed.

| First run | Web player settings |
| --- | --- |
| [![Listen to Pandora with the Open Pandora action](screenshots/web-first-run.webp)](screenshots/web-first-run.webp) | [![Playback source, web account and theme settings](screenshots/web-settings.webp)](screenshots/web-settings.webp) |

### Mini player

Left-click the music note in the Omarchy bar to see the current track, transport controls, and volume.

[![Mini player with demo artwork and compact playback controls](screenshots/mini-player.webp)](screenshots/mini-player.webp)

### Full player

Right-click the music note or open Micro-Pandora from the app launcher. The full player adds station browsing and the visualizer picker.

[![Full player with coastal artwork, a station sidebar, and transport controls](screenshots/full-player.webp)](screenshots/full-player.webp)

### Synced lyrics

The lyrics ticker highlights the current word when word timing is available.

[![Lyrics ticker with the active word centered above the play button](screenshots/lyrics.webp)](screenshots/lyrics.webp)

### Spectrum

A frequency trace with peak markers shows how the audio changes across the spectrum.

[![Spectrum bars and peaks below the album artwork](screenshots/spectrum.webp)](screenshots/spectrum.webp)

### Mirror

Layered waveforms reflect across the stage.

[![Mirror waveforms in the full player](screenshots/mirror.webp)](screenshots/mirror.webp)

### Orbit

Projected rings and radial bands respond to bass hits.

[![Orbit rings below the album artwork](screenshots/orbit.webp)](screenshots/orbit.webp)

### Reactor

Bass, mids, and treble shape the filaments and bursts.

[![Reactor filaments in the full player](screenshots/reactor.webp)](screenshots/reactor.webp)

### Echo

The live frequency bands leave a perspective trail.

[![Echo bars receding into a trail](screenshots/echo.webp)](screenshots/echo.webp)

### Off

Turns off the visualizer and audio capture while Pandora keeps playing.

[![Full player with the visualizer set to Off](screenshots/off.webp)](screenshots/off.webp)

### Stations and menus

| Station library | Add station |
| --- | --- |
| [![Searchable station library with pin controls](screenshots/stations.webp)](screenshots/stations.webp) | [![Pandora catalog search results with Add station buttons](screenshots/add-station.webp)](screenshots/add-station.webp) |
| **Settings** | **Playlist manager** |
| [![Settings with Omarchy theme selected and a blank account form](screenshots/settings.webp)](screenshots/settings.webp) | [![Playlist manager with station checkboxes](screenshots/playlist-manager.webp)](screenshots/playlist-manager.webp) |
| **Omarchy theme** | **Keyboard shortcuts** |
| [![Full player following a violet Omarchy theme](screenshots/omarchy-theme.webp)](screenshots/omarchy-theme.webp) | [![Keyboard shortcuts overlay in the full player](screenshots/shortcuts.webp)](screenshots/shortcuts.webp) |
