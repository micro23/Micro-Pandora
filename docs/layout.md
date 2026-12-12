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

Search, create, and switch stations or leave feedback directly in Micro-Pandora. The development preview uses the native player by default. Selecting Pithos also enables playlist management. [Native account and availability](native-sign-in.md)

- **Search stations** opens the library filter. Choose **Add station** there to search the Pandora catalog.
- **My list** — pinned stations (Tab group 1)
- **Your stations** — remaining stations (Tab group 2)
- **Settings** includes the player theme, Pandora account, Pithos controls, playlist manager, lyrics, and app updates.

Press **S** or click the header’s sidebar icon to give the stage the full window width. Settings stays in the top-right corner and at the bottom of the expanded stations menu. Search and Add station move into the header when the sidebar is hidden.

### Main (right)

The stage centers the album cover, track details, and active station. Choose a visualizer mode in the header or press **V** to cycle through Spectrum, Mirror, Orbit, Reactor, Echo, Nebula, Prism, and Off. Lyrics with individual word timestamps scroll through the cue above the play button. A line or phrase with a single timestamp stays together. At shorter window sizes the artist and track move beside the cover.

### Footer

Use the large **Play/Pause** button in the full or mini player. **Stop** sits beside it, followed by **Skip**. In native mode, Pause keeps your place. Stop releases the audio and clears the current track. Press Play again to start the selected station with a fresh stream.

With Pithos, Stop silences playback and Play can resume the same track. Thumbs and skip are available when the source accepts them for the current track. Unavailable controls dim.

## Theme

**Settings → Player theme** switches the full and mini players between **Album cover** and **Omarchy theme**. The choice persists across restarts.

- **Album cover** uses swatches from the current cover for the controls, stage, and visualizers. A softened copy of the artwork fills the full-player backdrop.
- **Omarchy theme** uses the desktop’s live foreground, background, and accent colors for the player and visualizers. The track cover remains visible as artwork.

## Screenshots

The gallery shows both player sizes, all visualizer modes, the station library, and account settings. Track and station examples use fictional data. [Screenshot gallery](https://micro23.github.io/Micro-Pandora/)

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

A tilted spectral disc surrounds a shaded planet. Bass notes expand its core, mids open the disc, and high-frequency attacks light the rim.

[![Orbit rings below the album artwork](screenshots/orbit.webp)](screenshots/orbit.webp)

### Reactor

Bass, mids, and treble shape the filaments and bursts.

[![Reactor filaments in the full player](screenshots/reactor.webp)](screenshots/reactor.webp)

### Echo

The front row shows the current spectrum. Each peak moves back through the rows, so you can follow an earlier beat as the next one arrives.

[![Echo bars receding into a trail](screenshots/echo.webp)](screenshots/echo.webp)

### Nebula

Bass swells brighten the cloud, mids light the folds, and treble brings out stars that hold their position.

[![Nebula aurora and fixed stars](screenshots/nebula.webp)](screenshots/nebula.webp)

### Prism

One white beam enters the glass from the left. Its brightness follows the overall music level, and a kick lights up the point where the beam enters. Inside the prism the light spreads into eight colored ribbons. Bass extends the red end of the fan at the bottom, treble extends the violet end at the top, and a full chord can light up several colors at once.

[![A white beam enters the glass prism and spreads into eight colored ribbons](screenshots/prism.webp)](screenshots/prism.webp)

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
