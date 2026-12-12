import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import "Api.js" as Api

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var settings: ({})
  readonly property string nativeSignInUrl: Api.signInOrigin(manifest && manifest.nativeSignInUrl)
  readonly property bool nativeAvailable: nativeSignInUrl !== ""
  readonly property NativePandoraController nativeBackend: nativeBackendLoader.item

  Loader {
    id: nativeBackendLoader
    active: false
    readonly property string origin: root.nativeMode ? root.nativeSignInUrl : ""
    onOriginChanged: {
      if (item) item.shutdown()
      active = false
      if (origin) {
        // A rescan can change the publisher while the native source remains selected.
        setSource(Qt.resolvedUrl("NativePandoraController.qml"), {signInUrl: origin})
        active = true
      }
    }
  }

  property alias backendPreference: viewPreferences.backendPreference
  // Older releases saved web and native as separate choices for Pandora.
  function sourcePreference(value) { return ["web", "native"].includes(value) ? "pandora" : value }
  readonly property string preferredSource: sourcePreference(backendPreference)
  readonly property bool pithosInstalled: web.pithosInstalled
  readonly property bool browserAvailable: web.browserAvailable
  readonly property bool backendProbeComplete: web.probeComplete
  readonly property bool unavailableMode: webMode && backendProbeComplete && !browserAvailable && !webPlayer
  function resolveBackend(preference) {
    // Pithos is opt-in, even if it happens to be installed on this desktop.
    if (preference === "pithos" && pithosInstalled) return "pithos"
    if (nativeAvailable && preference !== "pithos") return "native"
    if (!backendProbeComplete) return "checking"
    return nativeAvailable ? "native" : "web"
  }
  readonly property string effectiveBackend: resolveBackend(backendPreference)
  readonly property string backendInstanceKey: nativeMode ? nativeSignInUrl : effectiveBackend
  readonly property bool webMode: effectiveBackend === "web"
  readonly property bool nativeMode: effectiveBackend === "native"
  readonly property bool legacyActive: web.probeComplete && effectiveBackend === "pithos"
  readonly property var webPlayer: web.player
  readonly property int webPid: web.pid
  readonly property bool canRate: nativeMode ? !!status.canRate : legacyActive && hasMedia
  readonly property bool canTire: legacyActive && hasMedia
  readonly property bool thumbedDown: nativeMode && !!status.thumbedDown
  readonly property string nativeAudioStream: nativeMode ? String(status.audioStream || "") : ""
  readonly property bool canNext: canGoNext

  WebPlayerController {
    id: web
    players: root.players
    enabledForPlayback: root.webMode
    visible: root.uiVisible
  }

  function openWebPlayer() { if (webMode) web.open() }

  function chooseBackend(value) {
    const source = sourcePreference(value)
    if (!["auto", "pandora", "pithos"].includes(source) || (source === "pithos" && !pithosInstalled)) return
    if (resolveBackend(source) !== effectiveBackend && nativeBackend) nativeBackend.shutdown()
    backendPreference = source
  }

  property var status: ({})
  property string commandError: ""
  property string statusError: ""
  readonly property string lastError: webMode ? web.error : (commandError || statusError || pinsError)
  property var visibleSurfaces: []
  readonly property bool uiVisible: visibleSurfaces.length > 0
  property var playerSurfaces: []
  property var pendingActions: []
  property int backendGeneration: 0
  property var stationRows: []
  property real stationRefreshAt: 0
  property real preserveStationsUntil: 0
  property string stationSnapshot: "[]"
  property var musicSearchResults: []
  property string musicSearchQuery: ""
  property bool musicSearching: false
  property string musicSearchError: ""
  property string musicSearchMessage: ""
  property bool creatingStation: false
  property string creatingMusicId: ""
  property string createStationError: ""
  property int nativeSearchRevision: 0
  property int nativeSearchInFlight: 0
  property int nativeCreationRevision: 0
  property string pendingActivateStationPath: ""
  signal stationCreated(string stationPath, string stationName)
  readonly property bool deletingPlaylists: deleteStationsProc.running
  property var playlistDeletion: null
  property var paletteColors: ({})
  property string paletteSnapshot: "{}"
  property bool daemonStartAttempted: false
  property bool accountRestarting: false
  readonly property alias account: accountController
  readonly property alias updater: updateController

  UpdateController {
    id: updateController
    currentVersion: root.manifest ? String(root.manifest.version || "") : ""
  }
  property bool wanted: false
  property string displayMode: "full" // "full" or "mini"
  property alias stationSidebarCollapsed: viewPreferences.sidebarCollapsed
  property alias visualizerMode: viewPreferences.visualizerMode
  property alias lyricsOn: viewPreferences.lyricsOn
  property alias useOmarchyTheme: viewPreferences.useOmarchyTheme

  Core.Settings {
    id: viewPreferences
    location: Qt.resolvedUrl("file://" + Quickshell.stateDir + "/micro-pandora-view.ini")
    category: "Player"
    property string backendPreference: "auto"
    property bool sidebarCollapsed: false
    property int visualizerMode: 0
    property bool lyricsOn: true
    property bool useOmarchyTheme: false
    property string lyricsOffsetsJson: "{}"
  }

  property string preferredScreenName: ""
  readonly property var currentPins: nativeMode ? nativePinFile : pithosPinFile
  readonly property string pinsError: currentPins && currentPins.state === "unreadable"
    ? "Could not read the station pins at " + currentPins.path + "."
    : ""

  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "io.github.micro23.micro-pandora"
  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/pithosctl"))
  property var players: Mpris.players ? Mpris.players.values : []
  readonly property var pithosPlayer: legacyActive ? findPithosPlayer() : null
  readonly property var activePlayer: webMode ? webPlayer : pithosPlayer
  property string previousBackend: ""
  property var previousPlayer: null
  function rememberTransport() {
    if (previousBackend !== effectiveBackend && previousPlayer && previousPlayer.canPause && previousPlayer.isPlaying)
      previousPlayer.pause()
    previousBackend = effectiveBackend
    previousPlayer = activePlayer
  }
  onActivePlayerChanged: rememberTransport()
  readonly property bool connected: webMode ? !!webPlayer : !!(status && status.connected)
  onConnectedChanged: {
    if (connected) {
      launchDeadline.stop()
      applyBackendVisibility()
    }
  }
  readonly property bool playing: activePlayer ? activePlayer.isPlaying : !webMode && status.status === "Playing"
  readonly property bool hasMedia: connected && (title !== "" || artist !== "")
  function cleanTrackTitle(raw) {
    if (!raw) return ""
    return String(raw).replace(/\s*[\(\[\{]\s*explicit(\s+version|\s+content)?\s*[\)\]\}]\s*/gi, " ").trim()
  }
  function trackText(key, fallback) {
    if (webMode) return webPlayer ? String(webPlayer[key] || "").slice(0, 1024) : ""
    return String(fallback || (pithosPlayer ? pithosPlayer[key] : "") || "")
  }
  readonly property string title: cleanTrackTitle(trackText("trackTitle", status.title))
  readonly property string artist: trackText("trackArtist", status.artist)
  readonly property string album: cleanTrackTitle(trackText("trackAlbum", status.album))
  readonly property string artUrl: webMode ? String(web.cover.artUrl || "")
    : String(status.artUrl || (pithosPlayer ? pithosPlayer.trackArtUrl : "") || "")
  readonly property string backdropUrl: String(webMode ? (web.cover.backdropUrl || "") : status.backdropUrl || "")
  readonly property var artPalette: webMode ? (web.cover.artPalette || ({})) : paletteColors
  readonly property string stationName: webMode ? "" : String(status.stationName || "")
  readonly property string stationPath: webMode ? "" : String(status.stationPath || "")
  readonly property var stations: webMode ? [] : stationRows
  readonly property bool loved: !webMode && !!status.loved
  readonly property real volume: webMode ? Math.max(0, web.volume) : Api.clampUnit(pithosPlayer && pithosPlayer.volumeSupported
    ? pithosPlayer.volume : status.volume)
  readonly property bool volumeSupported: webMode ? web.volume >= 0 : nativeMode ? !!status.volumeSupported : pithosPlayer ? pithosPlayer.volumeSupported : connected
  readonly property real lengthSeconds: webMode ? (webPlayer && webPlayer.lengthSupported ? webPlayer.length : 0) : Number(status.lengthMs || 0) / 1000
  readonly property real positionSeconds: {
    var value = activePlayer && activePlayer.positionSupported
      ? activePlayer.position : webMode ? 0 : Number(status.positionMs || 0) / 1000
    return Math.max(0, lengthSeconds > 0 ? Math.min(value, lengthSeconds) : value)
  }

  // ── Synced lyrics from lrclib.net ────────────
  readonly property string lyricsHelper: Api.helperPath(Qt.resolvedUrl("../helpers/lyrics"))
  property var lyricLines: []
  // LRCLIB output is capped by helpers/lyrics too; these limits also protect
  // the QML parser if a service or test supplies an oversized response.
  readonly property int maxLyricsTextChars: 200000
  readonly property int maxLyricsLines: 1200
  readonly property int maxLyricsLineChars: 4096
  readonly property int maxLyricsEntries: 1200
  readonly property int maxLyricsTimesPerLine: 8
  readonly property int maxLyricsWordsPerLine: 64
  readonly property int maxLyricsWords: 6000
  readonly property int maxLyricsWordChars: 128
  property string lyricState: "none"
  property string lyricsFetchedKey: ""
  property bool lyricsPanelVisible: false
  readonly property string legacyLyricsKey: title !== "" ? artist + "\u0001" + title : ""
  readonly property string lyricsKey: title !== ""
    ? JSON.stringify([artist, title, album, Math.round(lengthSeconds)]) : ""
  property int lyricFailures: 0
  readonly property bool shouldFetchLyrics: lyricsPanelVisible && lyricsOn && lyricsKey !== ""
  readonly property real lyricsOffsetSeconds: {
    var _ver = lyricsOffsetRevision
    if (!lyricsKey) return 0
    var map = readLyricsOffsets()
    var v = Number(map[lyricsKey] === undefined ? map[legacyLyricsKey] : map[lyricsKey])
    return isFinite(v) ? Math.max(-5.0, Math.min(5.0, v)) : 0
  }
  property int lyricsOffsetRevision: 0

  function readLyricsOffsets() {
    try {
      var parsed = JSON.parse(viewPreferences.lyricsOffsetsJson || "{}")
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {}
    } catch (e) {
      return {}
    }
  }

  function setLyricsOffset(seconds) {
    if (!lyricsKey) return
    var clamped = Math.round(Math.max(-5.0, Math.min(5.0, Number(seconds) || 0)) * 20) / 20
    var map = readLyricsOffsets()
    if (Math.abs(clamped) < 0.01 && map[legacyLyricsKey] === undefined) delete map[lyricsKey]
    else map[lyricsKey] = clamped
    var keys = Object.keys(map)
    if (keys.length > 120) {
      var trimmed = {}
      for (var i = keys.length - 120; i < keys.length; i++) trimmed[keys[i]] = map[keys[i]]
      map = trimmed
    }
    viewPreferences.lyricsOffsetsJson = JSON.stringify(map)
    lyricsOffsetRevision++
  }

  function nudgeLyricsOffset(delta) {
    setLyricsOffset(lyricsOffsetSeconds + (Number(delta) || 0))
  }

  function resetLyricsOffset() {
    setLyricsOffset(0)
  }

  function parseLrcTimestamp(minutes, seconds) {
    var mins = parseInt(minutes, 10)
    var secs = parseFloat(String(seconds).replace(":", "."))
    if (isNaN(mins) || isNaN(secs) || mins < 0 || secs < 0) return 0
    var value = mins * 60 + secs
    if (!isFinite(value)) return 86400
    return Math.max(0, Math.min(86400, value))
  }

  function parseLyricsLrc(rawText) {
    var source = String(rawText || "").slice(0, maxLyricsTextChars)
    var rows = source.split(/\r?\n/, maxLyricsLines)
    var offsetSeconds = 0
    for (var o = 0; o < rows.length; o++) {
      var om = rows[o].match(/^\[offset:\s*([+-]?\d+)\s*\]$/i)
      if (om) {
        var offsetMs = Math.max(-10000, Math.min(10000, parseInt(om[1], 10)))
        offsetSeconds = offsetMs / 1000
      }
    }
    var out = []
    var totalWordTimes = 0
    var lineTagRe = /^\[(\d+):(\d+(?:[.:]\d+)?)\]/
    var wordTagRe = /<(\d+):(\d+(?:[.:]\d+)?)>/g
    for (var i = 0; i < rows.length && out.length < maxLyricsEntries; i++) {
      var line = String(rows[i] || "").slice(0, maxLyricsLineChars)
      if (!line || line.charAt(0) === "#") continue
      var times = []
      var match = line.match(lineTagRe)
      while (match && times.length < maxLyricsTimesPerLine) {
        times.push(Math.max(0, parseLrcTimestamp(match[1], match[2]) - offsetSeconds))
        line = line.slice(match[0].length)
        match = line.match(lineTagRe)
      }
      if (!times.length) continue
      // Discard excess repeated line timestamps in one bounded operation.
      if (match) line = line.replace(/^(?:\[\d+:\d+(?:[.:]\d+)?\])+/, "")

      var body = line.trim().slice(0, maxLyricsLineChars)
      var wordTimes = null
      if (/<\d+:\d+(?:[.:]\d+)?>/.test(body) && times.length === 1
          && totalWordTimes < maxLyricsWords) {
        var parsedWords = []
        var lastIdx = 0
        var pendingTime = times[0]
        var wordTagCount = 0
        wordTagRe.lastIndex = 0

        function appendTimedWords(chunk) {
          var pieces = String(chunk || "").split(/\s+/)
          for (var p = 0; p < pieces.length
              && parsedWords.length < maxLyricsWordsPerLine
              && totalWordTimes + parsedWords.length < maxLyricsWords; p++) {
            if (pieces[p]) {
              parsedWords.push({
                time: pendingTime,
                text: pieces[p].slice(0, maxLyricsWordChars)
              })
            }
          }
        }

        var wm = wordTagRe.exec(body)
        while (wm && wordTagCount < 64
            && totalWordTimes + parsedWords.length < maxLyricsWords) {
          var chunk = body.slice(lastIdx, wm.index).trim()
          if (chunk && pendingTime >= 0) appendTimedWords(chunk)
          pendingTime = Math.max(0, parseLrcTimestamp(wm[1], wm[2]) - offsetSeconds)
          lastIdx = wordTagRe.lastIndex
          wordTagCount++
          wm = wordTagRe.exec(body)
        }
        var tail = body.slice(lastIdx).replace(/<\d+:\d+(?:[.:]\d+)?>/g, " ").trim()
        if (tail) appendTimedWords(tail)
        else if (parsedWords.length && !wm && pendingTime > parsedWords[parsedWords.length - 1].time
                 && parsedWords.length < maxLyricsWordsPerLine && totalWordTimes + parsedWords.length < maxLyricsWords)
          parsedWords.push({ time: pendingTime, text: "", rest: true })
        if (parsedWords.length) {
          wordTimes = parsedWords
          totalWordTimes += parsedWords.length
        }
        body = body.replace(/<\d+:\d+(?:[.:]\d+)?>/g, " ").replace(/\s+/g, " ").trim()
      }

      for (var t = 0; t < times.length && out.length < maxLyricsEntries; t++) {
        var entry = { time: times[t], text: body }
        if (wordTimes && times.length === 1) entry.wordTimes = wordTimes
        out.push(entry)
      }
    }
    out.sort(function(a, b) { return a.time - b.time })
    return out
  }

  function requestLyricsIfNeeded() {
    var active = lyricsPanelVisible && lyricsOn && lyricsKey !== ""
    if (!active) {
      lyricsDebounce.stop()
      lyricFailures = 0
      if (lyricsProc.running) {
        lyricsProc.cancelled = true
        lyricsProc.restartPending = false
        lyricsProc.running = false
      }
      if (!lyricsKey) {
        lyricsFetchedKey = ""
        lyricLines = []
        lyricState = "none"
      } else if (lyricsKey !== lyricsFetchedKey) {
        lyricLines = []
        lyricState = "none"
      }
      return
    }
    if (lyricsKey !== lyricsFetchedKey && !lyricsProc.running) {
      lyricLines = []
      lyricState = "loading"
      lyricsDebounce.interval = 350
      lyricsDebounce.restart()
    }
  }

  onLyricsKeyChanged: {
    lyricFailures = 0
    if (lyricsKey !== lyricsFetchedKey) {
      lyricsFetchedKey = ""
      if (lyricsProc.running) {
        lyricsProc.cancelled = true
        lyricsProc.restartPending = false
        lyricsProc.running = false
      }
    }
    requestLyricsIfNeeded()
  }
  onLyricsPanelVisibleChanged: requestLyricsIfNeeded()
  onLyricsOnChanged: requestLyricsIfNeeded()

  Timer {
    id: lyricsDebounce
    interval: 350
    onTriggered: {
      if (!root.shouldFetchLyrics || root.lyricsKey === root.lyricsFetchedKey) return
      if (lyricsProc.running) {
        lyricsProc.restartPending = true
        lyricsProc.cancelled = true
        lyricsProc.running = false
        return
      }
      lyricsProc.cancelled = false
      lyricsProc.trackKey = root.lyricsKey
      var len = root.lengthSeconds > 0 && root.lengthSeconds < 36000 ? Math.round(root.lengthSeconds) : 0
      lyricsProc.command = ["timeout", "15", root.lyricsHelper, root.artist, root.title, root.album, String(len)]
      lyricsProc.running = true
    }
  }

  readonly property bool canGoNext: activePlayer ? activePlayer.canGoNext : !webMode && !!status.canGoNext
  readonly property bool canPlay: !playing && (webMode ? web.canPlay : activePlayer ? !!activePlayer.canPlay
    : nativeMode || (connected ? !!status.canPlay : legacyActive))
  readonly property bool canPause: playing && (activePlayer ? !!activePlayer.canPause
    : nativeMode ? !!nativeBackend && hasMedia : !!status.canPause)
  readonly property bool canTogglePlayback: playing ? canPause : canPlay
  readonly property bool canStop: connected && (webMode ? web.canStop : activePlayer
    ? !!activePlayer.canControl && activePlayer.playbackState !== MprisPlaybackState.Stopped
    : nativeMode ? !!nativeBackend && !!status.trackId : !!status.canControl && status.status !== "Stopped")
  readonly property bool launching: webMode ? web.opening : launchDeadline.running
  readonly property bool canGoPrevious: false
  readonly property bool showTrackTitle: Api.settingOn(setting("showTrackTitle", "On"), "On")
  readonly property bool showArtistName: Api.settingOn(setting("showArtistName", "Off"), "Off")
  readonly property bool showPausedTrack: Api.settingOn(setting("showPausedTrack", "On"), "On")
  readonly property bool scrollBarText: Api.settingOn(setting("scrollBarText", "Off"), "Off")
  readonly property real maxBarTextWidth: {
    var value = Number(setting("maxBarTextWidth", "240"))
    if (!isFinite(value)) return 240
    if (value <= 0) return 0
    return Math.max(160, Math.min(560, value))
  }
  readonly property bool fixedBarWidth: false
  readonly property var pinnedStations: {
    if (webMode || !currentPins || (nativeMode && !connected)) return []
    var saved = currentPins.pins.slice()
    for (var change of pinSaver.changes) {
      if (change.native !== nativeMode) continue
      if (change.pinned) {
        if (!saved.some(item => Api.stationPath(item) === change.path)) saved.push(change)
      } else {
        saved = saved.filter(item => Api.stationPath(item) !== change.path)
      }
    }
    var live = stations
    var out = []
    for (var i = 0; i < saved.length; i++) {
      var item = saved[i] || {}
      var path = Api.stationPath(item)
      if (!path || Api.isNativeStationPath(path) !== nativeMode) continue
      var name = String(item.name || "")
      var id = String(item.id || "")
      for (var j = 0; j < live.length; j++) {
        if (String(live[j].path) === path) {
          name = live[j].name || name
          id = live[j].id || id
          break
        }
      }
      if (!nativeMode || j < live.length) out.push({ path: path, name: name || "Station", id: id })
    }
    return out
  }
  readonly property var unpinnedStations: {
    var all = stations
    var out = []
    for (var i = 0; i < all.length; i++)
      if (!isPinned(all[i].path)) out.push(all[i])
    return out
  }

  function setting(key, fallback) {
    if (settings && settings[key] !== undefined && settings[key] !== null)
      return settings[key]
    return fallback
  }

  function applySettings(next) {
    if (next && typeof next === "object") settings = next
  }

  function findPithosPlayer() {
    for (var i = 0; i < players.length; i++) {
      var player = players[i]
      var dbus = String(player && player.dbusName || "").toLowerCase()
      var desktop = String(player && player.desktopEntry || "").toLowerCase()
      var identity = String(player && player.identity || "").toLowerCase()
      if (dbus.indexOf("pithos") !== -1 || desktop.indexOf("pithos") !== -1
          || identity.indexOf("pithos") !== -1)
        return player
    }
    return null
  }

  function setUiVisible(surface, visible) {
    var shown = visibleSurfaces.indexOf(surface) !== -1
    if (shown === visible) return
    var first = !uiVisible
    visibleSurfaces = visible ? visibleSurfaces.concat([surface])
      : visibleSurfaces.filter(function(item) { return item !== surface })
    if (visible && first) {
      wanted = true
      daemonStartAttempted = false
      refresh(true)
      ensureDaemon()
    }
  }

  function registerPlayerSurface(surface) {
    if (!surface) return
    if (playerSurfaces.indexOf(surface) === -1)
      playerSurfaces = playerSurfaces.concat([surface])
  }

  function unregisterPlayerSurface(surface) {
    setUiVisible(surface, false)
    playerSurfaces = playerSurfaces.filter(function(item) { return item !== surface })
  }

  // Every helper run gets a time limit so a stuck D-Bus call can't stall the shell.
  function helperCommand(seconds, args) {
    return ["timeout", "-k", "5", String(seconds), helper].concat(args)
  }

  function runHelper(args) {
    if (!legacyActive) return
    var queue = pendingActions.slice()
    if (args[0] === "volume" && queue.length && queue[queue.length - 1][0] === "volume")
      queue[queue.length - 1] = args
    else queue.push(args)
    pendingActions = queue
    startHelper()
  }

  function startHelper() {
    if (!legacyActive || helperProc.running || !pendingActions.length) return
    var action = pendingActions[0]
    pendingActions = pendingActions.slice(1)
    helperProc.action = action[0]
    helperProc.command = helperCommand(action[0] === "reconnect" ? 24 : 12, action)
    helperProc.start()
  }

  function reportCommandError(message) {
    commandError = String(message || "Pithos command failed.").trim()
    errorTimeout.restart()
  }

  function applyStatus(parsed) {
    var incomingStations = parsed.stations
    var preserveCachedStations = legacyActive && stationRows.length > 0
      && Array.isArray(incomingStations) && incomingStations.length === 0
      && (!parsed.connected || Date.now() < preserveStationsUntil)
    var nextStations = preserveCachedStations ? stationRows : incomingStations
    if (Array.isArray(incomingStations) && incomingStations.length > 0)
      preserveStationsUntil = 0
    var incomingPalette = parsed.artPalette || ({})
    var stationKey = Array.isArray(nextStations) ? JSON.stringify(nextStations) : stationSnapshot
    var paletteKey = parsed.artPalette === undefined || incomingPalette === paletteColors
      ? paletteSnapshot : JSON.stringify(incomingPalette)
    if (stationKey !== stationSnapshot) {
      stationSnapshot = stationKey
      stationRows = nextStations
      if (pendingActivateStationPath !== "") {
        for (var k = 0; k < nextStations.length; k++) {
          if (String(nextStations[k].path || "") === pendingActivateStationPath) {
            var targetPath = pendingActivateStationPath
            pendingActivateStationPath = ""
            var generation = backendGeneration
            Qt.callLater(function() {
              if (generation === root.backendGeneration) root.activateStation(targetPath)
            })
            break
          }
        }
      }
    }
    if (paletteKey !== paletteSnapshot) {
      paletteSnapshot = paletteKey
      paletteColors = incomingPalette
    }
    if (parsed.backdropUrl === undefined && parsed.artUrl === status.artUrl)
      parsed.backdropUrl = status.backdropUrl || ""
    status = parsed
  }

  function refresh(forceStations) {
    if (!legacyActive || (!account.ready && !pithosPlayer) || accountRestarting || deletingPlaylists) return
    if (statusProc.running) {
      statusProc.refreshStationsPending = statusProc.refreshStationsPending || forceStations === true
      return
    }
    const withStations = forceStations === true || Date.now() >= stationRefreshAt
    const args = [withStations ? "status" : "status-lite"]
    // Retry artwork if Pithos was still writing the cover on the last poll.
    if (status.artUrl && Object.keys(paletteColors).length) args.push(status.artUrl)
    statusProc.command = helperCommand(15, args)
    statusProc.start()
  }

  function play() {
    if (!canPlay) return
    if (webMode) web.play()
    else if (activePlayer) activePlayer.play()
    else if (nativeMode) {
      if (connected && nativeBackend && (hasMedia || stationPath)) nativeBackend.resume()
      else openFullPlayer("", connected ? "stations" : "setup")
    } else if (connected) runHelper(["play"])
    else if (account.ready && account.email) launchPithos()
    else openFullPlayer("", "setup")
  }

  function pause() {
    if (!canPause) return
    if (activePlayer) activePlayer.pause()
    else if (nativeMode) nativeBackend.pause()
    else runHelper(["pause"])
  }

  function stopPlayback() {
    if (!canStop) return
    if (webMode) web.stop()
    else if (activePlayer) activePlayer.stop()
    else if (nativeMode) nativeBackend.stop()
    else runHelper(["stop"])
  }

  function togglePlayback() {
    if (playing) pause()
    else play()
  }

  function next() {
    if (nativeMode) {
      if (nativeBackend && canGoNext) nativeBackend.next()
      return
    }
    if (webMode) {
      if (webPlayer && webPlayer.canGoNext) webPlayer.next()
      return
    }
    if (pithosPlayer && pithosPlayer.canGoNext) pithosPlayer.next()
    else runHelper(["next"])
    Qt.callLater(refresh)
  }

  function rate(action) {
    if (!status.trackId) return
    if (nativeBackend) {
      if (!canRate || action === "tired") return
      var values = { love: "UP", unrate: "", ban: "DOWN" }
      nativeBackend.rate(String(status.trackId), values[action])
    } else {
      runHelper([action, String(status.trackId)])
    }
  }

  function love() { rate("love") }
  function unrate() { rate("unrate") }
  function toggleLove() { loved ? unrate() : love() }
  function ban() { thumbedDown ? unrate() : rate("ban") }
  function tired() { rate("tired") }

  function setVolume(value) {
    if (webMode) { web.setVolume(value); return }
    var target = Api.clampUnit(value)
    if (nativeBackend) {
      if (volumeSupported) nativeBackend.setVolume(target)
    } else if (pithosPlayer && pithosPlayer.volumeSupported) pithosPlayer.volume = target
    else if (connected) runHelper(["volume", String(target)])
  }

  function adjustVolume(delta) {
    setVolume(volume + delta)
  }

  function activateStation(path) {
    if ((!nativeBackend && !legacyActive) || !path) return
    if (nativeBackend) {
      nativeBackend.play(String(path))
      return
    }
    runHelper(["station", String(path)])
    Qt.callLater(refresh)
  }

  function clearMusicSearch() {
    if (nativeBackend) nativeSearchRevision++
    musicSearchQuery = ""
    musicSearchResults = []
    musicSearchError = ""
    musicSearchMessage = ""
    musicSearching = false
    if (musicSearchProc.running) {
      musicSearchProc.restartPending = false
      musicSearchProc.running = false
    }
  }

  function searchPandoraMusic(query) {
    if (!nativeBackend && !legacyActive) return
    var needle = String(query || "").trim()
    if (!needle) {
      clearMusicSearch()
      return
    }
    musicSearchQuery = needle
    musicSearchError = ""
    musicSearchMessage = ""
    musicSearching = true
    if (nativeBackend) {
      nativeSearchRevision++
      musicSearchResults = []
      startNativeSearch()
      return
    }
    if (musicSearchProc.running) {
      musicSearchProc.restartPending = true
      musicSearchProc.running = false
      return
    }
    musicSearchProc.activeQuery = needle
    musicSearchProc.command = helperCommand(20, ["search-music", needle])
    musicSearchProc.start()
  }

  function startNativeSearch() {
    if (!nativeBackend || nativeSearchInFlight || musicSearchQuery === "") return
    if (nativeBackend.search(nativeSearchRevision, musicSearchQuery.slice(0, 128))) {
      nativeSearchInFlight = nativeSearchRevision
    } else {
      musicSearching = false
      musicSearchError = "Pandora is not connected."
    }
  }

  function createPandoraStation(musicId, playAfter) {
    if (!nativeBackend && !legacyActive) return
    var token = String(musicId || "").trim()
    if (!token || creatingStation || (legacyActive && createStationProc.running)) return
    creatingStation = true
    creatingMusicId = token
    createStationError = ""
    musicSearchMessage = ""
    if (nativeBackend) {
      if (!playAfter) {
        finishStationCreation(null, "Pandora adds a station when you start playing it.", false)
      } else if (!nativeBackend.createStation(++nativeCreationRevision, token)) {
        finishStationCreation(null, "Pandora is not connected.", false)
      }
      return
    }
    createStationProc.playAfter = !!playAfter
    createStationProc.command = helperCommand(30, ["create-station", token])
    createStationProc.start()
  }

  function finishStationCreation(station, error, playAfter) {
    creatingStation = false
    creatingMusicId = ""
    if (error) {
      createStationError = error
      return
    }
    if (!station || !station.id) {
      createStationError = "Station was created, but its details were unavailable."
      refresh(true)
      return
    }
    createStationError = ""
    var name = String(station.name || "")
    var path = String(station.path || "")
    musicSearchMessage = "Added \"" + (name || "station") + "\" to your stations."
    if (playAfter && path) pendingActivateStationPath = path
    if (legacyActive) preserveStationsUntil = Date.now() + 25000
    stationCreated(path, name)
    refresh(true)
  }

  function deletePlaylists(ids) {
    if (!legacyActive) return
    if (deletingPlaylists || !ids.length) return
    playlistDeletion = null
    deleteStationsProc.requestedIds = ids.slice()
    deleteStationsProc.command = helperCommand(48, ["delete-stations"].concat(ids))
    deleteStationsProc.start()
  }

  function finishPlaylistDeletion(ids, result) {
    const removed = new Set(result && Array.isArray(result.deleted) ? result.deleted : [])
    const failed = new Set(result && Array.isArray(result.errors)
      ? result.errors.map(entry => entry && entry.id) : [])
    const confirmed = ids.filter(id => removed.has(id))
    const rejected = ids.filter(id => !removed.has(id) && failed.has(id))
    const unknown = ids.length - confirmed.length - rejected.length
    if (confirmed.length && Array.isArray(stationRows) && stationRows.length) {
      const remaining = stationRows.filter(item => !item || !removed.has(String(item.id || "")))
      if (remaining.length !== stationRows.length) {
        stationRows = remaining
        stationSnapshot = JSON.stringify(remaining)
      }
    }
    if (confirmed.length > 0 || unknown > 0) {
      preserveStationsUntil = Date.now() + 25000
      if (confirmed.length > 0 && currentPins) currentPins.reload()
    }
    const messages = ["Removed " + confirmed.length + (confirmed.length === 1 ? " playlist." : " playlists.")]
    if (rejected.length) messages.push(rejected.length + " failed or were skipped.")
    if (unknown) messages.push("Could not confirm " + unknown + ". Check your stations before retrying.")
    playlistDeletion = {
      deleted: confirmed,
      failed: rejected.length > 0 || unknown > 0,
      message: messages.join(" ")
    }
    refresh(true)
  }

  function isPinned(path) {
    var list = pinnedStations
    var key = String(path || "")
    for (var i = 0; i < list.length; i++)
      if (String(list[i].path) === key) return true
    return false
  }

  function togglePin(station) {
    if ((!nativeMode && !legacyActive) || !station || currentPins.state !== "ok") return
    var path = Api.stationPath(station)
    if (!path || Api.isNativeStationPath(path) !== nativeMode) return
    pinSaver.changes = pinSaver.changes.concat([{
      native: nativeMode,
      path: path,
      name: String(station.name || ""),
      id: String(station.id || ""),
      pinned: !isPinned(path)
    }])
    if (!pinSaver.running) pinSaver.running = true
  }

  function launchPithos() {
    if (!legacyActive) return
    if (launching || !account.ready || !account.email || account.busy) return
    commandError = ""
    daemonStartAttempted = true
    runHelper(["launch"])
    launchDeadline.restart()
  }

  function ensureDaemon() {
    if (!wanted) return
    if (connected) return
    launchPithos()
  }

  function reconnectAccount() {
    if (!legacyActive) return
    accountRestarting = true
    daemonStartAttempted = true
    commandError = ""
    applyStatus({})
    runHelper(["reconnect"])
  }

  function applyBackendVisibility() {
    if (!legacyActive) return
    if (account.ready && !account.showBackend && !account.changingWindow)
      runHelper(["hide"])
  }

  function stopAndQuit() {
    if (webMode) {
      if (webPlayer && webPlayer.canPause && webPlayer.isPlaying) webPlayer.pause()
      return
    }
    wanted = false
    daemonStartAttempted = true
    launchDeadline.stop()
    if (nativeBackend) {
      nativeBackend.stop()
      return
    }
    if (pithosPlayer) {
      if (pithosPlayer.canPause) pithosPlayer.pause()
      else if (pithosPlayer.canTogglePlaying && pithosPlayer.isPlaying)
        pithosPlayer.togglePlaying()
    }
    runHelper(["quit"])
  }

  function focusedScreenName() {
    var monitor = Hyprland.focusedMonitor
    return monitor ? String(monitor.name || "") : ""
  }

  function rememberScreen(screenName) {
    var name = String(screenName || "")
    if (name) preferredScreenName = name
    if (!preferredScreenName) preferredScreenName = focusedScreenName()
    return preferredScreenName
  }

  function screenByName(name) {
    var want = String(name || "")
    if (!want) return null
    var screens = Quickshell.screens
    if (!screens) return null
    for (var i = 0; i < screens.length; i++) {
      if (screens[i] && String(screens[i].name) === want) return screens[i]
    }
    return null
  }

  function miniSurface(screenName) {
    var fallback = null
    for (var i = 0; i < playerSurfaces.length; i++) {
      var surface = playerSurfaces[i]
      if (!surface || !surface.miniPlayerEnabled) continue
      if (surface.thisScreenName() === screenName) return surface
      if (!fallback) fallback = surface
    }
    return fallback
  }

  function enterMini(screenName) {
    var surface = miniSurface(screenName)
    if (!surface) return false
    rememberScreen(surface.thisScreenName())
    displayMode = "mini"
    surface.openMiniPopup()
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    return true
  }

  function openFullPlayer(screenName, page) {
    if (!shell) return
    rememberScreen(screenName || focusedScreenName())
    for (var i = 0; i < playerSurfaces.length; i++) {
      var surface = playerSurfaces[i]
      if (surface && surface.opened) surface.close()
    }
    displayMode = "full"
    var payload = JSON.stringify({page: page || ""})
    if (typeof shell.summon === "function") shell.summon(pluginId, payload)
    else if (typeof shell.toggle === "function") shell.toggle(pluginId, payload)
  }

  // Hyprland window dispatch helpers for tile/float and screen pinning.
  readonly property string windowMatch: "title:^(Micro-Pandora)$"
  function hyprWindow(call, args) {
    return "dispatch hl.dsp.window." + call + "({ " + (args ? args + ", " : "")
      + "window = \"" + windowMatch + "\" })"
  }
  function layoutBatch() {
    if (windowTiled) return [hyprWindow("float", "action = \"unset\"")]
    return [
      hyprWindow("float", "action = \"set\""),
      hyprWindow("resize", "x = 1440, y = 900, relative = false"),
      hyprWindow("center", "")
    ]
  }
  function runHypr(steps) {
    pinMonProc.command = ["timeout", "5", "hyprctl", "--batch", steps.join("; ")]
    pinMonProc.running = true
  }

  // Tiled or floating full player, remembered in its own small file.
  property bool windowTiled: false
  function setWindowTiled(on) {
    windowTiled = !!on
    windowFile.setText(JSON.stringify({ tiled: windowTiled }) + "\n")
    runHypr(layoutBatch())
  }

  function pinWindowToPreferredScreen() {
    var name = String(preferredScreenName || "")
    // Monitor names go into a hyprctl batch string; allow only plain names.
    if (!name || name === focusedScreenName() || !/^[A-Za-z0-9_.-]+$/.test(name)) return
    var steps = [hyprWindow("move", "monitor = \"" + name + "\"")]
    runHypr(steps.concat(windowTiled ? layoutBatch() : [hyprWindow("center", "")]))
  }

  IpcHandler {
    target: root.pluginId + ".player"
    function togglePlayer(): string {
      if (!root.shell) return "unavailable"
      if (typeof root.shell.toggle === "function") {
        root.shell.toggle(root.pluginId, "{}")
        return "ok"
      }
      return "unavailable"
    }
    function toggleMiniPlayer(): string {
      var surface = root.miniSurface(root.focusedScreenName())
      if (!surface) return "unavailable"
      if (surface.opened) surface.close()
      else root.enterMini(surface.thisScreenName())
      return "ok"
    }
    function toggleFullPlayer(): string {
      root.openFullPlayer()
      return "ok"
    }
    function openFromLauncher(): string {
      root.openFullPlayer()
      return "ok"
    }
    function setVisualizer(mode: int): string { root.visualizerMode = mode; return "ok" }
    function toggleLyrics(): string { root.lyricsOn = !root.lyricsOn; return "ok" }
    function openSettings(): string {
      root.openFullPlayer("", "setup")
      return "ok"
    }
    function playPause(): string { root.togglePlayback(); return "ok" }
    function play(): string {
      if (!root.canPlay) return "unavailable"
      root.play()
      return "ok"
    }
    function pause(): string {
      if (!root.canPause) return "unavailable"
      root.pause()
      return "ok"
    }
    function stop(): string {
      if (!root.canStop) return "unavailable"
      root.stopPlayback()
      return "ok"
    }
    function next(): string { root.next(); return "ok" }
    function love(): string { root.toggleLove(); return "ok" }
  }

  component LegacyJob: Process {
    property int generation: -1
    readonly property bool current: root.legacyActive && generation === root.backendGeneration
    function start() {
      generation = root.backendGeneration
      running = true
    }
  }

  LegacyJob {
    id: statusProc
    property bool refreshStationsPending: false
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    stderr: StdioCollector { id: statusErr; waitForEnd: true }
    onExited: function(code) {
      if (!current || root.accountRestarting || root.deletingPlaylists) {
        refreshStationsPending = false
        if (!current && root.legacyActive) Qt.callLater(root.refresh, true)
        return
      }
      var parsed = Api.parseStatus(statusOut.text)
      if (parsed && code === 0) {
        root.statusError = ""
        root.applyStatus(parsed)
        if (Array.isArray(parsed.stations))
          root.stationRefreshAt = parsed.connected && parsed.stations.length > 0
            ? Date.now() + (root.uiVisible ? 25000 : 90000) : 0
        if (!parsed.connected && root.wanted && !root.daemonStartAttempted) {
          root.ensureDaemon()
        }
      } else {
        root.statusError = String(statusErr.text || "Could not read Pithos.").trim()
      }
      if (refreshStationsPending) {
        refreshStationsPending = false
        Qt.callLater(root.refresh, true)
      }
    }
  }

  LegacyJob {
    id: helperProc
    property string action: ""
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { id: helperErr; waitForEnd: true }
    onExited: function(code) {
      if (!current) {
        if (root.legacyActive) Qt.callLater(root.startHelper)
        return
      }
      if (action === "reconnect") {
        root.accountRestarting = false
        accountController.reconnectFinished(code === 0 ? ""
          : String(helperErr.text || "Could not reconnect Pandora.").trim())
      }
      if ((action === "launch" || action === "open") && (code !== 0 || root.connected))
        launchDeadline.stop()
      if (code !== 0) root.reportCommandError(helperErr.text)
      root.refresh(action === "reconnect")
      Qt.callLater(root.startHelper)
    }
  }

  Process {
    id: pinMonProc
  }

  LegacyJob {
    id: musicSearchProc
    property string activeQuery: ""
    property bool restartPending: false
    stdout: StdioCollector { id: musicSearchOut; waitForEnd: true }
    stderr: StdioCollector { id: musicSearchErr; waitForEnd: true }
    onExited: function(code) {
      var pending = restartPending
      restartPending = false
      if (!root.legacyActive) return
      if (!current || pending || (activeQuery !== root.musicSearchQuery && root.musicSearchQuery !== "")) {
        if (root.musicSearchQuery !== "") {
          activeQuery = root.musicSearchQuery
          command = root.helperCommand(20, ["search-music", root.musicSearchQuery])
          start()
        }
        return
      }
      root.musicSearching = false
      if (root.musicSearchQuery === "") return
      if (code !== 0) {
        root.musicSearchResults = []
        root.musicSearchError = String(musicSearchErr.text || "Could not search Pandora.").trim()
        return
      }
      var parsed = Api.parseStatus(musicSearchOut.text)
      if (!parsed || !Array.isArray(parsed.results)) {
        root.musicSearchResults = []
        root.musicSearchError = "Could not read Pandora search results."
        return
      }
      root.musicSearchError = ""
      root.musicSearchResults = parsed.results
    }
  }

  LegacyJob {
    id: deleteStationsProc
    property var requestedIds: []
    stdout: StdioCollector { id: deleteStationsOut; waitForEnd: true }
    onExited: if (current) root.finishPlaylistDeletion(requestedIds, Api.parseStatus(deleteStationsOut.text))
  }

  LegacyJob {
    id: createStationProc
    property bool playAfter: true
    stdout: StdioCollector { id: createStationOut; waitForEnd: true }
    stderr: StdioCollector { id: createStationErr; waitForEnd: true }
    onExited: function(code) {
      if (!current) return
      var parsed = code === 0 ? Api.parseStatus(createStationOut.text) : null
      var error = code === 0 ? "" : String(createStationErr.text || "Could not add station.").trim()
      root.finishStationCreation(parsed && parsed.station, error, playAfter)
    }
  }

  Process {
    id: lyricsProc
    property bool cancelled: false
    property string trackKey: ""
    property bool restartPending: false
    stdout: StdioCollector { id: lyricsOut; waitForEnd: true }
    stderr: StdioCollector { id: lyricsErr; waitForEnd: true }
    onExited: function(code) {
      var pending = restartPending
      restartPending = false
      if (pending || cancelled || trackKey !== root.lyricsKey) {
        if (root.shouldFetchLyrics && root.lyricsKey !== root.lyricsFetchedKey) {
          lyricsDebounce.interval = 350
          lyricsDebounce.restart()
        }
        return
      }
      if (!root.shouldFetchLyrics) return
      if (code !== 0) {
        root.lyricLines = []
        root.lyricState = "unavailable"
        console.warn("Micro-Pandora lyrics lookup failed:", lyricsErr.text.trim() || ("exit " + code))
        root.lyricFailures++
        if (root.lyricFailures <= 3) {
          lyricsDebounce.interval = 1500 * Math.pow(2, root.lyricFailures - 1)
          lyricsDebounce.restart()
        }
        return
      }
      root.lyricFailures = 0
      root.lyricsFetchedKey = trackKey
      var out = root.parseLyricsLrc(lyricsOut.text)
      root.lyricLines = out
      root.lyricState = out.length ? "ready" : "none"
    }
  }

  AccountController {
    id: accountController
    helper: root.helper
    active: root.legacyActive
    hasStations: root.connected && root.stations.length > 0
    onReconnectRequested: root.reconnectAccount()
    onReadyChanged: {
      if (!ready || !root.legacyActive) return
      root.applyBackendVisibility()
      root.refresh()
      root.ensureDaemon()
    }
  }

  onNativeBackendChanged: {
    if (nativeMode && nativeBackend) applyStatus(Object.assign({}, nativeBackend.snapshot, { stations: nativeBackend.stationLibrary }))
  }

  Connections {
    target: root.nativeBackend
    function onSnapshotChanged() {
      if (root.nativeMode && root.nativeBackend) root.applyStatus(root.nativeBackend.snapshot)
    }
    function onErrorChanged() { root.statusError = root.nativeBackend.error }
    function onReadyChanged() {
      if (root.nativeBackend.ready) return
      root.nativeSearchInFlight = 0
      if (root.musicSearching) {
        root.musicSearching = false
        root.musicSearchError = "Pandora is not connected."
      }
      if (root.creatingStation) root.finishStationCreation(null, "Pandora is not connected.", false)
    }
    function onStationResponse(message) {
      if (message.type === "search" && message.request === root.nativeSearchInFlight) {
        root.nativeSearchInFlight = 0
        if (message.request !== root.nativeSearchRevision) {
          root.startNativeSearch()
          return
        }
        root.musicSearching = false
        root.musicSearchError = String(message.error || "")
        root.musicSearchResults = Array.isArray(message.results) ? message.results : []
      } else if (message.type === "create" && root.creatingStation && message.request === root.nativeCreationRevision) {
        root.finishStationCreation(message.station, String(message.error || ""), false)
      }
    }
  }

  Timer {
    id: poll
    interval: root.launching ? 700 : root.uiVisible ? 1200 : 4000
    repeat: true
    running: root.legacyActive && (root.uiVisible || root.connected || !!root.pithosPlayer || root.launching)
    onTriggered: root.refresh()
  }

  Timer {
    id: launchDeadline
    interval: 15000
    onTriggered: {
      root.refresh()
      if (!root.connected) root.reportCommandError("Pandora has not connected yet. Check Settings to try again.")
    }
  }

  Timer {
    id: errorTimeout
    interval: 8000
    onTriggered: root.commandError = ""
  }

  Timer {
    interval: 100
    repeat: true
    running: root.uiVisible && root.playing && !!root.activePlayer && root.activePlayer.positionSupported
    onTriggered: root.activePlayer.positionChanged()
  }

  Connections {
    target: root.pithosPlayer
    function onPostTrackChanged() { root.refresh() }
    function onPlaybackStateChanged() { root.refresh() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.legacyActive || event.name !== "openwindow" || !root.account.ready || root.account.showBackend ||
          root.account.changingWindow) return
      var windowClass = String(event.data || "").split(",")[2]
      if (/^(pithos|io\.github\.pithos)$/i.test(windowClass || "")) hideNewWindow.restart()
    }
  }

  Timer {
    id: hideNewWindow
    interval: 100
    onTriggered: root.applyBackendVisibility()
  }

  // Send one change at a time so other pins on disk are preserved.
  Process {
    id: pinSaver
    property var changes: []
    command: ["timeout", "-k", "5", "10", Api.helperPath(Qt.resolvedUrl("../helpers/pins_store.py")),
      changes.length && changes[0].native ? "--native" : "--pithos"]
    stdinEnabled: true
    stdout: StdioCollector { id: pinSaverOut; waitForEnd: true }
    stderr: StdioCollector { id: pinSaverErr; waitForEnd: true }
    onStarted: {
      write(JSON.stringify(changes[0]))
      stdinEnabled = false
    }
    onExited: function(code) {
      stdinEnabled = true
      var result = code === 0 ? Api.parseStatus(pinSaverOut.text) : null
      var file = changes[0].native ? nativePinFile : pithosPinFile
      if (result && Array.isArray(result.pins)) file.pins = result.pins
      else root.reportCommandError(pinSaverErr.text || "Could not save pins.")
      changes = changes.slice(1)
      if (changes.length) running = true
      file.reload()
    }
  }

  component PinsFile: FileView {
    property var pins: []
    property string state: "loading"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var saved = Api.readPinnedStations(text())
      pins = saved || []
      state = saved ? "ok" : "unreadable"
    }
    onLoadFailed: function(error) {
      pins = []
      state = error === FileViewError.FileNotFound ? "ok" : "unreadable"
    }
  }
  PinsFile {
    id: pithosPinFile
    path: Quickshell.env("HOME") + "/.config/omarchy/omapandora-pins.json"
  }
  PinsFile {
    id: nativePinFile
    path: Quickshell.env("HOME") + "/.config/omarchy/micro-pandora-native-pins.json"
  }

  Component.onCompleted: refresh()
  onPithosPlayerChanged: refresh(true)
  onBackendInstanceKeyChanged: {
    rememberTransport()
    ++backendGeneration
    pendingActions = []
    pendingActivateStationPath = ""
    accountRestarting = false
    daemonStartAttempted = false
    commandError = statusError = ""
    launchDeadline.stop()
    clearMusicSearch()
    ++nativeCreationRevision
    nativeSearchInFlight = 0
    creatingStation = false
    creatingMusicId = ""
    createStationError = ""
    playlistDeletion = null
    stationRefreshAt = 0
    preserveStationsUntil = 0
    applyStatus({stations: [], artPalette: {}})
    if (nativeMode && nativeBackend)
      applyStatus(Object.assign({}, nativeBackend.snapshot, {stations: nativeBackend.stationLibrary}))
    if (legacyActive) refresh(true)
  }

  FileView {
    id: windowFile
    path: Quickshell.env("HOME") + "/.config/omarchy/micro-pandora-window.json"
    printErrors: false
    atomicWrites: true
    onLoaded: {
      try { root.windowTiled = JSON.parse(text()).tiled === true } catch (e) { root.windowTiled = false }
    }
  }
}
