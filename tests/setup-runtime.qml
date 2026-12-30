import QtQuick
import QtTest
import Quickshell
import QtCore as Core

ShellRoot {
  id: root
  property var service
  property var panel
  property int phase: 0
  property int loginStep: 0
  property int mediaStep: 0
  property bool addSubmitted: false
  TestEvent { id: pointer }
  TestResult { id: events }
  QtObject {
    id: mini
    property bool miniPlayerEnabled: true
    property bool opened: false
    function thisScreenName() { return "" }
    function openMiniPopup() { opened = true }
  }
  function playerControl(name) {
    const win = Array.from(panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem)
    // Popup overlays sit above Quickshell's window content.
    return find(win.contentItem.Window.window.contentItem, name)
  }
  function clickSetting(name) {
    const settings = playerControl("playerSettings")
    const item = playerControl(name)
    check(settings && item, "Missing setting " + name)
    // The form moves when the asynchronous backend makes sign-in available.
    check(events.waitForPolish(item.Window.window, 2000), "Settings layout did not settle")
    const y = item.mapToItem(settings.contentItem, 0, item.height / 2).y
    settings.contentY = Math.max(0, Math.min(settings.contentHeight - settings.height, y - settings.height / 2))
    click(name)
  }
  function click(name) {
    const item = playerControl(name)
    check(item && item.visible && item.enabled && pointer.mouseClick(item, item.width / 2, item.height / 2,
          Qt.LeftButton, Qt.NoModifier, 0), "Cannot click " + name)
  }
  readonly property bool upgrade: Quickshell.env("MICRO_PANDORA_UPGRADE") === "1"
  Core.Settings {
    id: oldPreferences
    location: Qt.resolvedUrl("file://" + Quickshell.stateDir + "/micro-pandora-view.ini")
    category: "Player"
  }
  function checkSettings() {
    for (const name of ["pithosAccount", "playbackSetup", "checkPlaybackSourcesButton",
                        "playbackSource_pithos", "playbackSource_pandora", "playlistManager"])
      check(!playerControl(name), "Retired playback setting remains in the player: " + name)
  }
  function key(code, modifiers = Qt.NoModifier) {
    check(pointer.keyClick(code, modifiers, 0), "Failed to send shortcut " + code)
  }

  function find(item, name) {
    if (item.objectName === name) return item
    for (const child of item.children) {
      const found = find(child, name)
      if (found) return found
    }
    return null
  }

  function load(name, properties) {
    const type = Qt.createComponent("file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/" + name + ".qml")
    check(type.status === Component.Ready, type.errorString())
    return type.createObject(null, properties)
  }
  function check(ok, detail) { if (!ok) throw new Error(detail) }

  Timer {
    interval: 120
    running: true
    repeat: true
    // QtTest keyClick can process another timer tick during the current step.
    property bool executing: false
    onTriggered: {
      if (executing) return
      executing = true
      try {
        if (root.phase === 0) {
          if (root.upgrade) {
            oldPreferences.setValue("backendPreference", "pithos")
            oldPreferences.setValue("sidebarCollapsed", true)
            oldPreferences.sync()
          }
          root.service = root.load("Service", {})
          root.check(root.service.stationSidebarCollapsed === root.upgrade,
                     "Read the existing view preferences on upgrade")
          root.service.updater.automaticChecks = false
          root.service.manifest = { version: "1.0.0" }
          root.service.registerPlayerSurface(mini)
          root.panel = root.load("Panel", {service: root.service})
          root.panel.open("{}")
        } else if (root.phase === 1) {
          const backend = root.service.nativeBackend
          if (!backend || !backend.ready || backend.restoring) return
          root.check(!root.service.connected, "Start signed out on both clean installs and upgrades")
          root.checkSettings()
          if (root.loginStep === 2 && backend.pairing) return
          root.check(root.panel.currentTab === "setup" && !backend.pairing, "Open the sign-in form without logging in")
          const content = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem).contentItem
          const email = root.find(content, "nativeEmailField")
          const password = root.find(content, "nativePasswordField")
          const remember = root.find(content, "nativeKeepSignedIn")
          const submit = root.find(content, "nativeSignInButton")
          root.check(email && email.visible && password && password.visible && password.echoMode === TextInput.Password,
                     "Show the email and masked password fields")
          const checkButton = root.find(content, "checkPandoraConnectionButton")
          root.check(submit && submit.visible && !submit.enabled && !backend.login("", ""), "Require credentials for direct login")
          if (root.loginStep === 0) {
            root.check(remember && remember.visible && remember.checked, "Automatic sign-in starts enabled")
            root.check(checkButton && checkButton.visible && checkButton.enabled, "Check connection without credentials")
            root.clickSetting("checkPandoraConnectionButton")
            root.check(!backend.pairing && ((backend.checkingConnection && !checkButton.enabled) || backend.connectionChecked),
                       "Connection check must not start authentication")
            root.loginStep++
            return
          }
          if (root.loginStep === 1) {
            if (backend.checkingConnection) return
            root.check(backend.connectionChecked && !backend.error && !backend.snapshot.connected,
                       "Public handshake does not sign in")
            email.text = " listener@example.invalid "
            password.text = "rejected-fixture"
            root.clickSetting("nativeSignInButton")
            root.check(!backend.connectionChecked && !password.text, "Clear connection status and password")
            root.loginStep++
            return
          }
          root.check(backend.error.includes("extra verification") && !password.text && checkButton.enabled,
                     "Stay signed out and display the verification failure without retrying")
          password.text = "fixture-password"
          root.clickSetting("nativeKeepSignedIn")
          root.check(!remember.checked, "Allow turning automatic sign-in off")
          root.clickSetting("nativeKeepSignedIn")
          root.check(remember.checked, "Allow keeping automatic sign-in on")
          root.check(submit.enabled, "Complete credentials should enable sign-in")
          root.clickSetting("nativeSignInButton")
          root.check(password.text === "" && !submit.enabled, "Clear the password immediately and prevent duplicate submission")
        } else if (root.phase === 2) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (!root.service.connected || !root.service.stations.length) return
          root.check(backend.snapshot.keepSignedIn === root.upgrade && backend.resumeAllowed === root.upgrade,
                     "Enable automatic sign-in only when the keyring saved the login")
          root.check(!backend.pairing && root.panel.currentTab === "stations" &&
                     root.panel.launchStations && root.playerControl("launchDeck").visible &&
                     root.service.stations[0].name === "Fixture radio", "Load the station library after in-app sign-in")
          root.panel.closeSearch()
          root.panel.selectVisualizer(0)
          root.service.lyricsOn = false
          root.service.stationSidebarCollapsed = false
          root.click("showMiniButton")
          root.check(mini.opened, "Show mini player selects the registered bar widget")
          mini.miniPlayerEnabled = false
          root.check(!root.playerControl("showMiniButton").enabled, "Disable mini control when the widget is unavailable")
          root.click("fullscreenButton")
          root.check(root.playerControl("fullscreenButton").fullscreen, "Enter fullscreen")
          root.click("showShortcutsButton")
          root.check(root.panel.shortcutHelpOpen, "Open help from the header")
          root.check(pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0) && !root.panel.shortcutHelpOpen,
                     "Return from shortcuts")
          root.panel.focusSearch()
        } else if (root.phase === 3) {
          if (!root.playerControl("launchPin_0") || root.service.currentPins.state === "loading") return
          root.click("fullscreenButton")
          root.check(!root.playerControl("fullscreenButton").fullscreen, "Leave fullscreen")
          // Fullscreen uses Qt. Exercise the separate Hyprland layout requests.
          root.service.setWindowTiled(true)
          root.click("launchPin_0")
          root.check(root.service.pinnedStations.length === 1, "Pin a station")
        } else if (root.phase === 4) {
          root.check(!root.service.commandError, root.service.commandError)
          if (!root.service.currentPins.pins.length) return
          root.click("launchPin_0")
          root.check(root.service.pinnedStations.length === 0, "Unpin a station")
        } else if (root.phase === 5) {
          root.check(!root.service.commandError, root.service.commandError)
          if (root.service.currentPins.pins.length) return
          root.service.setWindowTiled(false)
          root.click("launchCardBody_0")
          root.check(root.panel.currentTab === "stations" && !!root.service.pendingStationPick,
                     "Keep the station library open while playback starts")
        } else if (root.phase === 6) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (!root.service.playing || root.service.positionSeconds !== 1.25 || !root.service.artUrl) return
          root.check(root.panel.currentTab === "nowplaying" && root.panel.sidebarCollapsed,
                     "Hide the library and sidebar once the station is playing")
          const spectrum = root.playerControl("playerVisualizer")
          if (spectrum.monitor !== "headphones.monitor 100" || !spectrum.levels.some(level => level > 0.1)) return
          root.check(root.service.title === "Fixture song" && root.service.stationName === "Fixture radio" &&
                     root.service.artist === "Fixture artist" && root.service.album === "Fixture album" &&
                     root.service.lengthSeconds === 120, "Direct playback uses the selected station and track")
          root.check(root.service.artUrl.startsWith("file://") && root.service.backdropUrl.startsWith("file://") &&
                     !!root.service.artPalette.background, "The player renders local cover art and album colors")
          root.check(/^Micro-Pandora [a-f0-9]{32}$/.test(root.service.nativeAudioStream),
                     "The visualizer follows only the native audio stream")
          root.click("stationSidebarToggle")
          root.check(!root.panel.sidebarCollapsed, "Reopen stations after automatic dismissal")
          root.service.refreshLibrary()
        } else if (root.phase === 7) {
          root.check(!root.service.nativeBackend.error, root.service.nativeBackend.error)
          if (root.service.stations.length < 2) return
          root.check(root.service.playing && root.service.stations[1].name === "Refreshed station",
                     "Native library refresh preserves playback")
          if (!root.service.volumeSupported) return
          root.click("playerMuteButton")
        } else if (root.phase === 8) {
          if (root.service.volume !== 0) return
          root.click("playerMuteButton")
        } else if (root.phase === 9) {
          if (root.service.volume !== 0.5) return
          root.key(Qt.Key_M)
        } else if (root.phase === 10) {
          if (root.service.volume !== 0) return
          root.check(root.playerControl("playerMuteButton").tooltipText === "Unmute", "Muted stream offers Unmute")
          root.key(Qt.Key_M)
        } else if (root.phase === 11) {
          if (root.service.volume !== 0.5) return
          root.key(Qt.Key_Up, Qt.ControlModifier)
        } else if (root.phase === 12) {
          if (Math.abs(root.service.volume - 0.55) > 0.001) return
          root.key(Qt.Key_Down, Qt.ControlModifier)
        } else if (root.phase === 13) {
          if (root.service.volume !== 0.5) return
          root.key(Qt.Key_Space)
        } else if (root.phase === 14) {
          root.check(root.service.volume === 0.5, "Space must not mute the stream after clicking Mute")
          if (root.service.playing) return
          root.check(root.service.connected && root.service.positionSeconds === 1.25 &&
                     root.playerControl("playerPlayButton").tooltipText === "Play", "Pause preserves playback position")
          root.key(Qt.Key_Space)
        } else if (root.phase === 15) {
          if (!root.service.playing) return
          root.click("playerPlayButton")
        } else if (root.phase === 16) {
          if (root.service.playing) return
          root.click("playerPlayButton")
        } else if (root.phase === 17) {
          if (!root.service.playing) return
          root.check(!root.service.nativeBackend.error, root.service.nativeBackend.error)
          root.service.lyricsOn = true
          root.click("playerThumbUpButton")
        } else if (root.phase === 18) {
          if (!root.service.loved) return
          root.click("playerThumbUpButton")
        } else if (root.phase === 19) {
          if (root.service.loved) return
          root.click("playerThumbDownButton")
        } else if (root.phase === 20) {
          if (!root.service.thumbedDown) return
          root.click("playerThumbDownButton")
        } else if (root.phase === 21) {
          if (root.service.thumbedDown) return
          if (!root.playerControl("playerLyrics").visible) return
          const snooze = root.playerControl("playerSnoozeButton")
          const play = root.playerControl("playerPlayButton")
          const next = root.playerControl("playerNextButton")
          const leftGap = play.mapToItem(snooze, 0, 0).x - snooze.width
          const rightGap = next.mapToItem(play, 0, 0).x - play.width
          root.check(snooze.enabled && leftGap > 0 && Math.abs(leftGap - rightGap) < 1,
                     "Snooze and Next flank Play with matching gaps")
          if (root.mediaStep === 0) {
            root.key(Qt.Key_MediaPause)
            root.mediaStep++
            return
          }
          if (root.mediaStep === 1) {
            if (root.service.playing) return
            root.key(Qt.Key_MediaPlay)
            root.mediaStep++
            return
          }
          if (!root.service.playing) return
          root.key(Qt.Key_Right, Qt.ControlModifier)
        } else if (root.phase === 22) {
          if (!root.service.nativeBackend.error) return
          root.check(root.service.playing && root.service.title === "Fixture song"
                     && root.playerControl("playbackErrorBanner").visible
                     && root.panel.playbackError === "Pandora declined this skip.",
                     "A failed skip keeps the current track and displays the reason over the visualizer")
          if (root.upgrade) root.click("playerSnoozeButton")
          else root.click("playerNextButton")
        } else if (root.phase === 23) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (!root.service.playing || root.service.title !== "Second song") return
          root.check(!root.playerControl("playerLyrics").visible && !root.service.lyricLines.length,
                     "the previous song disappears before and after an empty lyric lookup")
          if (root.service.lyricState === "loading") return
          root.check(root.service.lyricState === "none", "a song without lyrics leaves the stage clear")
          root.service.lyricsOn = false
          root.check(!root.playerControl("playerNextButton").enabled && !root.service.canGoNext,
                     "Respect the next track’s skip restriction")
          root.check(root.playerControl("playerNextButton").tooltipText.includes("Pandora") &&
                     !root.playerControl("playerThumbUpButton").enabled, "Explain unavailable skip and respect feedback limits")
          root.key(Qt.Key_MediaNext)
          root.check(!root.playerControl("playerSnoozeButton").enabled && !root.playerControl("playerStopButton"),
                     "Restricted songs disable snooze and Stop is available by media key only")
          root.key(Qt.Key_MediaStop)
        } else if (root.phase === 24) {
          if (root.service.playing || root.service.title) return
          root.click("playerPlayButton")
        } else if (root.phase === 25) {
          if (!root.service.playing || root.service.title !== "Fixture song") return
          // Resuming after Media Stop restores the drawer with a width
          // animation. Wait until the button is inside the clipped viewport.
          const addButton = root.playerControl("addStationSidebarButton")
          const drawer = root.playerControl("stationSidebar")
          if (addButton.mapToItem(drawer, addButton.width, 0).x > drawer.width) return
          root.click("addStationSidebarButton")
        } else if (root.phase === 26) {
          root.check(root.panel.pandoraStationHelpOpen && root.panel.currentTab === "nowplaying",
                     "The drawer opens station discovery without replacing playback")
          root.panel.windowsBack()
          root.service.autoHideStations = false
          root.panel.focusSearch()
        } else if (root.phase === 27) {
          if (!root.panel.pandoraStationHelpOpen) {
            root.check(root.panel.stationMode === "library" && root.service.playing,
                       "Cancel keeps playback and the saved-station library")
            root.click("addStationTabButton")
            return
          }
          const query = root.playerControl("pandoraStationQuery")
          root.check(query && query.visible, "Add station opens an in-app catalog search")
          query.text = "Indie"
          root.click("pandoraStationSearch")
        } else if (root.phase === 28) {
          root.check(!root.service.musicSearchError, root.service.musicSearchError)
          if (!root.addSubmitted) {
            // Live matches can arrive before the simulated Pandora catalog.
            // Only the exact fixture result is safe to create and play.
            const index = root.service.musicSearchResults.findIndex(row => row.musicId === "SF:mcG123")
            if (index < 0) return
            const results = root.playerControl("pandoraStationResults")
            results.positionViewAtIndex(index, ListView.Contain)
            const result = root.playerControl("pandoraStationResult" + index)
            if (!result || !result.visible) return
            root.check(root.service.title === "Fixture song" && root.service.playing,
                       "Catalog search does not change playback")
            root.click("pandoraStationResult" + index)
            root.check(root.service.musicSearchResults[results.currentIndex]?.musicId === "SF:mcG123",
                       "Create exactly the fixture Pandora station")
            root.click("pandoraStationCreate")
            root.addSubmitted = true
            return
          }
          root.check(!root.service.createStationError, root.service.createStationError)
          if (root.service.creatingStation || !root.service.playing || root.service.title !== "Indie song") return
          root.check(!root.panel.pandoraStationHelpOpen && root.service.stationName === "Indie radio"
                     && root.service.stations.some(s => s.name === "Indie radio"),
                     "Confirm the new station in the library and play it")
          root.check(root.panel.currentTab === "stations" && !root.panel.sidebarCollapsed,
                     "Keep stations open during playback when automatic dismissal is off")
          root.click("headerPreferencesButton")
        } else if (root.phase === 29) {
          root.check(root.panel.currentTab === "setup", "Settings opens from search")
          root.checkSettings()
          const quality = root.playerControl("playbackQuality")
          root.check(quality && quality.visible && quality.text.includes("192 kbps"), "Display actual Pandora bitrate")
          root.check(quality.text.includes("1.2 s"), "Display the longest decoder gap on the current track")
          if (!quality.text.includes("SBC-XQ · 44.1 kHz")) return
          root.clickSetting("registerLauncherButton")
        } else if (root.phase === 30) {
          if (root.service.account.registeringLauncher || !root.service.account.message) return
          root.check(root.playerControl("launcherStatus").visible && !root.service.account.failed,
                     "Launcher result " + root.service.account.message)
          root.clickSetting("settingsLyricsButton")
          root.check(root.service.lyricsOn, "Enable lyrics from settings")
          root.clickSetting("settingsLyricsButton")
          root.check(!root.service.lyricsOn, "Disable lyrics from settings")
          root.clickSetting("automaticUpdatesButton")
          root.check(root.service.updater.automaticChecks, "Enable automatic release checks")
          root.clickSetting("automaticUpdatesButton")
          root.check(!root.service.updater.automaticChecks, "Disable automatic release checks")
          root.clickSetting("checkUpdatesButton")
        } else if (root.phase === 31) {
          if (root.service.updater.busy || (!root.service.updater.failed && !root.service.updater.latestVersion)) return
          root.check(root.service.updater.updateAvailable, "Manual update result " + root.service.updater.message)
          root.check(root.playerControl("releaseNotesButton").visible, "Offer release notes")
          const update = root.service.updater
          root.check(root.playerControl("installUpdateButton").text === "Update app"
                     && update.message.includes("ready to install"), "Offer direct update to the stable release")
          root.clickSetting("installUpdateButton")
        } else if (root.phase === 32) {
          const update = root.service.updater
          if (update.busy || update.installing) return
          root.check(!update.failed && update.installedVersion === "1.0.1" && !update.updateAvailable,
                     "Mark a successful in-app update installed")
          root.clickSetting("nativeSignOutButton")
        } else if (root.phase === 33) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (backend.signingOut || root.service.connected) return
          root.check(!root.service.playing && !root.service.stations.length, "Sign-out clears the station list")
          root.check(root.playerControl("nativeKeepSignedIn").checked, "Sign-out keeps automatic sign-in enabled for next login")
          root.click("closePlayerButton")
          root.check(!root.panel.opened, "Close the full player")
          root.check(!backend.resumeAllowed, "Sign-out prevents a silent restore on the next launch")
        } else {
          root.panel.close()
          console.log("MICRO_PANDORA_SETUP_RUNTIME_OK")
          stop()
          Qt.quit()
          return
        }
        console.log("Setup step", root.phase)
        root.phase++
      } catch (error) {
        console.error("MICRO_PANDORA_SETUP_RUNTIME_FAILURE", error, error.stack)
        stop()
        Qt.quit()
      } finally {
        executing = false
      }
    }
  }
}
