# Changelog

## 1.4.78 (desktop)

- On Mac, leaving Winamp View fullscreen during the opening animation now restores the player window after the transition finishes.

## 1.4.77 (desktop)

- Choose [Winamp View](docs/winamp-view.md) in Settings to try 74 looks with live player controls, a station playlist, compact mode and fullscreen visualizers.
- Click to select a playlist row and double-click or press Enter to play. Change the playlist order or collapse it independently of the player.

## 1.4.88 (TV)

- Choose Winamp View in Settings for a skinned player, Playlist Editor, equalizer and fullscreen visualizers. Existing theme choices stay in place.
- Use Menu to change skins during playback. On ARM Android phones, Winamp View adapts to portrait and landscape.

## 1.4.76 (desktop)

- Load Local and Nationwide immediately when you open them.
- Keep your selection when filtering or switching layouts and reuse recent station results.
- Spend less time preparing track titles in large local music folders.

## 1.4.87 (TV)

- Open My Stations with your saved library. Playing a radio station no longer adds it automatically. Use Add or Pin to keep it.
- Browse 50 large U.S. metro areas alongside the Hudson Valley and find 100 popular stations in Nationwide alongside the existing national streams.
- Include station logos in the app so they can appear before network artwork loads.

## 1.4.75 (desktop)

- Recover missing covers through a matching artist and album search in Pandora.
- Mirror individual Spectrum bars in the water and let bass bend their reflections.
- Keep Prism’s glass and continuous rainbow while giving bass, mids and treble distinct pulses, even in loud passages.

## 1.4.86 (TV)

- Try alternate Pandora artwork and look up matching albums when a track has no working cover.
- Give loud songs more room to move in Prism and keep Spectrum reflections proportional to live bar heights.

## 1.4.74 (desktop)

- Return to your previous station and scroll position when clearing a filter. Clear the previous library immediately on sign-out.
- Restore the last audible volume when unmuting from a different player window.
- Handle interrupted downloads and repeated radio disconnects more reliably. Stop abandoned audio work when you switch songs.
- Improve personal playlist handling, preserve longer credits and keep the current music source selected during background refreshes.
- Repair incomplete cached station artwork and keep saved stations available during incomplete library refreshes.

## 1.4.85 (TV)

- Open saved personal music libraries without loading the Pandora engine until you select Pandora.
- Reduce Nebula texture memory while preserving its appearance. Keep the existing graphics fallback for older drivers.
- Retry local AAC playback once on TVs that report a long song has finished immediately. Respect Pause and later song choices during recovery. If recovery fails, stay on the song so you can retry.

## 1.4.84 (TV)

- Reduce CPU work for stereo frequency analysis and the Spectrum, Mirror and Echo visualizers. Skip unnecessary calculations during silence.
- Keep the player responsive while copying local music and respect a later station choice or sign-out when an import finishes.
- Wait for sign-in, station edits and music library changes to finish before starting installation.
- Preserve saved stations through incomplete refreshes, repair incomplete cached artwork and detect interrupted audio downloads.

## 1.4.83 (TV)

- Show the TV model, OS, Android API level, update architecture, player size and graphics status in Settings under App updates.
- Keep the player centered and undistorted on different displays. Use a Canvas spectrum when the graphics driver cannot run an effect. Pause audio analysis while visuals are hidden.
- Support system Back on newer Android versions, gamepad A and B, keypad Enter, Escape and additional remote media buttons.
- Clear the previous library immediately on sign-out. Give song downloads priority over artwork, search and station refreshes.
- Recover from a dropped response at the end of a song with Play. Keep playback moving when a skip fails as the song ends.

## 1.4.73 (desktop)

- Click the artwork, title or padding on a station card to play. Remove the separate play button and keep dragging and pinning independent of playback.

## 1.4.72 (desktop)

- Keep custom station order separate for each library and retain positions when only part of the list has loaded. Existing unscoped custom orders need to be set again.
- Show when a sleep timer is active in Preferences.
- Keep personal music paused at track boundaries and handle unavailable folders without blocking the next choice.
- Validate new sources off the playback queue and reuse searchable music labels.

## 1.4.71 (desktop)

- Open Listening tools in Preferences to set a sleep timer, return to recent stations and songs, or read lyrics in a dedicated view.
- Organize stations into collections, clear search and filters together, and keep browsing saved stations during a connection loss.
- Choose favorite effects for Random, adjust visualizer intensity and enjoy smoother transitions between effects.
- Get clearer sign-in, playback and recovery feedback, with more descriptive controls and improved handling of long titles.
- Browse All local files in the personal music queue. Search available titles, artists and albums before playing a track.
- Begin supported desktop streams during download, recover from interrupted transfers, and keep playback controls responsive while scanning folders.
- Improve window recovery and update rollback handling.

## 1.4.70 (desktop)

- Fix Micro-Pandora failing to load on Omarchy 4.6.0+, where `BorderSurface` and `Button` no longer inherit from Qt `Rectangle`. `DeckSurface` and `TransportButton` now draw their gradients on nested native `Rectangle` items inset by the border width.
- Preserves compatibility with the portable desktop `Rectangle`-based shims.

## 1.4.69 (desktop)

- Browse Pinned, Recent, Local and Nationwide stations. Scroll for another 30 matches, or try a phrase like “WPDH radio.” Play and Pause stay responsive while Add station waits for Pandora.
- WPDH, WRRV and 11 more Hudson Valley stations now come with their logos. The full and mini players keep the station cover when song information changes.
- Watch visualizers during live radio. When the broadcaster identifies a song, see its title and artist and scroll matching lyrics with Page Up and Page Down. A live stream has no reliable song clock.
- Compact controls, keyboard focus, long labels and settings are easier to use. The player stops unnecessary visualizer work when hidden and shows connection and retry status for broadcasts.
- Live stations still use Play and Pause. Press Play after a pause to rejoin the current broadcast.

## 1.4.80 (TV)

- The TV app now includes WPDH, WRRV and 11 other Hudson Valley station logos. Search results, saved cards and the player can show them on first launch without an artwork download.
- Browse Pinned, Recent, Local and Nationwide stations. Keep moving through the results to load more. Playback stays responsive during a catalog search.
- Live stations show a song title and artist when available. In full screen use Left for matching lyrics and Right for ambient visuals. Play and Pause rejoin or disconnect from the broadcast.
- Remote focus, long titles and connection status are easier to follow. Visualizers on long tracks use a rolling analysis window and Off reduces background work.

## 1.4.68 (desktop)

- Find U.S. live radio alongside your saved Pandora stations on macOS, Windows, Linux and Omarchy. Search by call sign, frequency or city, or type **local** for the Hudson Valley and **national** for nationwide broadcasts.
- Pin a result without interrupting playback with **Command+P** on Mac or **Ctrl+P** elsewhere. Live radio saves, pins and edits stay on this device for the signed-in listener.
- The full and mini players show the station’s logo or a radio tower with its call sign or frequency when available. **Pause** disconnects from the broadcast and **Play** rejoins it live.
- Compact windows give the pin and volume controls more room. Returning from Preferences restores your filtered selection, and listening settings now appear above app updates.
- Space keeps controlling playback after using Mute, the station pin or the sidebar button. Closing Preferences returns to the screen you came from.
- The desktop release includes all changes from the unpublished 1.4.67 candidate.

## 1.4.79 (TV)

- Find local and nationwide broadcasts in Filter or Add Station. Try **WPDH**, **WRRV**, **local**, **national** or a frequency.
- Select plays and saves a station. Menu pins a grid card and Left pins a drawer row without interrupting playback. Back returns to the filtered list.
- Live radio keeps Play and Pause, shows the station logo when available and restores song controls when you switch back to Pandora.
- Larger labels, clearer remote focus and listening preferences above account and update tools make the player easier to use from across the room.

## 1.4.66 (desktop)

- Orbit now lights the planet, rings and sky with the most common color on the current album cover. Grayscale artwork gives a neutral glow. The lighting updates even while paused.

## 1.4.78 (TV)

- Orbit’s glow follows the most common color on the album cover, even when Dark mode or Light mode is selected.

## 1.4.65 (desktop)

- Nebula colors its clouds and highlights from the current cover. Even a small patch of color on a dark sleeve can light the scene.
- Starling now takes its sky, lake reflections and flock colors from the same artwork. Grayscale sleeves stay neutral.

## 1.4.77 (TV)

- Album cover is the default player background, including with effects running and in full screen. The player reuses the decoded sleeve.
- Choose Album colors in Settings → Player background for the previous soft wash. Dark and Light selections carry over on upgrade.

## 1.4.64 (desktop)

- Off brings back the full album backdrop, with cover-colored controls and shading behind song details. Utility pages and explicit Omarchy theme settings keep their own styling.
- Mirror now draws matching waves around a single axis. Fine strands and highlights move with the music. The software renderer uses the same curves.
- Includes the signed update mirror introduced in 1.4.63.

## 1.4.76 (TV)

- The Album cover theme fills the screen with the current cover when visualizers are off. Controls and song details follow its colors. Switching effects reuses the decoded artwork.
- Mirror draws each wave and its reflection from the same music samples. The new folds respond to bass, vocals and treble while leaving room for lyrics.

## 1.4.63 (desktop)

- macOS, Windows, Linux and Omarchy can discover and download releases from a signed HTTPS mirror during GitHub outages. Recent mirror checks use no GitHub API requests.
- When the mirror is unavailable, the player checks GitHub. Download size, SHA-256 and platform checks still apply. Omarchy can fast-forward its existing checkout using the signed release’s Git bundle.
- Update checks respect temporary failures and keep local changes and newer versions intact.

## 1.4.75 (TV)

- A recently verified TV mirror can serve an automatic check without contacting GitHub. TV clients respect rate-limit delays, keep partial downloads and can switch sources without losing their progress.
- A managed TV host can keep delivering its last verified build during a temporary GitHub outage. Failed signature and integrity checks still stop installation.

## 1.4.74 (TV)

- Automatic installation waits while a track opens or buffers, including before the audio player starts.
- If the newest release is still missing your TV’s APK, the app keeps download progress and retries. Either the mirror or GitHub can supply the matching file.
- Update checks verify the current signing certificate on both APKs and confirm cached file sizes against the published release.

## 1.4.62 (desktop) / 1.4.73 (TV)

- All seven visualizers respond more efficiently to the music. Starling has hundreds of small birds that bank together, Prism splits light through glass, and Orbit, Mirror, Spectrum, Echo and Nebula have new lighting and motion.
- Returning to a large station library takes less work. Players reuse covers and avoid repeating work on unchanged audio.
- Desktop update checks recover from temporary failures. The release process checks packages and checksums before making an update available.
- TVs retry failed checks, including after a network interruption. Some Android versions require confirmation to install. See [managed TV updates](docs/managed-tv-updates.md) for optional unattended upgrades from a trusted host.

## 1.4.61 (desktop) / 1.4.72 (TV)

- Returning listeners can choose a saved station as soon as the app restores sign-in. Pandora refreshes the list in the background. On a first sync, large libraries show the first 50 stations while the rest load.
- Desktop players wait to start audio and visual effects until needed. Windows unpacks new versions faster, and Omarchy recovers promptly when you reopen the player during shutdown.
- Fire TV and Android TV start loading stations during app setup, preserve the selected station during refresh and wait for playback before starting the visualizer.

## 1.4.60 (desktop) / 1.4.71 (TV)

- Saved station artwork stays available between visits and restarts. The player reuses covers when public image links rotate, avoids duplicate downloads and shows cached stations while other covers load.
- Desktop players keep station cards ready when you return to the drawer. Visualizers reuse album colors and skip audio processing that only a hidden effect needs.
- Fire TV and Android TV render Prism with a continuous spectrum that bends at the glass face. The glass and its reflection load once while the beams respond to the music. Orbit and Nebula load their textures on demand.

## 1.4.59 (desktop) / 1.4.70 (TV)

- Starling now moves hundreds of small, equally sized European starlings together. Bass sends a wave through the flock, mids deepen its turns and treble speeds up the wingbeats.
- Prism now renders faceted glass, a continuous spectrum and a tapered reflection. Eight frequency bands control the light and its traveling pulses.
- Longer track, artist, album and station names stay readable. The player uses available space and scrolls longer credits when needed.

## [1.4.58] (desktop) / 1.4.68 (TV)

- All seven visualizers have clearer colors and react to quieter bands. Spectrum gains glass highlights and reflections, Mirror converges around a brighter center, Orbit has a lit rim and a more detailed sky, Starling shows more depth, Echo gains brighter contours, Nebula has crossing currents, and Prism separates its refracted rays on dark and monochrome covers.
- Fullscreen artwork steps back so lettering stays behind the animation. The player has clearer lyrics, controls and station artwork, and the effect menu fits smaller windows. Keyboard users can move through the picker with Home, End and arrow keys.
- Hidden effects do less work. Palette smoothing and native spectrum processing run faster. If the optional color extractor fails, the player keeps the decoded cover.
- TV effects use less ribbon memory and pause idle redraws. Right cycles the effects while Off remains available in the picker.

## 1.4.67 (TV only)

- Remove the fullscreen Exit pill so the top-left remains clear. Remote Back, Up or Down and tapping the visualizer still return to the player; the music-note touch target still toggles lyrics.
- Remove the ordinary player’s shared transport pill. Keep compact local contrast behind each glyph, measured clock text and the thin progress track, retaining the original remote focus and touch targets.

## 1.4.66 (TV only)

- Fullscreen title and artist/album rows receive separate backplates measured from the rendered, width-limited text. Keep artwork snug and make the clock badge fit its own text with small consistent margins.

## 1.4.65 (TV only)

- Full screen remains beside Stations without a permanent box; retain the high-contrast focus box and original touch target. Remove the thin decorative border around the normal player stage without changing the stage layout. Theme the transport contrast plate, play/progress and readable feedback controls from the existing album palette while honoring light/dark and neutral no-artwork modes.

## 1.4.64 (TV only)

- Move Full screen next to Stations, with a matching compact Exit control. Remove the duplicate ordinary-playback song badge; fullscreen metadata now has a measured, tight contrast card. Preserve remote navigation and direct touch.

## 1.4.57 (desktop) / 1.4.63 (TV)

- Desktop: Fit contrast surfaces closely to the track, transport and volume groups, leaving the gaps clear of the album and visualizer.
- Android/Fire TV: Back only the track and transport groups, retaining the existing fullscreen action tile and every remote/touch target.

## 1.4.56

- Mac: Center and compact the station filter to leave more space for artwork cards, while retaining keyboard navigation and clear search.

## 1.4.55

- Mac: Automatically check the Mac release channel, including Mac-only releases. Installing still requires your confirmation.

## 1.4.54

- Mac: Clicking album artwork in the menu bar opens the mini player without pausing playback.

## 1.4.53

- Mac: Keep artwork cards in Stations before and during playback, with smaller, scrollable cards in compact windows.

## 1.4.52

- Mac: Keep station search, cards and playback controls accessible in compact windows.
- Mac: Prepare Developer ID distribution with hardened nested code and verified future updates. Existing self-signed installs need one manual replacement with the notarized package.

## 1.4.51

- Resize the Mac and Windows player from the side or bottom independently, with a smaller minimum window size.
- Use themed in-app Minimize, Maximize/Restore, and Fullscreen buttons instead of the standard Windows title bar.

## 1.4.50

- Keep the other Mac display available when expanding the player with shared Spaces.
- Reconcile thumbs-up state with Pandora and show saved ratings on later plays on the same station.
- Put App updates and Check for updates first in desktop Settings.

## 1.4.49

- New installs start with a Random visualizer and lyrics on. Existing preferences are unchanged.

## 1.4.48

- Keep the player visible while a station change loads. Selecting from the full station list opens the player with the drawer already hidden when automatic closing is enabled.
- Keep Mac media keys active while the camera-area player is visible. Command-H now hides the fullscreen player without stopping playback. Linux also accepts Super-H when the desktop passes it through.
- Keep the Android TV and Fire TV player on screen while switching stations. A failed switch returns to the station picker.

## 1.4.47

- Read the current lyric phrase in one color, with a smaller preview of the next phrase. The background fits the widest visible line and shrinks with the words.
- Keep rapid lines together and split long verses at natural breaks using the screen width and available timing. Resizing the player recalculates line breaks without moving the controls between phrases.
- Use the same lyric layout in the regular and fullscreen TV players. Repeated choruses now follow their own timestamps.

## 1.4.46

- Tap or click a visualizer to expand it. Tap again to return. Song, artist and album stay visible alongside optional synced lyrics.
- Give the effects more space on desktop, Android TV and Fire TV. Restore the desktop station drawer when leaving fullscreen.
- Use the music note to switch lyrics on touchscreens in the TV player. TV remotes still use Left for lyrics, Right for effects and Back to return.

## 1.4.45

- Keep station browsing open when automatic dismissal is off, including during Add & play.
- Keep pause, skip and headset controls responsive during slow server replies by combining consecutive playback position updates.
- Share Accelerate spectrum analysis across Mac and iPhone. Reuse frequency ranges and preserve opposite-phase stereo.
- Load Mac artwork off the main thread and share it between the menu bar and Now Playing. Support thumbs up and down on compatible Mac media controls.
- Use local Image I/O thumbnails on Apple platforms and fall back to station art when album art fails.
- Bring the full-motion Fire TV and Android TV renderer into the same source tree as the desktop player.

## 1.4.44

- Keep desktop visualizers at full motion and drawable size while playing. Pause and Off still stop them.

## 1.4.43

- Mac Orbit matches the Fire TV Saturn scene: the same storm shading, globe cadence, raised ring faces, and opposing directions. Other desktop visualizers and Fire TV are unchanged.

## 1.4.42

- Orbit on Mac rolls visibly around its tilted axis without changing the independent ring rotation. Linux and Windows keep their existing visualizers.

## 1.4.39

- Restore Orbit's rings on older Linux graphics drivers and make the planet's end-over-end roll easier to see.
- Use software rendering for visualizers when their graphics pipeline or textures cannot load. Keep pause and reduced-motion behavior.
- Make the desktop mini player's X quit and stop playback. Escape and clicking away only dismiss the mini player.
- Document the updated Omarchy Super+Q integration; stock shortcuts are unchanged outside Micro-Pandora.

## 1.4.38

- Silence the old station when starting a different one; do not fall back to unrelated sound if the switch fails.
- Reject explicitly mismatched station identities in track and playlist responses while keeping valid same-station programming.
- Keep the selected station identity aligned across desktop, iPhone and Android TV.

## 1.4.37

- Recover first-track spectrum data if capture starts during the audio handoff.
- Load a supported full-size cover for the phone background, with bounded same-song fallback.
- Recover ended ActivityKit player cards and renew stale Watch card data without resetting an explicit dismissal.
- Keep station art current across restarts and use the compatible desktop Orbit shader bundle format.

## [1.4.36] - 2026-12-19

- The iPhone widget publishes track details promptly; the Watch mirror recovers from system-ended cards without overriding dismissal.
- CarPlay uses the system playback controls and static album artwork while connected.
- A declined High Quality format on one stream path no longer suppresses High on other supported paths.
- Orbit redraws cleanly when paused and after changes to its layout.
- Omarchy has an optional window-scoped Super-Q binding example; no global shortcuts are changed automatically.

## [1.4.35] - 2026-12-19

- Orbit rotates the whole globe in place, with visible surface landmarks and stationary lighting; the independent outer rings remain at twice its speed.
- Desktop separates closing the player window from quitting the player and stopping playback. Stock Omarchy intercepts Super-Q, so Ctrl-Shift-Q quits the focused Micro-Pandora player without changing system shortcuts.

## [1.4.34] - 2026-12-19

- Orbit’s planet follows the outer rings at half speed in the same direction. Cleaner planet and ring edges retain the visualizer’s detail and audio response.

## [1.4.33] - 2026-12-19

- Orbit’s planet completes a slow surface rotation while the rings keep responding to music. The effect pauses with playback and respects Reduce Motion where the platform exposes it.
- The iPhone widgets use higher-resolution local artwork without increasing the Watch mirror’s artwork size. Watch activity recovery distinguishes a system-ended card from a dismissed card.

## [1.4.32] - 2026-12-19

- On Omarchy, Update app installs the exact stable release on a clean, user-owned official checkout and reloads the plugin without a terminal review.
- Standalone Linux x64 can update and relaunch in-place from a writable, user-owned bundled install. The updater verifies the release and keeps the previous version if the new app cannot start.
- This desktop update does not replace iPhone or TV packages.

## [1.4.31] - 2026-12-19

- Station cards now land at the visible drop target, including when the initial stations grid has scrolled. Removed the category menu; use the pin to pin or unpin. Previously hidden cards show again without changing stations in Pandora.
- Use the same Pandora radio control order across the app: Thumbs down, Snooze, Play/Pause, Skip forward, and Thumbs up. Snooze temporarily shelves the song without rating it.
- Removed the misleading Previous Track command from Android and Apple media sessions for Pandora. Android’s physical Previous remote key still opens Stations. Apple system-owned player layouts remain unchanged.
- Added separate feedback controls to the optional Apple Watch player and other supported Micro-Pandora widgets. CarPlay uses its own Play and Skip controls and shows supported Pandora feedback.
- The iPhone and Watch widgets use sharper album art and adapt long song and artist labels. Watch player defaults on for new iPhone preferences; an explicit Off setting is preserved.

## [1.4.30] - 2026-12-19

- Desktop station cards and rows can be dragged from anywhere except the Play, Pin, and six-dot controls. Clear the search field before reordering.
- Click the six dots to remove a station from the desktop Your stations view, then use Hidden to restore it. This does not delete stations or change pins.
- This update is for Mac, Windows, Linux and Omarchy. The iPhone and TV releases are unchanged.

## [1.4.29] - 2026-12-19

- Search Pandora by artist or track and add stations inside the app on desktop, iPhone and Android TV. Choose Add to keep listening or Add & play to switch stations.
- A saved station stays in your library if starting playback fails. Retry playback from Stations.

## [1.4.28] - 2026-12-19

- iPhone build 26 combines native background audio, faster transport controls and buffered track transitions with the expanded visualizer library. CarPlay keeps station cards, pinned stations, search on supported systems and video effects in compatible parked vehicles.
- Player, Drive, Station Dial, Stations and Recents widgets share artwork and controls. Watch player and Station Live Activity are opt-in and share a single Live Activity slot. System Now Playing remains available for headphones and the Lock Screen.
- Desktop and Omarchy retain local pause, responsive visualizers and station help. Station artwork can be reused after restarting.
- Fire TV and Android TV include the updated playback controls and rendering improvements, with universal and architecture-specific packages for existing installations.

## [1.4.27] - 2026-12-19

- Mac, Windows and Linux respond to pause locally during a Pandora request. The visualizer discards outdated analysis after a busy frame, reuses FFT tables and clears held peaks when it stops.
- On iPhone, native playback advances tracks without waiting for the foreground interface. Buffered audio keeps playing through short network changes. Artwork preparation and visualizer startup leave more time for audio on wake.
- Home Screen and StandBy widgets show album covers and give immediate feedback on playback and rating changes. An optional Watch player brings cover art and controls to the Smart Stack.
- CarPlay keeps your place as station artwork loads and offers a paged visualizer picker. Animation stays on the phone.

## [1.4.26] - 2026-12-18

- Keep the remembered Pandora sign-in when secure storage is briefly unavailable. Retry a busy save once without sending the password to Pandora again.
- Recover an expired session once secure storage becomes available instead of losing the current playback request. Explicitly denied access still requires the device owner's approval.
- Fire TV and Android TV keep track of installation progress, explain when Android needs your confirmation, and report installer failure without declaring the update installed.

## [1.4.25] - 2026-12-18

- Add Station on desktop asks before opening Pandora’s official website. iPhone and Fire TV explain how to add stations on the website without opening a browser automatically. Filtering saved stations stays separate.
- Fire TV Music Sources keeps Pandora, Browse & Copy, and HTTPS audio or M3U. Existing copied audio, favorites, and sign-in are preserved.
- Fire TV displays its actual installed version on sign-in.

## [1.4.24] - 2026-12-18

- Rebuilt Orbit with 500 independently reactive bars, smooth orbiting and a slow ring tilt. Fullscreen Orbit sits lower on TV.
- Rebuilt Nebula as one larger cloud that lifts and brightens to the music. Album art contributes up to seven area-weighted colors, including black, with outside-in placement and smooth blending where appropriate.
- Centered station names and sized the drawer to their widths. Search and Add stay reachable during music. TV retains its dedicated right-to-close shortcut from station rows.
- Added Personal Music Sources for device files and folders, supported USB storage, and direct HTTPS audio or M3U playlists. Personal favorites stay separate from Pandora.
- Added a standalone Linux x86-64 download alongside the existing Omarchy plugin, native Windows bundles, signed Apple-silicon Mac app and three signed Fire TV packages. This release does not include an iPhone installer.

## [1.4.23] - 2026-12-18

- Show the full station grid whenever no track is loaded, including after reopening with a remembered station. Paused tracks keep their player controls.
- Pick a station directly from the desktop mini player. Browse pinned stations first, scroll through artwork, or use the arrow keys and Enter.
- Update the iPhone app and widgets to build 13 and the TV manifest to version code 1042300.

## [1.4.22] - 2026-12-17

- Keep saved and pinned station covers across phone cache cleanup and app restarts.
- Keep TV sign-in across token expiry when Keep me signed in is enabled. Use Android Keystore to protect it.
- Retry a temporarily unavailable iPhone sign-in without changing Keychain identity or protection.

## [1.4.21] - 2026-12-17

- Keep artwork for saved and pinned stations on the device so covers can be reused after restarting. Search suggestions are not added to the persistent cache, and signing out removes saved station artwork.
- TV update 1.4.21 uses Android version code 1042100. The unsigned iPhone package with widgets and CarPlay sources is build 11 and requires provisioning before installation.

## [1.4.19] - 2026-12-16

- Mac now requests Keychain permission at launch if it needs approval to restore your saved sign-in. If you cancel, you can retry in Preferences.
- After signing in with no station selected, desktop and iPhone open the station cards. CarPlay opens its Stations tab.
- The iPhone app and widgets move to build 10. The universal, arm64 and 32-bit TV packages use version code 1041900.

## [1.4.18] - 2026-12-16

- On Omarchy, **Review in terminal** shows the changes on the default branch and asks for confirmation before updating. Declining keeps your current installation.
- Mac and Windows install the package verified for the displayed release even if a newer release appears after the check. Fire TV and Android TV recheck the selected version and signer before opening the system installer.
- The iPhone app and widgets use build 9. iPhone and CarPlay updates still require signing.

## [1.4.17] - 2026-12-16

- Restore station artwork on the iPhone launch screen and station list. The Player and Stations widgets follow the app’s album, light and dark themes. The iPhone app and widgets use build 8.
- Send Thumbs Up, Thumbs Down and Tired of this song for the current track. Keep the previous rating if Pandora declines the request. After a dislike, check whether Pandora advanced the station before moving on.
- On Fire TV and Android TV, press Left from Play to reach Tired of this song, then Thumbs Down, then Stations.
- Hide Stations when the selected station starts playing. Turn off auto-hide to keep the list open. TV now has this option in Settings, and CarPlay follows the iPhone preference.
- Update Pandora sign-in and let TV users retry loading stations without entering their password again.

## [1.4.16] - 2026-12-16

- Open the Mac and Windows player centered at 1449 × 917 where space permits. Remember the last display, size and position across restarts, including when switching to the mini player or fullscreen.
- Use the available desktop when a display is disconnected and distinguish same-name monitors by their desktop positions.
- Refresh the TV, Linux and iPhone packages for the coordinated release. The iPhone app and widgets use build 6.

## [1.4.15] - 2026-12-16

- Close the station drawer when the selected station starts playing, including pinned stations, keyboard picks, searches and new stations. Keep it open across ordinary song changes if you reopen it.
- Bring station cards, drag reordering and Manage stations to iPhone. Show a loading message while restoring a saved session.
- Include an unsigned iPhone IPA with CarPlay and widgets alongside the desktop and TV downloads. Device signing is required.

## [1.4.14] - 2026-12-16

- Center the Mac mini player flush below the camera bar, including after display changes.
- Keep the Mac Keychain client stable between releases. Startup is silent. For existing saved logins, choose Preferences → Unlock saved sign-in if prompted to reconnect.
- Speed up repeat Windows launches by reusing the verified package without scanning the whole EXE. Show loading progress while restoring a saved session.
- Put Manage stations beside the station preferences, simplify the desktop settings layout and remove station-name popups that obscured the list.

## [1.4.13] - 2026-12-15

- Keep the Mac album cover and audio meter visible beside the camera in windowed and fullscreen playback.
- Give the desktop player a fullscreen toggle and place Mini Player beside Close. On Windows, Escape backs out one step at a time, then hides the window without interrupting playback.
- Keep station search and creation inside Stations, remove the manual station refresh button, and match the visualizer and lyrics controls to the toolbar.

## [1.4.12] - 2026-12-15

- Restore the searchable station manager on Linux and add it to Mac and Windows. Rename a station or select several to remove from Pandora after confirmation. QuickMix and Shuffle are protected.
- Open Settings → Manage stations on TV for a full-screen remote editor. The TV launch card grid from 1.4.11 is included.

## [1.4.10] - 2026-12-15

- Open the desktop station library as a centered, scrollable deck of artwork cards when no station is selected on launch. Cards resize for the window and library, including filtered results. Keep the compact sidebar during playback.
- Hold a card to rearrange stations within the pinned or unpinned group. Short rows are centered.
- Download Windows as one EXE. Existing folder installs keep the ZIP updater.
- Slim Qt packages and ship only the icons the app uses. Support Apple silicon Macs running macOS 26 and 27. Provide separate ARM TV downloads alongside the universal update.
- Prefer high-resolution Pandora station artwork on every platform. Keep the TV image cache bounded.
- Switching between the desktop mini and full players hides the previous window without stopping playback.

## [1.4.9] - 2026-12-15

- Click the cover or live meter beside the MacBook camera to open the mini player centered underneath. Right-click for the app menu. Remove the separate song title, playback buttons and redundant app icon while the island is visible.
- While using the island, withhold Micro-Pandora’s system Now Playing card to avoid duplicate artwork. This also removes its Control Center track details and may affect system media keys.

## [1.4.8] - 2026-12-15

- On MacBooks with a camera cutout, show album artwork to its left and a live audio meter to its right while the menu bar is visible. Pausing settles the meter and stopping clears both sides. Other displays keep their usual menu bar.

## [1.4.7] - 2026-12-15

- Mac releases now use a consistent project signing identity. Keychain may ask once when moving from an older build. Canceling or denying access stops automatic retries.
- Route Mac menu bar Play, Pause and Next clicks to playback even when macOS sends the click to the surrounding status item.
- Choosing a station from the opening list now keeps the desktop drawer closed on Now Playing. Use Stations or S to open it again.

## [1.4.6] - 2026-12-15

- On launch with no station selected, show one full-width station list after restoring a session. Preserve the desktop drawer preference for Now Playing and later searches.
- Remove App launcher from Mac Preferences and use the space for account and theme settings.
- Use the main area for the opening station list on Fire TV and Android TV. Selecting a station returns focus to playback.

## [1.4.5] - 2026-12-15

- Keep the Mac menu bar icon, playback controls and track title in separate slots. Shorten the label on crowded displays and allow space beside the camera cutout. Hover for full track details.
- Position the mini player below the menu bar even when the bar normally hides.

## [1.4.4] - 2026-12-15

- Fix secure connections in the packaged Mac app so sign-in, Check connection and GitHub update checks work again.
- Open Preferences for sign-in when no Pandora session is available. Fire TV and Android TV focus the email field on their sign-in screen.
- Show a visible result for each manual update check on desktop and iPhone, including when the app is up to date. Background checks stay quiet when there is no update.

## [1.4.3] - 2026-12-15

- Windows now downloads verified updates in the background. Choose **Install and restart** in Preferences → App updates when you are ready. Extract the Windows ZIP once to upgrade from 1.4.2 or earlier.

## [1.4.2] - 2026-12-15

- Restore the native Windows title bar, minimize and maximize buttons, system menu and resizable window borders. Drag the title bar or unused toolbar space to move the player.
- Keep the in-player maximize button in sync with the Windows window state.

## [1.4.1] - 2026-12-15

- Add **Player** and **Stations** widgets to iPhone or CarPlay. On touchscreen systems you can control playback, rate a song or jump to one of your first three stations. Pins come first.
- The optional CarPlay app opens on **Player** with station shortcuts, album artwork and playback controls. It shares station order, pins and playback state with iPhone. A standalone icon requires Apple's CarPlay Audio entitlement.
- Apple system media controls hide duplicate track details. On iPhone, supported media controls can also send thumbs up and thumbs down.
- Prism carries the incoming white beam to the center of the glass. Eight colored rays meet there and stay connected across the front bevel in both the player and full screen.
- Fire TV and Android TV now draw the glass and beams in the same OpenGL pass to keep the rainbow visible through the exit face.

## [1.4.0] - 2026-12-15

- Stations follows the player palette on Omarchy Linux, Mac, Windows, iPhone, Fire TV and Android TV. Look for Pandora artwork in the station list, pinned favorites and search results.
- CarPlay shows available station images in its native list. Station order, lyrics, feedback, playback recovery and visualizer controls carry forward from 1.3.0.
- On TV the selection highlight and panel pick up album colors. Light and Dark remain available. Select a station to collapse the menu and focus Play/Pause.
- TV updates now recognize signed APKs on the main release channel. A matching TV release brings older installations onto 1.4.0.

## [1.3.0] - 2026-12-15

- Choose **Random** to shuffle all seven visualizers and switch every 30 seconds during playback.
- iPhone holds your place when service drops. Playback resumes on reconnect unless you pause, stop, change stations or sign out.
- Desktop and iPhone share station ordering, search and drag handles. CarPlay follows the iPhone station order and playback state.
- The optional CarPlay build adds native station browsing, lyrics, feedback and iPhone visualizer controls.
- Mac updates check the downloaded app’s identity and version and restore the previous app if macOS rejects the launch.

## [1.2.2] - 2026-12-15

Install updates directly from Preferences on Mac and Omarchy Linux. The Mac updater verifies the release archive, replaces the app, and relaunches it. The Omarchy updater applies the repository update from inside the player. Release notes remain available in the app.

Track details hide repeated values, such as an album name that is identical to the track title.
The iPhone lyrics and visualizer controls now sit centered together, with the visualizer selector using the player theme instead of a separate dark surface.
Visualizer audio capture now restarts cleanly after the iPhone returns from sleep or the background.

## [1.2.1] - 2026-12-15

The iPhone player gives album art, visualizers, lyrics, track details, and playback controls separate space across visualizer modes. Track details sit directly above the player, and station rows can be reordered from their drag handles without blocking list scrolling.

Use **Command+F** on Mac or **Ctrl+F** on other keyboard platforms to toggle full screen. Press **F** to find stations and **P** to open Preferences. The Preferences name and shortcuts are consistent across the standalone desktop, iPhone, and Fire TV players.

The iPhone build includes the native symbol visibility and media framework fixes needed to launch reliably. Desktop release archives and the Fire TV APK are built and packaged locally.

## [1.2.0] - 2026-12-15

Standalone desktop apps are now available for macOS and Windows, with the same player, station browser, lyrics, visualizers and settings as the Omarchy version. The Mac menu bar shows the current artist and song, and audio follows the system's default output when headphones connect. The mini player closes when you click elsewhere or press Escape.

The portable app also includes iPhone and Fire TV build targets. Fire TV uses the shared full player in landscape with remote controls; device builds require local signing or Android SDK setup.

## [1.1.1] - 2026-12-14

The mini player reconnects to playback services carried over from older plugin versions. If the service link is unavailable, its popup offers a direct route to the full player instead of remaining on a connection screen.

## [1.1.0] - 2026-12-14

Choose **Tired of this song** with the sleeping note to the left of Play/Pause. Both players now place Skip on the right and the two thumbs on the outside. The keyboard’s Media Stop key still releases the stream.

Echo’s 32 bars rise higher on strong beats. The lyric background fits the current and upcoming phrases. Lyrics clear at the end of the vocals and when the track changes, including when the next song has no synced lyrics.

[Starling](docs/layout.md#starling) replaces Reactor in the visualizer picker. Existing Reactor selections open the new flock automatically.

All seven visualizers have new artwork or rendering. Spectrum’s peak caps and Mirror’s folded ribbon make the current sound easier to follow. Echo carries its 32 live bars into ridges of sound history. Orbit adds a rotating storm and split dust rings, Starling brings the nearest birds into focus, Nebula gains a softly lit cloud edge, and Prism splits its white beam into eight rainbow rays. Each ray extends with its own frequency band and carries a traveling pulse when a note starts. Bass opens the warm end of the fan and treble opens the cool end.

Album-colored visualizers now keep their highlights within the local color family. Small cover accents stay near the middle. Loud chords spread the full Prism rainbow vertically.

Lyrics hold the current phrase in place, highlight recorded word cues and show the upcoming phrase in advance. They compensate for native audio buffering and preserve each recording’s saved timing adjustment.

The mini player groups the album cover and track details above larger playback controls. The full player has clearer station selection, grouped settings, and keyboard shortcuts organized by task.

Micro-Pandora retries a busy keyring at startup, recovers automatically when the keyring unlocks or the network comes up after boot, and checks ambiguous session failures before signing you out. **Keep me signed in** is on by default and saves your Pandora email and password in the desktop keyring so the player can renew expired sessions. Signing out removes the saved login.

Music keeps playing while the Omarchy shell restarts. The new bar reconnects to the existing audio stream within a 90-second window. Paused and stopped stations keep their state.

The player buffers more of the current song in memory and sends updates to the shell independently. A busy panel can catch up without holding up playback or media keys.

Micro-Pandora requests high quality when available. Settings shows the current song’s bitrate and the active output format when the system reports them.

## [1.0.3] - 2026-12-13

**Your keyboard can control Micro-Pandora again.** Choose a station, hide the player and use **Play/Pause** or **Next** from another window. Omarchy can also show the song, artist and album art.

- Press **Alt+Play** if your keyboard has no Next key. If another app gets the command, use **Shift+Play** to switch media sources.
- Volume and mute keys control desktop audio. In the player, **Ctrl+Up**, **Ctrl+Down** and **M** change just Micro-Pandora’s volume.
- Next respects Pandora’s skip limits. A denied skip leaves the current song playing.

### Update an existing installation

```bash
omarchy plugin update io.github.micro23.micro-pandora
```

If the previous player is still running, use `omarchy restart shell` when ready to interrupt playback, then pick a station. No extra packages are needed on stock Omarchy. [Keyboard shortcuts](docs/keyboard.md) · [Install guide](docs/install.md)

## [1.0.2] - 2026-12-13

The new Marketplace preview shows the mini player and full player side by side, with close-ups of synced lyrics, Orbit, Echo, and Spectrum. The expanded description explains how to open both players, create stations, pin favorites, and match the colors to your desktop.

[Copy the install command](https://micro23.github.io/Micro-Pandora/#install) or paste it into an Omarchy terminal.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Playback, sign-in, and package requirements are unchanged from 1.0.1. [See all seven visualizers](docs/layout.md#screenshots) · [Update an existing install](docs/install.md#app-updates)

## [1.0.1] - 2026-12-12

Fixed a problem where pressing **Next** could return HTTP 403 while songs still advanced normally at the end.

- Station playback now sends Next through the signed-in Pandora session with the current station, device, track index and elapsed time. The player waits for Pandora to confirm the next track.
- A rejected skip leaves the current song playing. Ads, track restrictions and Pandora’s skip limits still apply.
- If Pandora acknowledges the skip without including the song, the player reads the current track once. A second click for the old track cannot skip the next one.

### Update an existing installation

```bash
omarchy plugin update io.github.micro23.micro-pandora
```

If the previous player is still running, use `omarchy restart shell` when ready to interrupt playback, then choose a station. [Install guide](docs/install.md) · [Playback help](docs/troubleshooting.md)

## [1.0.0] - 2026-12-12

Micro-Pandora now signs in to Pandora and plays stations directly from the Omarchy bar. Install on stock Omarchy with one command.

```bash
omarchy plugin add https://github.com/micro23/Micro-Pandora.git --enable
```

Already installed from GitHub? Run `omarchy plugin update io.github.micro23.micro-pandora`. If you previously used an external player, open Settings and sign in once. The old source selector, external player controls, pairing services, and custom installers have been removed.

### Listening

- Search, create, and pin stations. Access Settings from the top right even with the sidebar open, or from the bottom of the station list.
- Use Next in either player, scroll down over the bar, or press Ctrl+Right. A denied skip leaves the current song playing and explains the limit.
- Pause, stop, rate, adjust volume, and mute from the player. Choose album colors or the live Omarchy palette.
- Follow timed lyrics, adjust individual tracks in 50 ms steps, or choose one of seven visualizers. Turning visuals off stops the audio monitor.
- Manage the launcher shortcut, saved Pandora session, lyrics lookups, and automatic GitHub release checks in Settings.

[Player screenshots](docs/layout.md#screenshots) · [Account and privacy](docs/native-sign-in.md) · [Update guide](docs/install.md#app-updates)

## Previous versions

[Release history through 0.13.0](https://github.com/micro23/Micro-Pandora/blob/v0.13.0/CHANGELOG.md)
