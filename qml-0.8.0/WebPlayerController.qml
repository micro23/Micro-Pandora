import QtQuick
import Quickshell.Io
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

  function loadCover() {
    if (!coverProc.running && artwork) {
      coverProc.source = artwork
      coverProc.command = ["timeout", "18", "python3", "-B", mediaHelper, "--cover", artwork]
      coverProc.running = true
    }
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

  onPlayersChanged: if (enabledForPlayback) probe()
  onEnabledForPlaybackChanged: if (enabledForPlayback) probe()
  onArtworkChanged: { cover = ({}); loadCover() }
  onPlayerChanged: { volume = -1; volumeTimer.pending = -1; refreshVolume() }
  Component.onCompleted: probe()
  Connections {
    target: root.player
    ignoreUnknownSignals: true
    function onPlaybackStateChanged() { root.refreshVolume() }
    function onPostTrackChanged() { root.refreshVolume() }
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
        root.error = "Could not check the available Pandora players."
      }
      if (again) { again = false; Qt.callLater(root.probe) }
    }
  }
  Process {
    id: openProc
    command: ["timeout", "12", root.helper, "--open"]
    stdout: StdioCollector { id: openedOut; waitForEnd: true }
    stderr: StdioCollector { id: openedErr; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 || !root.acceptStatus(openedOut.text))
        root.error = openedErr.text.trim().slice(0, 240) || "Could not open Pandora in Chrome or Chromium."
      root.probe()
    }
  }
  Process {
    id: coverProc
    property string source: ""
    stdout: StdioCollector { id: coverOut; waitForEnd: true }
    onExited: function(code) {
      if (root.artwork === source) root.cover = code === 0 ? (Api.parseStatus(coverOut.text) || ({})) : ({})
      else Qt.callLater(root.loadCover)
    }
  }
}
