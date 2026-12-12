import QtQuick
import Quickshell.Io
import Quickshell.Services.Mpris
import "Api.js" as Api

Item {
  id: root
  property var players: []
  property bool enabledForPlayback: false
  property bool probeComplete: false
  property bool browserAvailable: false
  property bool pithosInstalled: false
  readonly property bool opening: openProc.running
  property int pid: 0
  property var cover: ({})
  property real volume: -1
  property string error: ""
  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/pandora-web"))
  readonly property string mediaHelper: Api.helperPath(Qt.resolvedUrl("../helpers/web_media.py"))
  readonly property var player: {
    if (!enabledForPlayback || pid <= 0) return null
    return players.find(p => p && (p.dbusName === "org.mpris.MediaPlayer2.chromium.instance" + pid
                                || p.dbusName === "org.mpris.MediaPlayer2.chrome.instance" + pid)) || null
  }
  readonly property string artwork: player ? String(player.trackArtUrl || "") : ""
  property var stoppedPlayer: null
  readonly property bool needsWindowToPlay: !player ||
    (player.playbackState === MprisPlaybackState.Stopped && !player.canPlay)
  readonly property bool canPlay: needsWindowToPlay ? browserAvailable : !!player.canPlay
  readonly property bool canStop: !!player && player.canControl && player !== stoppedPlayer &&
    player.playbackState !== MprisPlaybackState.Stopped

  function discover() {
    discoveryTimer.stop()
    discoveryTimer.remaining = 6
    probe()
  }

  function probe() {
    if (statusProc.running) statusProc.again = true
    else statusProc.running = true
  }

  function acceptStatus(line) {
    var result = Api.parseStatus(line)
    if (!result || typeof result.available !== "boolean" || typeof result.pithosInstalled !== "boolean"
        || !Number.isInteger(result.pid) || result.pid < 0) return false
    browserAvailable = result.available
    pithosInstalled = result.pithosInstalled
    pid = result.pid
    probeComplete = true
    return true
  }

  function open() {
    if (openProc.running) return
    error = ""
    openProc.running = true
  }

  function play() {
    if (!canPlay) return
    if (needsWindowToPlay) open()
    else player.play()
  }

  function stop() {
    if (!canStop) return
    // Chromium's MPRIS Stop discards the media session that Play needs to resume.
    if (player.canPlay && (!player.isPlaying || player.canPause)) {
      stoppedPlayer = player
      if (player.isPlaying) {
        stopDeadline.restart()
        player.pause()
      }
    } else {
      player.stop()
    }
  }

  function loadCover() {
    if (!coverProc.running && artwork) {
      coverProc.revision = coverTimer.revision
      coverProc.command = ["timeout", "18", "python3", "-B", mediaHelper, "--cover", artwork]
      coverProc.running = true
    }
  }

  function refreshCover() {
    coverTimer.stop()
    coverTimer.attempts = 0
    coverTimer.revision++
    cover = ({})
    Qt.callLater(root.loadCover)
  }

  function refreshVolume() {
    if (!player || volumeProc.running) return
    volumeProc.owner = pid
    var args = ["timeout", "8", "python3", "-B", mediaHelper, "--volume", String(pid)]
    if (volumeTimer.pending >= 0) args.push(String(volumeTimer.pending))
    volumeTimer.pending = -1
    volumeProc.command = args
    volumeProc.running = true
  }

  function setVolume(value) {
    if (volume < 0 || !player) return
    volumeTimer.pending = Api.clampUnit(value)
    volumeTimer.restart()
  }

  onPlayersChanged: if (enabledForPlayback) discover()
  onEnabledForPlaybackChanged: if (enabledForPlayback) discover()
  onArtworkChanged: refreshCover()
  onPlayerChanged: {
    stopDeadline.stop()
    stoppedPlayer = null
    refreshCover()
    volume = -1
    volumeTimer.pending = -1
    refreshVolume()
  }
  Component.onCompleted: discover()
  Connections {
    target: root.player
    ignoreUnknownSignals: true
    function onPlaybackStateChanged() {
      stopDeadline.stop()
      if (root.player && root.player.isPlaying) root.stoppedPlayer = null
      root.refreshVolume()
    }
    function onPostTrackChanged() { root.refreshCover(); root.refreshVolume() }
  }

  Timer {
    id: stopDeadline
    interval: 2000
    // If the browser declined Pause, leave Stop available for the still-playing session.
    onTriggered: if (root.player && root.player.isPlaying) root.stoppedPlayer = null
  }
  Timer {
    id: discoveryTimer
    property int remaining: 0
    interval: 500
    onTriggered: if (root.enabledForPlayback && !root.player) root.probe()
  }
  Timer {
    id: coverTimer
    property int revision: 0
    property int attempts: 0
    interval: 250 * (1 << attempts)
    onTriggered: root.loadCover()
  }

  Timer {
    id: volumeTimer
    property real pending: -1
    interval: 90
    onTriggered: root.refreshVolume()
  }
  // Browser startup and PipeWire can publish their session/stream in either order.
  Timer {
    interval: 1500
    repeat: true
    running: root.visible && !!root.player && root.player.isPlaying
    onTriggered: root.refreshVolume()
  }
  Process {
    id: volumeProc
    property int owner: 0
    stdout: StdioCollector { id: levelOut; waitForEnd: true }
    onExited: function(code) {
      if (owner !== root.pid || !root.player) return
      var value = levelOut.text.trim()
      root.volume = code === 0 && value && Number.isFinite(Number(value)) ? Api.clampUnit(Number(value)) : -1
      if (volumeTimer.pending >= 0) root.refreshVolume()
    }
  }
  Process {
    id: statusProc
    property bool again: false
    command: ["timeout", "4", root.helper, "--status"]
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 || !root.acceptStatus(statusOut.text)) {
        root.pid = 0
        root.probeComplete = true
        root.error = "Could not check the available Pandora players."
      }
      if (again) { again = false; Qt.callLater(root.probe) }
      // Chromium can register its MPRIS player before its profile publishes the owning PID.
      else if (root.enabledForPlayback && !root.player && discoveryTimer.remaining > 0 &&
               root.players.some(p => p && /^org\.mpris\.MediaPlayer2\.(chromium|chrome)\.instance[0-9]+$/.test(p.dbusName))) {
        discoveryTimer.remaining--
        discoveryTimer.restart()
      }
    }
  }
  Process {
    id: openProc
    // Allow the helper to finish waiting for an existing startup and, when
    // necessary, a new window, with time left to report its own error.
    command: ["timeout", "70", root.helper, "--open"]
    stdout: StdioCollector { id: openedOut; waitForEnd: true }
    stderr: StdioCollector { id: openedErr; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 || !root.acceptStatus(openedOut.text))
        root.error = openedErr.text.trim().slice(0, 240) || "Could not open Pandora in Chrome or Chromium."
      root.discover()
    }
  }
  Process {
    id: coverProc
    property int revision: 0
    stdout: StdioCollector { id: coverOut; waitForEnd: true }
    onExited: function(code) {
      if (revision !== coverTimer.revision) {
        Qt.callLater(root.loadCover)
        return
      }
      var result = code === 0 ? Api.parseStatus(coverOut.text) : null
      if (result && result.artUrl) root.cover = result
      else if (root.artwork.startsWith("file:") && coverTimer.attempts < 3) {
        coverTimer.attempts++
        coverTimer.restart()
      }
    }
  }
}
