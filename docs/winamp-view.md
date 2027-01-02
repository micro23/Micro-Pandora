# Winamp View preview

Select **Settings → Theme → Winamp View**. On TV, keep the Theme row highlighted and press Left or Right to open the skin browser. Up and Down preview the adjacent look. Left and Right jump ten places. OK saves the displayed skin and Back cancels. Touching a name selects it immediately. The station and playback session stay in the player during a skin change.

On desktop and phone, open **Skin** in player settings. Search the 74 looks by name or browse the list. The preview shows the current track and leaves playback controls disabled. **Apply skin** saves the selection. **Cancel** keeps the previous skin.

On desktop, click **SKINS** in the playlist, **Options → Skins** in Modern or **Menu → Skins** in other looks. Press **⌘K** on Mac or **Ctrl+K** on Windows and Linux to open the same list while playing. Type to filter, then use the arrows or click a name to preview it on the player and playlist. **Enter** or **Apply skin** saves the look. **Escape** or **Cancel** restores the previous skin. The sample player discards its settings when you quit.

## Desktop preview with Pandora sign-in

**Winamp Session** starts in Winamp Modern and opens the normal Pandora sign-in form. After sign-in, use Play on a station in the Playlist Editor. The full library returns to the player when playback starts. With Auto-hide stations off, the playlist stays docked when there is room.

**Ratings, skips and station edits affect your real Pandora account.** The temporary profile separates local files from Micro-Pandora. Winamp Session does not read the regular player's saved login or save a new one. Use Sign out for an explicit Pandora logout. Quitting discards the temporary local profile, including its skin choice and pins. As with any temporary directory, abnormal termination can leave cached files behind. Automatic updates are disabled. Use the silent sample below to explore without a Pandora account.

- On the development Mac, open `build/Winamp Session.command`.
- On Linux x64, extract `build/Winamp-Session-Linux-x64.tar.gz` and run `Winamp-Session/Winamp-Session`.
- On Windows x64, extract `build/Winamp-Session-Windows-x64.zip` and open `Winamp Session.cmd` in the extracted folder.

These are local test builds. Keep them off the release feeds. Stage with the portable Python requirements in `build/preview-python`. The optional Windows target reuses the runtime and equalizer from `build/Winamp-Preview-Windows-x64.zip`. Build the Linux target on Linux x64 with a C compiler.

```sh
python portable/package_winamp_session.py
python -B build/winamp-session/session_player.py --smoke-test
python -B portable/check_winamp_session.py
```

The last check uses an offline login fixture and muted audio through the desktop bridge. It verifies that selecting a station opens the player, signing out clears the library and the temporary profile disappears. Use `python portable/package_winamp_session.py linux` or `python portable/package_winamp_session.py windows` to create an archive.

## Interactive sample player

Run these commands in the portable Python build environment. Close the sample window to discard its settings. Playback is muted. The playlist uses fictional stations and drives the player and spectrum analyzer with local test data.

```sh
python portable/stage.py
python portable/winamp_demo.py
python portable/winamp_demo.py --phone
python portable/winamp_demo.py --phone --wide
```

Add `--verify` to exercise the default controls automatically and exit. Desktop starts with Modern. The phone previews start with Mixtape. Choose a skin in settings or use `--skin 0` for Classic.

## Previous station

In the desktop player and its phone-sized sample, the Previous button switches back to the most recently played station still in the current library. On desktop you can also press **Z** or select **Previous station** from the Play menu. The button dims while a station starts and when no previous station is available. Pandora chooses the track when the station starts. **PL** still opens the playlist.

## Desktop player shortcuts

In Winamp Now Playing, press **Alt+F** for the main menu, **Alt+O** for Options or **Alt+3** for track information. **Ctrl+D** switches between 200% and your previous scale, including Fit. **Ctrl+T** switches between elapsed and remaining time when the duration is known. On Mac use Option for Alt and Command for Ctrl. **Ctrl+P** still pins or unpins the highlighted station.

## Sizing

On desktop, open the menu and choose **Scaling**. Fit uses the available viewport. Fixed sizes from 100% to 300% shrink when space is limited. Modern can widen the display and progress bar independently of the round controls. Double-click the Modern title bar for Windowshade. The minus button minimizes the desktop window. With the station playlist open, taller windows dock the editor below the player when space permits. Wide windows keep it alongside the player.

On phone, the player and station list stack in portrait and sit side by side in widescreen. The playlist title bar contains the menu and the station library shortcut. Expand a visualizer to use the whole stage. In a small window or with live lyrics, open the playlist on demand. The player uses the original slider tracks and knobs. Drag a volume slider along its axis, or turn a knob around its center. Playback progress is read-only.

## Player controls

Winamp View uses the skin for playback. The standard player footer is hidden. During signed-in Pandora playback on TV, press Menu to reach the skin picker, visualizers, lyrics, ratings, snooze and settings. Use Left and Right to move between Play and Skip. Up from Play reveals navigation. Pin a station in the playlist. The skin display scrolls long credits. Down from Play expands the visualizer.

The station drawer and opening library use the playlist editor. Station numbers follow the displayed order. The play or pause symbol marks the current station independently of the highlighted row. On TV, use Up and Down to select a station and OK to play it. Use Menu to pin from the opening list or Left to pin from the drawer.

On desktop, click the small meter to switch between bars and a spectrum trace. Right-click it or choose **Visualization → Analyzer options** for Normal, Fire, Line, thin bands and peaks. The trace connects live frequency levels. The engine does not expose raw waveform samples to the theme. These display choices last for the session. Turning off just the analyzer leaves the full effects menu available through VIS or Visualizer.

Normal playback shows only the skin meter. Choose **Visualizer** and an effect to view it in place of the skin. Use Back on TV, tap the effect on phone or click it on desktop to return. Off disables the meter too.

On desktop and phone, PL opens the station playlist. The menu in the upper left contains the extra actions. On desktop, use **Add**, **Find**, **Pin** and **Skins** at the foot of the playlist. Pin applies to the playing station. Right-click a station row to pin or unpin that station.

In the desktop Winamp player, click a playlist row to select it. Double-click or press **Enter** to play. **File** offers Find and Add. **Playlist** plays the selection or collapses the editor. **Sort** changes the order within pinned and unpinned groups for this view only. **Help** opens shortcuts and track information.

Double-click the Playlist Editor title or press **Alt+W** (**Option+W** on Mac) to leave just a strip showing the station number and name. Double-click the name, press the shortcut again or use the square button to restore the list. The player’s own Windowshade operates independently.

On Modern desktop, **File** opens station actions. **Play** lists the available transport controls. **Options** changes title scrolling, elapsed or remaining time, scaling and effects. **View** opens the playlist, configuration drawer, lyrics and fullscreen commands. **Info** shows the track details on demand. Click the elapsed clock to switch its display. The clock and title scrolling choices apply for the window session.

With the desktop player active, X plays, C pauses, V stops, B skips and J opens station search. M toggles mute. The normal theme keeps its visualizer shortcut.

Choose **Windowshade** from the signed-in player menu to replace the normal face with the compact strip defined by the same skin. Choose **Restore player** to expand it. Both sizes use the same playback state. On TV, Windowshade docks above the full-width playlist when stations are open. The list adjusts to the height of each skin and reserves room for lyrics. With stations hidden, the compact strip sits in the center of the screen. Restoring the player brings back the side playlist. The compact state resets when leaving the theme. On Android and Fire TV, use the skin’s Previous button, a media Previous key or the signed-in Winamp menu’s **Previous station** command to switch back. Only confirmed stations still in the same account’s library qualify. Personal music keeps its existing navigation. Rewind still opens the station list in signed-in playback and the equalizer in the silent TV demo. On Fire TV, Stop follows the existing media-stop behavior and pauses the stream.

## TV player volume

During playback, open **Menu** and highlight **Volume**. Left and Right change the player level by five percentage points. OK mutes or restores the last nonzero level. Back closes the menu. On a touchscreen, tap the skin’s volume control to open the volume panel. Skins with dedicated mute, louder or quieter buttons also support direct taps.

The setting belongs to this playback session and follows track and skin changes. The TV's own volume and remote volume keys work as usual. Leaving Winamp View with the level below 100% pauses playback before resetting the player level. The sample station demo is silent.

## Desktop equalizer

Open **EQ**, **Config** or **Menu → Equalizer**. Switch **OFF** to **ON** to engage the filter. Choose Flat, Rock, Pop, Classical, Dance, Live or Bass. Adjust the preamp, ten bands and stereo balance. Double-click a slider to center it. Reset clears every adjustment. Closing the drawer keeps the sound settings active. Changing themes disables processing.

The standalone desktop build uses Qt decoding and a player-local 48 kHz stereo output. Unsupported devices and stalled output return to the original playback path. On Linux install a C compiler before staging. Windows packaging uses the pinned Zig toolchain. After staging run `python portable/check_winamp_eq.py` and `python portable/winamp_demo.py --verify` on a Mac with a 48 kHz stereo output. The demo keeps playback muted.

## TV equalizer

Open **Menu → Equalizer** during playback. Select **EQ** to switch processing on or off. Move between controls with Left and Right. Use Up and Down to adjust a band or cycle presets. OK resets one slider to zero. Reset returns the entire curve to Flat. Back closes the panel. Touch users can tap or drag on a slider.

EQ starts off and follows the current Winamp View session across track changes. It resets on theme exit or sign-out. The ten source frequencies and seven presets come from Audio.swift and Commands.swift. Android exposes different center frequencies depending on the device. The player averages the controls nearest each device band on a logarithmic frequency scale. For bands between those groups, it interpolates the curve. It adds the preamp offset and clamps the result to the device range. This is an approximation of the source filters. The status shows how many bands the output supports. An unavailable effect leaves playback alone. The silent demo displays controls only.

## Fire TV test package

The separate **Winamp Preview** package uses `org.micro23.micropandora.winamp`, its own preferences and a separate file provider. Its updater is disabled. Do not publish this package to the player update feed.

The preview starts with silent sample content. Press **Menu → Skins** to browse skins. File lists sample stations. Play, Options and View open the player controls. Track information shows credits on demand. Fast Forward switches between the full and compact player. Rewind opens the silent equalizer preview. Up and Down select sample stations. Right cycles effects. Left switches the player clock if visible or cycles effects backwards. OK toggles the expanded visualization. Play/Pause freezes the demo clock. Back exits the expanded view, then opens the separate sign-in screen. Use **Winamp demo** on that screen to return to the samples. The demo key mapping applies only to the samples.

Use the normal TV build dependencies and externally provisioned signing configuration described in the portable setup guide. From the repository root run

```sh
python3 scripts/winamp_preview.py
bash build/preview/portable/tv/build.sh
python3 portable/signing_check.py --apk build/preview/portable/tv/build/armeabi-v7a/tv.apk
```

Staging copies the TV sources to an ignored directory and validates the source substitutions. The staged build targets the Fire TV's 32-bit app runtime. Check the package ID and installed preview signature before replacing a preview. Verify the target serial before installing.

## Skin data and behavior

The catalog comes from [peiris/winamp](https://github.com/peiris/winamp/tree/40e8c16558cbb217802b66fa6f2ab92a7d53221d). The 74 choices include Classic, 40 bundled skins, 32 Modern color presets and the default Modern look. Modern uses a portable drawing of the Swift layout, with separate display, slider and transport layers. The default Modern look is last so existing saved selections keep their indices. The source license is in `qml-1.1.1/winamp/LICENSE.txt`. To regenerate the assets with PySide6, run `python3 scripts/winamp_catalog.py /path/to/winamp` against that revision.

The catalog stores individual artwork layers, button states, normalized frames, label fields and color roles. The Java and QML players supply current metadata, transport state, meters and artwork. They interpret a subset of skin actions. They do not execute skin scripts or load the source app's audio engine. Some controls remain decorative, including unsupported Pandora transport operations. Standalone desktop and TV builds have their own equalizers. Phone and shell-only players show EQ as unavailable.

The TV activity tests cover skin selection, preview cancellation, persistence, display contrast and playback targets. The Qt player check accepts `--winamp` for switching and restoring the original theme. Run tests with fixture accounts and keep captures and personal data outside source control.


## Local Windows and Linux previews

Use a Python 3.12 environment with the pinned portable requirements. Build on x86-64 Linux for the Linux preview. The Windows preview uses the compact runtime and DLL generated by the Windows cross-build.

```sh
python portable/package_winamp_demo.py linux
python portable/windows.py
python portable/package_winamp_demo.py windows
```

The sample archives are `build/Winamp-Preview-Linux-x64.tar.gz` and `build/Winamp-Preview-Windows-x64.zip`. Extract the entire archive. Open Winamp-Preview on Linux or Winamp-Preview.exe on Windows. In Wine, open **OpenGL Preview.cmd** if the default renderer stays on the loading screen. This option only changes the renderer for this launch. Each uses muted sample content and resets when you exit. Click the player’s own close button to exit. These local test packages are unsigned and must stay off the update feed.

To exercise the extracted player and save captures, run `./Winamp-Preview --verify --wide` on Linux or `runtime\python.exe -B app\winamp_demo.py --verify --wide` on Windows from the extracted folder. Verification requires a stereo output device. A virtual 48 kHz sink works for headless Linux tests.

## Android phone preview

Use **Winamp-Phone-Menus.apk** on ARM Android phones running Android 7 or later. Its package ID is the same as the TV **Winamp Preview** test app. It is separate from Micro-Pandora. Keep it off the TV update feed and install it only on a test phone.

Open **Winamp Preview** for silent sample stations. Tap the skin’s menu icon for the skin list. Use the skin buttons for playback, playlist visibility and Windowshade. The lower bar fills in missing shortcuts. Tap VIS to enter the expanded visualizer. Tap the effect name to cycle the sample effects and tap Player to return. Tap Sign In to leave the sample session. The real station library uses the same Winamp layout after signing in. The preview retains the TV station-management screen and non-Winamp themes.

The phone and TV previews use the selected skin for sign-in, startup and retry. The form uses one column in portrait and two columns when at least 610 dp are available. It reuses the native text fields and scrolls when the keyboard reduces the available space. **Keep me signed in** is checked by default, following the Android player preference. Uncheck it to avoid saving the password. A session token can still be saved until you sign out or the token expires. The separate preview uses its own saved sign-in. Ratings and changes to Pandora stations apply to your account.

Generate this separate target from the public checkout with the TV build environment. The regular TV target stays in landscape.

```sh
python3 scripts/winamp_preview.py --phone
bash build/preview-phone/portable/tv/build.sh --unsigned
bash scripts/check_winamp_phone.sh
```

The phone tests run the staged Android activity under Robolectric API 30. They mount the generated APK for its artwork and fonts and use local samples and simulated library state. Use the project's original signing setup to make an installable test APK. Do not distribute the unsigned APK.

### Fire TV remote regression test

Run these commands in the same Android build environment to exercise the silent TV preview.

```sh
python3 scripts/winamp_preview.py
bash build/preview/portable/tv/build.sh --unsigned
bash scripts/check_winamp_phone.sh --tv
```

Pass an absolute APK path after `--tv` to check the packaged assets of a signed preview. The test runs staged Java code with those assets, sends keys to the player and skin dialog, and waits for the selected layers to load. It writes 1080p renders of the player, Windowshade and equalizer to `build/bedroom-*.png`. These images use sample data from Robolectric. They do not capture a household TV.

In the signed-in Android player, Find, Add, station confirmation, section and local radio choices, rename and removal use the current playlist colors. Android still handles the keyboard and checked rows. The removal prompt initially highlights Cancel. The silent sample session does not add, rename or remove Pandora stations.

Both Android preview suites exercise prompts with a simulated signed-in library. They check keyboard submission, empty search validation, the selected section and Cancel focus without submitting station mutations. The section and local radio pickers share a renderer. The tests open the section picker without requesting real local radio areas.

Both preview tests open the native account page without sending credentials. They verify the secure-window flag, password masking, input state, empty submission, palette contrast, and control bounds. The phone test remeasures the same fields in portrait, widescreen and a reduced viewport with simulated keyboard insets. Test captures only contain empty inputs.
