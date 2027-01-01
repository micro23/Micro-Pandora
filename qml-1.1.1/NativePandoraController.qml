import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import "Api.js" as Api

Item {
  id: root

  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/native_pandora_link.py"))
  property bool shuttingDown: false
  property bool reopenAfterQuit: false
  readonly property bool ready: backend.readyForCommands && !shuttingDown
  property var snapshot: ({})
  property var cover: ({ artUrl: "", backdropUrl: "", artPalette: ({}) })
  property string error: ""
  property bool pairing: false
  property bool refreshingStations: false
  property bool checkingConnection: false
  property bool connectionChecked: false
  property bool initialRestorePending: true
  property bool restoring: false
  property bool signingOut: false
  readonly property string sessionNotice: String(snapshot.sessionNotice || "")
  // Keep the existing sign-out preference across upgrades.
  readonly property bool resumeAllowed: !signedOutOrigins().includes("pandora-direct")
  signal stationResponse(var message)

  // A detached player may survive an upgrade and still send the old palette
  // format. Sample its local cover once, including when playback is paused.
  Process {
    id: legacyPalette
    readonly property string wanted: root.cover.artUrl && !root.cover.artUrl.endsWith(".station-image")
      && !Api.packagedRadioMark(root.cover.artUrl) && !root.cover.artPalette.swatches
      ? root.cover.artUrl : ""
    property string pending: ""
    function sample() {
      if (running || !wanted) return
      pending = wanted
      command = ["python3", "-ISB", Api.helperPath(Qt.resolvedUrl("../helpers/cover_art.py")), pending]
      running = true
    }
    onWantedChanged: sample()
    stdout: StdioCollector { id: sampledPalette; waitForEnd: true }
    onExited: function(code) {
      if (pending !== wanted) { sample(); return }
      const palette = code === 0 ? Api.parseStatus(sampledPalette.text) : null
      if (wanted && palette && palette.swatches && palette.swatches.length) {
        root.cover = Object.assign({}, root.cover, {artPalette: palette})
        root.snapshot = Object.assign({}, root.snapshot, root.cover)
      }
    }
  }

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
    if (action !== "radio-search" && action !== "radio-logo-failed") {
      error = ""
      connectionChecked = false
    }
    const request = { action: action, value: value }
    // Portable desktop runs in-process. External helpers still use line-delimited JSON.
    if (typeof backend.sendCommand === "function") return backend.sendCommand(request)
    backend.write(JSON.stringify(request) + "\n")
    return true
  }

  readonly property bool canSignIn: snapshot.musicSource !== "personal" && ready && !pairing && !restoring && !signingOut && !checkingConnection && !snapshot.connected

  function checkConnection() {
    if (canSignIn) checkingConnection = send("check-connection")
  }

  function login(email, password, keepSignedIn = false) {
    if (!canSignIn || !email.trim() || !password) return false
    pairing = send("login", {email: email.trim(), password: password, keepSignedIn: keepSignedIn === true})
    return pairing
  }

  function signOut() {
    if (snapshot.musicSource === "personal" || !ready || pairing || restoring || signingOut) return false
    signingOut = send("sign-out")
    if (!signingOut) return false
    updateResumeAllowed(false)
    // The worker can still be waiting for Pandora or the secure store.
    // Clear every surface now, before it sends the disconnected state.
    clearAccount()
    return true
  }

  function clearAccount() {
    refreshingStations = false
    volumeUpdate.stop()
    cover = { artUrl: "", backdropUrl: "", artPalette: ({}) }
    snapshot = Object.assign({ connected: false, stations: [] }, cover)
    scheduleRecoveryTimers()
  }

  function stopLink() {
    if (backend && backend.running) {
      if (typeof backend.signal === "function") backend.signal(15)
      else backend.running = false
    }
  }

  function quitPlayer() {
    if (shuttingDown) return
    if (!backend.readyForCommands) { shutdown(); return }
    // Stop is also understood by a helper retained across a shell upgrade.
    // The new helper recognizes the exact, private session quit command.
    backend.write('{"action":"stop"}\n{"action":"quit"}\n')
    shuttingDown = true
    restoreRetryTimer.stop()
    stationRetryTimer.stop()
    backendRestartTimer.stop()
    volumeUpdate.stop()
    quitDeadline.start()
  }

  function activate() {
    if (!shuttingDown) return
    if (backend.running) { reopenAfterQuit = true; return }
    shuttingDown = false
    reopenAfterQuit = false
    backend.running = true
  }

  Timer {
    id: quitDeadline
    interval: 2400
    onTriggered: root.stopLink()
  }

  // Only the UI link belongs to a shell shutdown/reload. The player waits
  // for a new link. Explicit Quit, above, instead stops the native player.
  function shutdown() {
    if (shuttingDown) return
    shuttingDown = true
    restoreRetryTimer.stop()
    stationRetryTimer.stop()
    backendRestartTimer.stop()
    volumeUpdate.stop()
    stopLink()
  }
  Component.onDestruction: shutdown()

  function play(station) { return send("play", station) }
  function resume() { return send("resume") }
  function pause() { return send("pause") }
  function next() { return snapshot.canGoNext && snapshot.trackId && send("next", snapshot.trackId) }
  function snooze() { return snapshot.canSnooze && snapshot.trackId && send("snooze", snapshot.trackId) }

  function refreshStations() {
    if (ready && snapshot.connected && !refreshingStations && !snapshot.stationRefreshActive)
      refreshingStations = send("refresh-stations")
  }
  function rate(track, rating) { return send("rate", { track: track, rating: rating }) }
  function setVolume(value) {
    volumeUpdate.value = value
    if (!volumeUpdate.running) volumeUpdate.start()
  }
  function stop() { return send("stop") }
  function search(request, query) { return send("search", { request: request, query: query }) }
  function createStation(request, factory, playAfter) {
    return send("create", { request: request, factory: factory, playAfter: playAfter !== false })
  }

  Timer {
    id: volumeUpdate
    property real value: 0
    interval: 70
    onTriggered: root.send("volume", value)
  }

  function retrySavedSignIn() {
    if (!canSignIn || snapshot.restoreRetryable !== true || !resumeAllowed) return
    restoring = send("restore")
  }

  Connections {
    target: Qt.application
    enabled: Qt.platform.os === "ios"
    function onStateChanged() {
      // A startup lookup can happen while iOS still has the Keychain locked.
      // Retry when the app is active again instead of asking for a password.
      if (Qt.application.state === Qt.ApplicationActive)
        root.retrySavedSignIn()
    }
  }

  Timer {
    id: restoreRetryTimer
    interval: 2000
    onTriggered: {
      if (!root.ready || root.snapshot.connected || root.snapshot.restoreRetryable !== true
          || !root.resumeAllowed || root.pairing || root.signingOut || root.restoring || root.checkingConnection)
        return
      root.restoring = root.send("restore")
      interval = Math.min(30000, interval * 2)
    }
  }

  Timer {
    id: stationRetryTimer
    interval: 3000
    onTriggered: {
      if (!root.ready || !root.snapshot.connected || root.snapshot.stationsPending !== true
          || root.snapshot.stationRefreshActive || root.refreshingStations || root.signingOut)
        return
      root.refreshingStations = root.send("refresh-stations")
      interval = Math.min(30000, interval * 2)
    }
  }

  Timer {
    id: backendRestartTimer
    interval: 1000
    onTriggered: {
      if (root.shuttingDown || backend.running) return
      backend.running = true
      interval = Math.min(15000, interval * 2)
    }
  }

  function scheduleRecoveryTimers() {
    if (snapshot.connected || snapshot.restoreRetryable !== true || !resumeAllowed || pairing || signingOut) {
      restoreRetryTimer.stop()
      restoreRetryTimer.interval = 2000
    } else if (ready && !restoring && !checkingConnection && !restoreRetryTimer.running) {
      restoreRetryTimer.start()
    }
    if (!snapshot.connected || snapshot.stationsPending !== true || signingOut) {
      stationRetryTimer.stop()
      stationRetryTimer.interval = 3000
    } else if (snapshot.stationRefreshActive) {
      stationRetryTimer.stop()
    } else if (ready && !refreshingStations && !stationRetryTimer.running) {
      stationRetryTimer.start()
    }
  }

  Process {
    id: backend
    property bool readyForCommands: false
    command: ["python3", "-ISB", root.helper]
    running: true
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        var message = Api.parseStatus(line)
        if (!message) return
        // A queued refresh, edit or search still belongs to the old library.
        // Keep the final disconnected state, including remote logout notices.
        if (root.signingOut && (message.type === "state" ? message.connected !== false
            : ["search", "create", "edit-station"].includes(message.type))) return
        if (message.type === "state") {
          backendRestartTimer.interval = 1000
          if (Array.isArray(message.stations) || message.stationRefreshActive) root.refreshingStations = false
          if (message.artwork !== undefined) {
            root.cover = {
              artUrl: String(message.artwork.artUrl || ""),
              backdropUrl: String(message.artwork.backdropUrl || ""),
              artPalette: message.artwork.artPalette || ({})
            }
          }
          root.snapshot = Object.assign(message, root.cover)
          if (message.connected && root.pairing) {
            // A failed keyring write may have left a previous account there.
            root.updateResumeAllowed(message.savedSession === true)
            root.pairing = false
          }
          root.scheduleRecoveryTimers()
        } else if (message.type === "mediaCommand") {
          root.error = ""
        } else if (message.type === "search" || message.type === "create" || message.type === "edit-station") {
          root.stationResponse(message)
        } else if (message.type === "authFinished") {
          if (message.action === "check-connection") {
            root.checkingConnection = false
            root.connectionChecked = true
          } else if (message.action === "restore") {
            root.initialRestorePending = false
            root.restoring = false
            root.scheduleRecoveryTimers()
          } else if (message.action === "sign-out") {
            if (message.otherSessionSaved === true) root.updateResumeAllowed(true)
            root.signingOut = false
            root.scheduleRecoveryTimers()
          }
        } else if (message.type === "error") {
          root.refreshingStations = false
          root.checkingConnection = false
          root.pairing = false
          root.error = String(message.message || "The native player could not complete that action.")
          root.scheduleRecoveryTimers()
        }
      }
    }
    onStarted: {
      if (root.shuttingDown) {
        root.stopLink()
        return
      }
      root.initialRestorePending = root.resumeAllowed
      readyForCommands = true
      if (root.resumeAllowed) root.restoring = root.send("restore")
    }
    onExited: function(code) {
      root.initialRestorePending = false
      readyForCommands = false
      root.connectionChecked = false
      root.checkingConnection = false
      root.restoring = false
      root.signingOut = false
      root.clearAccount()
      root.pairing = false
      quitDeadline.stop()
      if (root.reopenAfterQuit) {
        root.reopenAfterQuit = false
        root.shuttingDown = false
      }
      if (code !== 0 && !root.shuttingDown) root.error = "The native Pandora backend stopped."
      if (!root.shuttingDown && !backendRestartTimer.running) backendRestartTimer.start()
    }
  }
}
