import QtQuick
import Quickshell
import Quickshell.Services.Mpris

ShellRoot {
  id: root
  property var service
  property var panel
  property int phase: 0
  property int loginStep: 0
  readonly property bool expectPithos: Quickshell.env("MICRO_PANDORA_EXPECT_PITHOS") === "1"

  component Player: QtObject {
    property string dbusName
    property string trackTitle
    property string trackArtist: "Fixture artist"
    property string trackAlbum: "Fixture album"
    property string trackArtUrl: ""
    property bool isPlaying: true
    property bool canPlay: true
    property bool canPause: true
    property bool canGoNext: true
    property bool canControl: true
    property bool positionSupported: false
    property bool volumeSupported: false
    property int playbackState: isPlaying ? MprisPlaybackState.Playing : MprisPlaybackState.Paused
    property string commands: ""
    signal postTrackChanged()
    function play() { commands += "play "; isPlaying = true }
    function pause() { commands += "pause "; isPlaying = false }
    function stop() { commands += "stop "; isPlaying = false }
    function next() { commands += "next " }
  }
  Player { id: browser; dbusName: "org.mpris.MediaPlayer2.chromium.instance12"; trackTitle: "Browser audio" }
  Player { id: pithos; dbusName: "org.mpris.MediaPlayer2.io.github.Pithos"; trackTitle: "Fixture radio track" }

  function exercisePithos() {
    check(service.legacyActive && service.pithosPlayer === pithos &&
          service.resolveBackend("pandora") === "native", "Only an explicit Pithos choice should use Pithos")
    service.applyStatus({connected: true})
    check(service.title === pithos.trackTitle && service.artist === pithos.trackArtist, "Read Pithos metadata")
    const ipc = Array.from(service.data).find(object => object.target === service.pluginId + ".player")
    check(ipc.pause() === "ok" && ipc.play() === "ok" && ipc.next() === "ok" && ipc.stop() === "ok",
          "Playback IPC accepts controls after migration")
    check(pithos.commands === "pause play next stop " && browser.commands === "",
          "Play, pause, skip and stop must target only Pithos")
    panel.focusAddStation("")
    check(panel.currentTab === "stations" && panel.stationMode === "discover", "Use the local station page")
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
    onTriggered: {
      try {
        if (root.phase === 0) {
          root.service = root.load("Service", {players: root.expectPithos ? [browser, pithos] : [browser]})
          root.check(root.service.preferredSource === "pandora", "Use native playback on a clean desktop")
          if (root.expectPithos) root.service.backendPreference = "web"
          root.service.manifest = {}
          root.panel = root.load("Panel", {service: root.service})
          root.panel.open("{}")
        } else if (root.phase === 1) {
          const backend = root.service.nativeBackend
          if (!root.service.backendProbeComplete || !backend || !backend.ready || backend.restoring) return
          root.check(root.service.nativeMode && root.service.pithosInstalled === root.expectPithos &&
                     !root.service.activePlayer && !root.service.account.active && !root.service.connected,
                     "A fresh installation and a saved web preference both use the built-in player")
          root.check(root.service.resolveBackend("auto") === "native" && backend.direct &&
                     backend.sessionOrigin === "pandora-direct", "Direct sign-in has its own session")
          if (root.loginStep === 2 && backend.pairing) return
          root.check(root.panel.currentTab === "setup" && !backend.pairing, "Open the sign-in form without logging in")
          const content = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem).contentItem
          const email = root.find(content, "nativeEmailField")
          const password = root.find(content, "nativePasswordField")
          const submit = root.find(content, "nativeSignInButton")
          root.check(email && email.visible && password && password.visible && password.echoMode === TextInput.Password,
                     "Show the email and masked password fields")
          const checkButton = root.find(content, "checkPandoraConnectionButton")
          root.check(submit && submit.visible && !submit.enabled && !backend.pair(), "Require credentials for direct login")
          if (root.loginStep === 0) {
            root.check(checkButton && checkButton.visible && checkButton.enabled, "Check connection without credentials")
            checkButton.clicked()
            root.check(backend.checkingConnection && !checkButton.enabled && !backend.pairing,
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
            submit.clicked()
            root.check(!backend.connectionChecked && !password.text, "Clear connection status and password")
            root.loginStep++
            return
          }
          root.check(backend.error.includes("extra verification") && !password.text && checkButton.enabled,
                     "Stay signed out and display the verification failure without retrying")
          password.text = "fixture-password"
          root.check(submit.enabled, "Complete credentials should enable sign-in")
          submit.clicked()
          root.check(password.text === "" && !submit.enabled, "Clear the password immediately and prevent duplicate submission")
        } else if (root.phase === 2) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (!root.service.connected || !root.service.stations.length) return
          root.check(!backend.pairing && !backend.activationCode && root.panel.currentTab === "nowplaying" &&
                     root.service.stations[0].name === "Fixture radio", "Load the station library after in-app sign-in")
          root.check(pithos.commands === "" && browser.commands === "", "Leave other media players alone")
          root.service.lyricsOn = false
          root.panel.playStation(root.service.stations[0].path)
        } else if (root.phase === 3) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (!root.service.playing) return
          root.check(root.service.title === "Fixture song" && root.service.stationName === "Fixture radio" &&
                     root.service.positionSeconds === 1.25 && browser.commands === "" && pithos.commands === "",
                     "Direct playback uses the built-in player and leaves other players alone")
          backend.signOut()
        } else if (root.phase === 4) {
          const backend = root.service.nativeBackend
          root.check(!backend.error, backend.error)
          if (backend.signingOut || root.service.connected) return
          root.check(!root.service.playing && !root.service.stations.length, "Sign-out clears the station list")
          if (root.expectPithos) {
            root.service.chooseBackend("pithos")
            root.exercisePithos()
          } else {
            root.service.chooseBackend("pithos")
            root.check(root.service.nativeMode && root.service.nativeBackend === backend,
                       "Choosing an unavailable source must preserve the current session")
          }
        } else {
          root.panel.close()
          console.log("MICRO_PANDORA_SETUP_RUNTIME_OK")
          stop()
          Qt.quit()
          return
        }
        root.phase++
      } catch (error) {
        console.error("MICRO_PANDORA_SETUP_RUNTIME_FAILURE", error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
