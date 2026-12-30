# Player and screenshots

Micro-Pandora is a Quickshell plugin with three entry points declared in [manifest.json](../manifest.json).

| Kind | File | Role |
| --- | --- | --- |
| Service | `Service.qml` | Pandora & live radio session, audio controls, lyrics, collections, and saved preferences |
| Bar widget | `BarWidget.qml` | Music-note icon and mini player on the Omarchy bar |
| Panel | `Panel.qml` | Full player, station browser, Listening tools, and Preferences |

## Bar

- The music note appears on the **left** by default.
- Left-click the music note to open the mini player.
- Right-click for the full player or middle-click to play and pause.

## Floating window

Hyprland can float and center a window titled `Micro-Pandora`.

The header holds the sidebar toggle, visualizer picker, lyrics switch, Preferences, shortcuts, full screen, mini player button, and close.

### Stations, live radio, and settings

Search, create, organize, and switch stations directly in Micro-Pandora. [Sign-in and account details](native-sign-in.md)

- **Search stations** combines saved Pandora stations with **4,750+ U.S. live radio broadcasts**. Use **Add station** to search the Pandora catalog and live radio.
- **Filter chips:** **All**, **Pinned**, **Recent**, **Local**, and **Nationwide**. Scroll to load more matches in batches of 30. Pinning a live result saves it locally without changing playback.
- **Click-anywhere station cards (v1.4.73):** Click the artwork, title, or padding on any card to play. Drag unfiltered cards or rows to reorder within their pinned or unpinned group (saved per library).
- **My list** — pinned stations (Tab group 1).
- **Your stations** — remaining stations (Tab group 2).
- **Listening tools (`Ctrl+Shift+L`):** Sleep timer (15 / 30 / 60 / 90 min), Recently played (last 25 songs), dedicated Lyrics reader, Minimal player, Station collections, Visualizer intensity & favorite shuffle pool, Local radio region, Personal music queue (up to 10,000 local songs), and Playback diagnostics.
- **Preferences** includes Lyrics, Auto-hide station list, Manage stations, Player theme, Visualizer motion, Listening tools, Pandora account, App launcher, and App updates.

Press **S** or click the header's sidebar icon to give the stage the full window width.

### Now Playing

The stage centers the album cover (or broadcast tower / logo for live radio), track details, and active station. Choose a visualizer in the header or press **V** to cycle through Spectrum, Mirror, Orbit, Starling, Echo, Nebula, Prism, Random, and Off. **Random** shuffles all seven effects — or your selected favorites — every 30 seconds of playback. Whole-phrase synced lyrics sit above the footer with a smaller next-phrase preview. Live radio stations show scrollable lyrics (**Page Up / Page Down**) when a track match is found.

### Footer

For Pandora tracks, both players center **Play/Pause** between the sleeping note (**Tired of this song**) and **Skip**, with thumbs on the outside. For live radio, only **Play/Pause** and volume appear alongside the **LIVE** badge and pin toggle. Pause disconnects live streams and Play rejoins live. The **Media Stop** key releases the audio stream.

## Theme

**Preferences → Player theme** switches between **Album cover** and **Omarchy theme** (standalone desktop and mobile also include **Light** and **Dark**, plus an optional scheduled 7 am–7 pm Light / overnight Dark toggle in Listening tools).

- **Album cover** samples up to 16 mirrored swatches from the current cover for controls, stage, and visualizers. Selecting **Off** restores the full album cover backdrop.
- **Omarchy theme** follows the desktop's live foreground, background, and accent colors while keeping the album artwork visible.

## Screenshots

All screenshots show fictional Pandora stations, demo artwork, nationwide/generic live radio stations, and simulated audio levels at full desktop resolution (`1440×886`). [Interactive gallery](https://micro23.github.io/Micro-Pandora/) · [30-second commercial (MP4)](screenshots/micro-pandora-commercial.mp4)

### 30-second commercial

[![Watch the 30-second Micro-Pandora commercial](screenshots/commercial-poster.webp)](screenshots/micro-pandora-commercial.mp4)

### Mini player

Left-click the music note in the Omarchy bar to see the current track, transport controls, and volume.

[![Mini player with demo artwork and compact playback controls](screenshots/mini-player.webp)](screenshots/mini-player.webp)

### Mini player under the bar

[![Mini player beneath the Omarchy bar](screenshots/mini-bar.webp)](screenshots/mini-bar.webp)

### Full player

Right-click the music note or open Micro-Pandora from the app launcher.

[![Full player with Prism visualizer, station sidebar, and transport controls](screenshots/full-player.webp)](screenshots/full-player.webp)

### Synced lyrics

Whole-phrase display with a smaller preview of the next phrase below. Backing plates hug the widest visible line and clear when vocals end. Press **[** or **]** to adjust timing in 50 ms steps (`\` resets).

[![Whole-phrase synced lyrics with Echo visualizer](screenshots/lyrics.webp)](screenshots/lyrics.webp)

### Live radio & unified station browser

| Station grid with filters | Nationwide radio cards | Live radio playback & lyrics |
| --- | --- | --- |
| [![Unified station grid with filter chips](screenshots/stations.webp)](screenshots/stations.webp) | [![Nationwide live radio filter](screenshots/stations-radio.webp)](screenshots/stations-radio.webp) | [![Live radio playback with scrollable lyrics](screenshots/live-radio.webp)](screenshots/live-radio.webp) |

### Visualizers

| [Spectrum](screenshots/spectrum.webp) | [Mirror](screenshots/mirror.webp) |
| --- | --- |
| [![Spectrum beveled bars](screenshots/spectrum.webp)](screenshots/spectrum.webp) | [![Mirror liquid waves](screenshots/mirror.webp)](screenshots/mirror.webp) |
| **[Orbit](screenshots/orbit.webp)** | **[Starling](screenshots/starling.webp)** |
| [![Orbit planet and rings](screenshots/orbit.webp)](screenshots/orbit.webp) | [![Starling murmuration](screenshots/starling.webp)](screenshots/starling.webp) |
| **[Echo](screenshots/echo.webp)** | **[Nebula](screenshots/nebula.webp)** |
| [![Echo bars and ridges](screenshots/echo.webp)](screenshots/echo.webp) | [![Nebula drifting aurora](screenshots/nebula.webp)](screenshots/nebula.webp) |
| **[Prism](screenshots/prism.webp)** | **[Off (full album backdrop)](screenshots/off.webp)** |
| [![Prism refracting rainbow](screenshots/prism.webp)](screenshots/prism.webp) | [![Off visualizer restoring album backdrop](screenshots/off.webp)](screenshots/off.webp) |

### Listening tools, menus & settings

| Listening tools & sleep timer | Add station |
| --- | --- |
| [![Listening tools popup with active sleep timer](screenshots/listening-tools.webp)](screenshots/listening-tools.webp) | [![Pandora catalog search results](screenshots/add-station.webp)](screenshots/add-station.webp) |
| **Preferences (v1.4.73)** | **Direct Pandora sign-in** |
| [![Preferences showing Listening tools and options](screenshots/settings.webp)](screenshots/settings.webp) | [![Pandora sign-in form and Check connection](screenshots/sign-in.webp)](screenshots/sign-in.webp) |
| **Omarchy theme** | **Keyboard shortcuts** |
| [![Full player using Omarchy theme colors](screenshots/omarchy-theme.webp)](screenshots/omarchy-theme.webp) | [![Keyboard shortcuts overlay](screenshots/shortcuts.webp)](screenshots/shortcuts.webp) |
