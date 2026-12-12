import QtQuick
import Quickshell

ShellRoot {
  id: root
  property var service
  property var panel
  property var content
  property int phase: 0
  property int ticks: 0
  property bool sawCode: false
  readonly property var configuredManifest: JSON.parse(Quickshell.env("MICRO_PANDORA_NATIVE_MANIFEST"))

  function load(name) {
    const component = Qt.createComponent("file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/" + name + ".qml")
    check(component.status === Component.Ready, component.errorString())
    return component
  }
  function check(ok, detail) { if (!ok) throw new Error(detail) }
  function find(item, name) {
    if (item.objectName === name) return item
    for (const child of item.children) {
      const found = find(child, name)
      if (found) return found
    }
    return null
  }
  function button(name) {
    const control = find(content, name)
    check(control && control.visible && control.enabled, name + " should be available")
    return control
  }
  Timer {
    interval: 35
    repeat: true
    running: true
    onTriggered: {
      try {
        const service = root.service
        const backend = service ? service.nativeBackend : null
        root.check(++root.ticks < 300, "Timed out at phase " + root.phase)
        if (backend) root.check(!backend.error, backend.error)
        switch (root.phase) {
        case 0:
          root.service = root.load("Service").createObject(null, {players: []})
          root.service.lyricsOn = false
          // Omarchy injects the manifest after creating its service.
          root.service.manifest = {nativeSignInUrl: "http://bad.example.invalid"}
          root.check(!root.service.nativeAvailable, "An HTTP origin enabled sign-in")
          root.service.backendPreference = "web"
          root.check(root.service.preferredSource === "pandora", "Recognize the saved web preference")
          root.service.manifest = root.configuredManifest
          break
        case 1:
          if (!backend || !backend.ready || backend.restoring) return
          root.check(service.resolveBackend("auto") === "native" && service.nativeMode && !service.legacyActive && !service.connected,
                     "Configured Pandora should use the native player for existing and automatic selections")
          root.panel = root.load("Panel").createObject(null, {service: service})
          root.panel.open("{}")
          root.content = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem).contentItem
          root.check(root.panel.currentTab === "setup", "First run should open sign-in")
          root.check(!backend.direct && !root.find(root.content, "nativePasswordField").visible
                     && !root.find(root.content, "checkPandoraConnectionButton").visible,
                     "Publisher sign-in must never request a password")
          root.check(!backend.pairing && !backend.activationCode, "Opening setup must not start sign-in")
          service.play()
          root.check(!backend.pairing && !backend.activationCode, "Play before sign-in must stay inside the app")
          // Both messages may arrive within one timer tick on a slow desktop.
          // Observe the field itself instead of polling between them.
          const code = root.find(root.content, "pandoraActivationCode")
          const address = root.find(root.content, "pandoraActivationUrl")
          root.check(!root.find(root.content, "openPandoraActivationButton"), "No browser launch action")
          code.textChanged.connect(function() {
            if (code.text === "FIXTURE1" && address.textFormat === Text.PlainText
                && address.text === "https://www.pandora.com/activate" && address.text === backend.activationUrl)
              root.sawCode = true
          })
          root.button("nativeSignInButton").clicked()
          break
        case 2:
          if (!service.connected || !service.stations.length) return
          root.check(root.sawCode && !backend.activationCode && !backend.activationUrl, "Clear the code and address after authorization")
          root.check(root.panel.currentTab === "nowplaying", "Approval should return to the player")
          root.panel.selectVisualizer(0)
          root.panel.playStation(service.stations[0].path)
          break
        case 3:
          if (!service.playing || service.positionSeconds !== 1.25 || !service.artUrl || !service.backdropUrl) return
          const spectrum = root.find(root.content, "playerVisualizer")
          if (!spectrum || spectrum.monitor !== "headphones.monitor 100" || !spectrum.levels.some(level => level > 0.1)) return
          root.check(service.title === "Fixture track" && service.stationName === "Fixture radio"
                     && /^Micro-Pandora [a-f0-9]{32}$/.test(service.nativeAudioStream), "Native track and stream")
          root.check(service.artist === "Fixture artist" && service.album === "Fixture album" &&
                     service.artUrl.startsWith("file://") && service.backdropUrl.startsWith("file://") &&
                     !!service.artPalette.background, "Native artist, album, artwork and album theme")
          root.check(!service.activePlayer && !service.account.ready, "Playback source isolation")
          root.check(service.canRate && service.canNext && !service.loved, "Native track capabilities")
          root.button("playerThumbUpButton").clicked()
          break
        case 4:
          if (!service.loved) return
          root.button("playerThumbUpButton").clicked()
          break
        case 5:
          if (service.loved) return
          root.button("playerThumbDownButton").clicked()
          break
        case 6:
          if (!service.thumbedDown || !service.volumeSupported) return
          root.button("playerVolumeSlider").committed(0.4, false)
          break
        case 7:
          if (Math.abs(service.volume - 0.4) > 0.01) return
          root.button("playerMuteButton").clicked()
          break
        case 8:
          if (service.volume > 0.001) return
          root.button("playerMuteButton").clicked()
          break
        case 9:
          if (Math.abs(service.volume - 0.4) > 0.01) return
          root.button("playerNextButton").clicked()
          break
        case 10:
          if (service.title !== "Next fixture track" || service.positionSeconds !== 1.25) return
          root.check(!service.thumbedDown && service.stationName === "Fixture radio", "Skip displays the next track")
          root.check(root.button("playerPlayButton").tooltipText === "Pause", "Native player offers Pause")
          root.button("playerPlayButton").clicked()
          break
        case 11:
          if (service.playing) return
          root.check(service.positionSeconds === 1.25 && service.connected, "Pause preserves the listener session")
          root.check(root.button("playerPlayButton").tooltipText === "Play", "Native player offers Resume")
          root.button("playerPlayButton").clicked()
          break
        case 12:
          if (!service.playing) return
          root.button("playerStopButton").clicked()
          break
        case 13:
          if (service.hasMedia || service.playing) return
          root.check(service.connected && service.stationName === "Fixture radio" && !service.artUrl &&
                     service.positionSeconds === 0 && !root.find(root.content, "playerStopButton").enabled,
                     "Stop releases the native stream while keeping the station and account")
          root.button("playerPlayButton").clicked()
          break
        case 14:
          if (!service.playing) return
          root.panel.close()
          root.check(!root.panel.opened && service.playing && !backend.pairing,
                     "Playing the stopped station requires no second sign-in")
          service.chooseBackend("pandora")
          root.check(service.nativeBackend === backend && service.playing, "Selecting Pandora should preserve the same stream")
          root.panel.destroy()
          root.service.destroy()
          root.content = null
          root.panel = null
          root.service = null
          break
        case 15:
          root.service = root.load("Service").createObject(null, {manifest: root.configuredManifest, players: []})
          root.check(root.service.preferredSource === "pandora", "Keep the listener's Pandora preference after restart")
          root.panel = root.load("Panel").createObject(null, {service: root.service})
          root.content = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem).contentItem
          break
        case 16:
          if (!backend || !backend.ready || !service.connected || !service.stations.length) return
          root.check(!backend.activationCode && !backend.pairing, "Restore should skip consent")
          root.panel.open(JSON.stringify({page: "stations"}))
          root.check(root.panel.currentTab === "stations", "Station route after restoring")
          root.panel.focusSearch()
          root.check(root.panel.stationMode === "library", "Station search stays in the player")
          root.panel.focusAddStation("Fixture artist")
          break
        case 17:
          if (service.musicSearching) return
          root.check(service.musicSearchResults.length === 1 && root.panel.stationMode === "discover",
                     "Catalog results stay in the player")
          service.createPandoraStation(service.musicSearchResults[0].musicId, true)
          break
        case 18:
          if (service.creatingStation || !service.playing || service.stations.length !== 2) return
          root.check(service.stationName === "New fixture radio" && !backend.pairing,
                     "Creating and playing a station must not reopen sign-in")
          service.manifest = Object.assign({}, root.configuredManifest)
          root.check(service.nativeBackend === backend && service.playing, "An unchanged origin should preserve playback")
          service.manifest = Object.assign({}, root.configuredManifest, {nativeSignInUrl: "https://second.example.invalid"})
          break
        case 19:
          if (!backend || !backend.ready || backend.restoring) return
          root.check(service.nativeMode && !service.connected && !service.playing && !service.stations.length &&
                     !backend.activationCode && backend.signInUrl === "https://second.example.invalid",
                     "A different publisher must start a separate session")
          root.panel.chooseTab("setup")
          root.button("nativeSignInButton")
          root.check(!backend.pairing, "Changing publisher must not begin pairing")
          service.manifest = root.configuredManifest
          break
        case 20:
          if (!backend || !backend.ready || !service.connected || !service.stations.length) return
          root.check(backend.signInUrl === root.configuredManifest.nativeSignInUrl && !service.playing &&
                     !backend.pairing, "Restoring the original publisher must reuse only its own session")
          root.button("nativeSignOutButton").clicked()
          break
        case 21:
          if (service.connected || backend.signingOut) return
          root.check(!service.playing && !service.stations.length && !backend.resumeAllowed, "Sign-out clears player")
          root.button("nativeSignInButton")
          root.panel.close()
          console.log("MICRO_PANDORA_OAUTH_RUNTIME_OK")
          stop()
          Qt.quit()
          return
        }
        root.phase++
      } catch (error) {
        console.error("MICRO_PANDORA_OAUTH_RUNTIME_FAILURE phase " + root.phase, error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
