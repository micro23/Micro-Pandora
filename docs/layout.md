# Player and screenshots

Micro-Pandora is a Quickshell plugin with three entry points declared in [manifest.json](../manifest.json).

| Kind | File | Role |
| --- | --- | --- |
| Service | `Service.qml` | Pandora session, audio controls, lyrics, and saved preferences |
| Bar widget | `BarWidget.qml` | Music-note icon and mini player on the Omarchy bar |
| Panel | `Panel.qml` | Full player, station browser, and settings |

## Bar

- The music note appears on the **left** by default.
- Left-click the music note to open the mini player.
- Right-click for the full player or middle-click to play and pause.

## Floating window

Hyprland can float and center a window titled `Micro-Pandora`.

The header holds the sidebar toggle, visualizer picker, lyrics switch, mini player button, and shortcuts.

### Stations and settings

Search, create, and switch stations or leave feedback directly in Micro-Pandora. [Sign-in and account details](native-sign-in.md)

- **Search stations** opens the library filter. Choose **Add station** there to search the Pandora catalog.
- **My list** — pinned stations (Tab group 1)
- **Your stations** — remaining stations (Tab group 2)
- **Preferences** includes the player theme, account, launcher, lyrics, and updates.

Press **S** or click the header’s sidebar icon to give the stage the full window width. Preferences stays in the top-right corner and at the bottom of the expanded stations menu. Search and Add station move into the header when the sidebar is hidden.

### Now Playing

The stage centers the album cover, track details, and active station. Choose a visualizer in the header or press **V** to cycle through Spectrum, Mirror, Orbit, Starling, Echo, Nebula, Prism, Random, and Off. **Random** switches to the next effect in a shuffled sequence every 30 seconds of playback. The current lyric phrase sits above the play button, with the next phrase just below it. At shorter window sizes the artist and track move beside the cover.

### Footer

Both players center **Play/Pause** between the sleeping note and **Skip**, with the two thumbs on the outside. Choose **Tired of this song** to snooze a song on Pandora while keeping your thumb rating. Pause keeps your place. The **Media Stop** key releases the audio and clears the current track.

Pandora determines whether you can skip or rate the current track. Unavailable controls dim.

## Theme

**Preferences → Player theme** switches the full and mini players between **Album cover** and **Omarchy theme**. The choice persists across restarts.

- **Album cover** uses swatches from the current cover for the controls, stage, and visualizers. A softened copy of the artwork fills the full-player backdrop.
- **Omarchy theme** uses the desktop’s live foreground, background, and accent colors for the player and visualizers. The track cover remains visible as artwork.

## Screenshots

The gallery shows both player sizes, all visualizer modes, the station library, and account settings. Track and station examples use fictional data. [Screenshot gallery](https://micro23.github.io/Micro-Pandora/)

### Mini player

Left-click the music note in the Omarchy bar to see the current track, transport controls, and volume.

[![Mini player with demo artwork and compact playback controls](screenshots/mini-player.webp)](screenshots/mini-player.webp)

### Full player

Right-click the music note or open Micro-Pandora from the app launcher. The full player adds station browsing and the visualizer picker.

[![Full player with mountain artwork, a station sidebar, and transport controls](screenshots/full-player.webp)](screenshots/full-player.webp)

### Synced lyrics

The background fits the two phrases so you can see the artwork around them. The last line clears after the vocals end. Changing tracks clears both phrases immediately, even when the next track has no synced lyrics. Read the upcoming phrase during a rest. As the singing starts, the current phrase holds its position. Recordings with word timestamps highlight each word. When only line timestamps are available, the player groups quick lines and estimates page turns within longer passages. Press **[** or **]** to adjust a recording in 50 ms steps. [Watch the singalong demo](screenshots/singalong.mp4)

[![Current phrase, word highlight and next phrase above the play button](screenshots/lyrics.webp)](screenshots/lyrics.webp)

### Spectrum

Read each frequency at the beveled top of its bar. A separate cap lingers at the last peak as the bar falls. Each side mirrors the other. From either edge, the colors run from most common to rarest, and each side gets half of every color’s share of the cover. In Omarchy theme mode the theme accent gets extra weight.

[![Spectrum bars and peaks below the album artwork](screenshots/spectrum.webp)](screenshots/spectrum.webp)

### Mirror

A lit fold traces the shape of the spectrum. Watch the quieter reflection below it as peaks run across the ribbon.

[![Mirror waveforms in the full player](screenshots/mirror.webp)](screenshots/mirror.webp)

### Orbit

A storm turns across the sunlit face of a ringed planet as a moon passes in front and behind it. Bass sends a wave through the dust rings, mids open the disc, and treble lights the outer rim.

[![Orbit rings below the album artwork](screenshots/orbit.webp)](screenshots/orbit.webp)

### Starling

Follow the feathered wingtips of the closest birds as the rest of the flock banks behind them. Follow a kick from the center outward as the birds part and draw together again. Sustained mids deepen the turns, and treble quickens the wingbeats. Each bird picks up the album shade at its position.

[![Banking starlings in the full player](screenshots/starling.webp)](screenshots/starling.webp)

### Echo

The 32 live bars run from bass on the left to treble on the right. Strong beats push them higher, and the player adjusts their range to leave room for lyrics and track details. Below them, each ridge records a moment in the song. Watch a peak pass from the bars into the landscape and travel toward you.

[![Echo bars receding into a trail](screenshots/echo.webp)](screenshots/echo.webp)

### Nebula

Follow the illuminated edge of the cloud. Sustained bass spreads it sideways. Midrange phrases slowly lift its folds, and treble gently lengthens the stars. The stars hold their brightness through individual drum hits.

[![Nebula aurora and fixed stars](screenshots/nebula.webp)](screenshots/nebula.webp)

### Prism

One white beam catches the beveled edge of the glass from the left. Its brightness follows the overall music level, and a kick lights up the point where the beam enters. Inside the prism the light spreads into eight colored ribbons. Low notes open the fan at the red end and high notes open it at the violet end. Each ray follows its own frequency band. A new note sends a bright pulse along that ray. A loud chord pushes both ends of the rainbow apart vertically, and the fan narrows as the chord fades.

[![A white beam enters the glass prism and spreads into eight colored ribbons](screenshots/prism.webp)](screenshots/prism.webp)

### Off

Turns off the visualizer and audio capture while Pandora keeps playing.

[![Full player with the visualizer set to Off](screenshots/off.webp)](screenshots/off.webp)

### Stations and menus

| Station library | Add station |
| --- | --- |
| [![Searchable station library with pin controls](screenshots/stations.webp)](screenshots/stations.webp) | [![Pandora catalog search results with Add station buttons](screenshots/add-station.webp)](screenshots/add-station.webp) |
| **Preferences** | **Pandora sign-in** |
| [![Preferences with Album cover selected and a signed-in Pandora session](screenshots/settings.webp)](screenshots/settings.webp) | [![Pandora account form and Check connection button](screenshots/sign-in.webp)](screenshots/sign-in.webp) |
| **Omarchy theme** | **Keyboard shortcuts** |
| [![Full player following a blue Omarchy theme](screenshots/omarchy-theme.webp)](screenshots/omarchy-theme.webp) | [![Keyboard shortcuts overlay in the full player](screenshots/shortcuts.webp)](screenshots/shortcuts.webp) |
