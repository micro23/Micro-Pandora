import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import "Api.js" as Api

Item {
  id: root

  required property string signInUrl
  readonly property bool direct: signInUrl === ""
  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/native-pandora"))
  readonly property var backendCommand: direct ? [helper, "--direct", "--bridge"]
    : [helper, "--sign-in-url", signInUrl, "--bridge"]
  property bool shuttingDown: false
  readonly property bool ready: backend.readyForCommands && !shuttingDown
  property var snapshot: ({})
  property var stationLibrary: []
  property var cover: ({ artUrl: "", backdropUrl: "", artPalette: ({}) })
  property string error: ""
  property string activationUrl: ""
  property string activationCode: ""
  property bool pairing: false
  property bool checkingConnection: false
  property bool connectionChecked: false
  property bool restoring: false
  property bool signingOut: false
  readonly property string sessionNotice: String(snapshot.sessionNotice || "")
  readonly property string sessionOrigin: direct ? "pandora-direct" : signInUrl.toLowerCase().replace(/:443\/?$/, "").replace(/\/$/, "")
  readonly property bool resumeAllowed: sessionOrigin !== "" && !signedOutOrigins().includes(sessionOrigin)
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
    if (!sessionOrigin) return
    var origins = signedOutOrigins().filter(origin => origin !== sessionOrigin)
    if (!allow) origins.push(sessionOrigin)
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
    if (direct && canSignIn) checkingConnection = send("check-connection")
  }

  function pair() {
    if (direct || !canSignIn || !send("pair")) return false
    pairing = true
    return true
  }

  function login(email, password) {
    if (!direct || !canSignIn || !email.trim() || !password) return false
    pairing = send("login", {email: email.trim(), password: password})
    return pairing
  }

  function signOut() {
    if (!ready || pairing || restoring || signingOut) return false
    updateResumeAllowed(false)
    signingOut = send("sign-out")
    return signingOut
  }

  // Interrupt a pending device approval as well as the audio renderer on mode switches.
  function shutdown() {
    if (shuttingDown) return
    shuttingDown = true
    if (backend && backend.running) backend.signal(15)
  }
  Component.onDestruction: shutdown()

  function play(station) { return send("play", station) }
  function resume() { return send("resume") }
  function pause() { return send("pause") }
  function toggle() { return send("toggle") }
  function next() { return send("next") }
  function rate(track, rating) { return send("rate", { track: track, rating: rating }) }
  function setVolume(value) {
    volumeUpdate.value = value
    if (!volumeUpdate.running) volumeUpdate.start()
  }
  function stop() { return send("stop") }
  function search(request, query) { return send("search", { request: request, query: query }) }
  function createStation(request, factory) { return send("create", { request: request, factory: factory }) }

  function clearPairing() {
    pairing = false
    activationUrl = ""
    activationCode = ""
  }

  Timer {
    id: volumeUpdate
    property real value: 0
    interval: 70
    onTriggered: root.send("volume", value)
  }

  Process {
    id: backend
    property bool readyForCommands: false
    command: root.backendCommand
    running: command.length > 0
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        var message = Api.parseStatus(line)
        if (!message) return
        if (message.type === "state") {
          if (Array.isArray(message.stations)) root.stationLibrary = message.stations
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
            root.clearPairing()
          }
        } else if (message.type === "pairing" && !root.direct && root.pairing && !root.activationCode) {
          root.activationUrl = String(message.url || "")
          root.activationCode = String(message.code || "")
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
          root.checkingConnection = false
          root.clearPairing()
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
      root.connectionChecked = false
      root.checkingConnection = false
      root.restoring = false
      root.signingOut = false
      volumeUpdate.stop()
      root.stationLibrary = []
      root.cover = { artUrl: "", backdropUrl: "", artPalette: ({}) }
      root.snapshot = Object.assign({ connected: false, stations: [] }, root.cover)
      root.clearPairing()
      if (code !== 0) root.error = "The native Pandora backend stopped."
    }
  }
}
