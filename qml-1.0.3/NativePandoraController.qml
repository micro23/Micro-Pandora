import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import "Api.js" as Api

Item {
  id: root

  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/native-pandora"))
  property bool shuttingDown: false
  readonly property bool ready: backend.readyForCommands && !shuttingDown
  property var snapshot: ({})
  property var cover: ({ artUrl: "", backdropUrl: "", artPalette: ({}) })
  property string error: ""
  property bool pairing: false
  property bool refreshingStations: false
  property bool checkingConnection: false
  property bool connectionChecked: false
  property bool restoring: false
  property bool signingOut: false
  readonly property string sessionNotice: String(snapshot.sessionNotice || "")
  // Keep the existing sign-out preference across upgrades.
  readonly property bool resumeAllowed: !signedOutOrigins().includes("pandora-direct")
  signal stationResponse(var message)

  Core.Settings {
    id: sessionPreferences
    location: Qt.resolvedUrl("file://" + Quickshell.stateDir + "/micro-pandora-native-session.ini")
    category: "Session"
    property string signedOutOrigins: "[]"
  }

  function signedOutOrigins() {
    var value = Api.parseStatus(sessionPreferences.signedOutOrigins)
    return Array.isArray(value) ? value : []
  }

  function updateResumeAllowed(allow) {
    var origins = signedOutOrigins().filter(origin => origin !== "pandora-direct")
    if (!allow) origins.push("pandora-direct")
    sessionPreferences.signedOutOrigins = JSON.stringify(origins)
    sessionPreferences.sync()
  }

  function send(action, value) {
    if (!ready) return false
    error = ""
    connectionChecked = false
    backend.write(JSON.stringify({ action: action, value: value }) + "\n")
    return true
  }

  readonly property bool canSignIn: ready && !pairing && !restoring && !signingOut && !checkingConnection && !snapshot.connected

  function checkConnection() {
    if (canSignIn) checkingConnection = send("check-connection")
  }

  function login(email, password) {
    if (!canSignIn || !email.trim() || !password) return false
    pairing = send("login", {email: email.trim(), password: password})
    return pairing
  }

  function signOut() {
    if (!ready || pairing || restoring || signingOut) return false
    updateResumeAllowed(false)
    signingOut = send("sign-out")
    return signingOut
  }

  // Stop the audio renderer when the plugin unloads.
  function shutdown() {
    if (shuttingDown) return
    shuttingDown = true
    if (backend && backend.running) backend.signal(15)
  }
  Component.onDestruction: shutdown()

  function play(station) { return send("play", station) }
  function resume() { return send("resume") }
  function pause() { return send("pause") }
  function next() { return snapshot.canGoNext && snapshot.trackId && send("next", snapshot.trackId) }

  function refreshStations() {
    if (ready && snapshot.connected && !refreshingStations)
      refreshingStations = send("refresh-stations")
  }
  function rate(track, rating) { return send("rate", { track: track, rating: rating }) }
  function setVolume(value) {
    volumeUpdate.value = value
    if (!volumeUpdate.running) volumeUpdate.start()
  }
  function stop() { return send("stop") }
  function search(request, query) { return send("search", { request: request, query: query }) }
  function createStation(request, factory) { return send("create", { request: request, factory: factory }) }

  Timer {
    id: volumeUpdate
    property real value: 0
    interval: 70
    onTriggered: root.send("volume", value)
  }

  Process {
    id: backend
    property bool readyForCommands: false
    command: [root.helper, "--direct", "--bridge"]
    running: true
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        var message = Api.parseStatus(line)
        if (!message) return
        if (message.type === "state") {
          if (Array.isArray(message.stations)) root.refreshingStations = false
          if (message.artwork !== undefined) {
            root.cover = {
              artUrl: String(message.artwork.artUrl || ""),
              backdropUrl: String(message.artwork.backdropUrl || ""),
              artPalette: message.artwork.artPalette || ({})
            }
          }
          root.snapshot = Object.assign(message, root.cover)
          if (message.connected && root.pairing) {
            root.updateResumeAllowed(true)
            root.pairing = false
          }
        } else if (message.type === "mediaCommand") {
          root.error = ""
        } else if (message.type === "search" || message.type === "create") {
          root.stationResponse(message)
        } else if (message.type === "authFinished") {
          if (message.action === "check-connection") {
            root.checkingConnection = false
            root.connectionChecked = true
          } else if (message.action === "restore") root.restoring = false
          else if (message.action === "sign-out") {
            if (message.otherSessionSaved === true) root.updateResumeAllowed(true)
            root.signingOut = false
          }
        } else if (message.type === "error") {
          root.refreshingStations = false
          root.checkingConnection = false
          root.pairing = false
          root.error = String(message.message || "The native player could not complete that action.")
        }
      }
    }
    onStarted: {
      if (root.shuttingDown) {
        signal(15)
        return
      }
      readyForCommands = true
      if (root.resumeAllowed) root.restoring = root.send("restore")
    }
    onExited: function(code) {
      readyForCommands = false
      root.refreshingStations = false
      root.connectionChecked = false
      root.checkingConnection = false
      root.restoring = false
      root.signingOut = false
      volumeUpdate.stop()
      root.cover = { artUrl: "", backdropUrl: "", artPalette: ({}) }
      root.snapshot = Object.assign({ connected: false, stations: [] }, root.cover)
      root.pairing = false
      if (code !== 0) root.error = "The native Pandora backend stopped."
    }
  }
}
