import QtQuick
import Quickshell

ShellRoot {
  id: root
  property var service
  property var panel
  property var content
  property int phase: 0
  property int ticks: 0
  property int approvals: 0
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
  function observeAuthorization(url) {
    check(url === "https://www.pandora.com/activate?code=FIXTURE1", "Pandora consent page")
    approvals++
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
          root.service.manifest = root.configuredManifest
          break
        case 1:
          if (!backend || !backend.ready || backend.restoring) return
          root.check(service.nativeMode && !service.legacyActive && !service.webMode && !service.connected,
                     "Automatic should select the configured native player")
          backend.openBrowser = root.observeAuthorization
          root.panel = root.load("Panel").createObject(null, {service: service})
          root.panel.open("{}")
          root.content = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem).contentItem
          root.check(root.panel.currentTab === "setup", "First run should open sign-in")
          root.button("nativeSignInButton").clicked()
          break
        case 2:
          if (!service.connected) {
            if (backend.activationCode) {
              root.check(root.find(root.content, "pandoraActivationCode").text.includes("FIXTURE1"), "Pairing code")
              root.button("openPandoraActivationButton")
              root.sawCode = true
            }
            return
          }
          if (!service.stations.length) return
          root.check(root.sawCode && root.approvals === 1 && !backend.activationCode, "Single authorization")
          root.check(root.panel.currentTab === "nowplaying", "Approval should return to the player")
          root.panel.selectVisualizer(0)
          root.panel.playStation(service.stations[0].path)
          break
        case 3:
          if (!service.playing || service.positionSeconds !== 1.25) return
          const spectrum = root.find(root.content, "playerVisualizer")
          if (!spectrum || spectrum.monitor !== "headphones.monitor 100" || !spectrum.levels.some(level => level > 0.1)) return
          root.check(service.title === "Fixture track" && service.stationName === "Fixture radio"
                     && /^Micro-Pandora [a-f0-9]{32}$/.test(service.nativeAudioStream), "Native track and stream")
          root.check(!service.activePlayer && !service.webPid && !service.account.ready, "Playback source isolation")
          root.panel.close()
          break
        case 4:
          root.check(!root.panel.opened && service.playing, "Closing the panel interrupted native audio")
          service.togglePlayback()
          break
        case 5:
          if (service.playing) return
          root.check(service.positionSeconds === 1.25 && service.connected, "Pause preserves the listener session")
          service.togglePlayback()
          break
        case 6:
          if (!service.playing) return
          service.chooseBackend("web")
          break
        case 7:
          root.check(service.webMode && !backend && !service.hasMedia, "Switching source releases native playback")
          service.chooseBackend("native")
          break
        case 8:
          if (!backend || !backend.ready || !service.connected || !service.stations.length) return
          backend.openBrowser = root.observeAuthorization
          root.check(root.approvals === 1 && !backend.pairing, "Restore should skip consent")
          root.panel.open(JSON.stringify({page: "stations"}))
          root.check(root.panel.currentTab === "stations", "Station route after restoring")
          root.panel.playStation(service.stations[0].path)
          break
        case 9:
          if (!service.playing) return
          service.manifest = Object.assign({}, root.configuredManifest)
          root.check(service.nativeBackend === backend && service.playing, "An unchanged origin should preserve playback")
          service.manifest = Object.assign({}, root.configuredManifest, {nativeSignInUrl: "https://second.example.invalid"})
          break
        case 10:
          if (!backend || !backend.ready || backend.restoring) return
          root.check(service.nativeMode && !service.connected && !service.playing && !service.stations.length &&
                     !backend.activationCode && backend.signInUrl === "https://second.example.invalid",
                     "A different publisher must start a separate session")
          root.panel.chooseTab("setup")
          root.button("nativeSignInButton")
          root.check(root.approvals === 1, "Changing publisher automatically opened the browser")
          service.manifest = root.configuredManifest
          break
        case 11:
          if (!backend || !backend.ready || !service.connected || !service.stations.length) return
          root.check(backend.signInUrl === root.configuredManifest.nativeSignInUrl && !service.playing &&
                     root.approvals === 1, "Restoring the original publisher must reuse only its own session")
          root.button("nativeSignOutButton").clicked()
          break
        case 12:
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
