import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Api.js" as Api
import "../mini" as Mini

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var settings: ({})
  readonly property alias nativeBackend: player
  readonly property alias account: accountController
  readonly property alias updater: updateController

  property var status: ({})
  property string commandError: ""
  readonly property string lastError: commandError || player.error || pinsError
  readonly property alias reconnecting: transport.reconnecting
  property var playerSurfaces: []
  property var stationRows: []
  property string stationSnapshot: "[]"
  property var stationCoverFiles: ({})
  function savedStationCover(url, tile) {
    const file = stationCoverFiles[String(url || "")]
    // Only visual tiles need to distinguish an active request from a miss.
    // Media, CarPlay and widgets continue to receive a local file or "".
    return tile && file === null ? "pending" : file || ""
  }
  // Both standalone desktops and Quickshell return matches through the
  // native player link. Only the currently visible search consumes them.
  readonly property bool radioAvailable: connected && !personalActive
    && (typeof AppPlatform === "undefined" || (!AppPlatform.tv && !AppPlatform.mobile))
  signal radioMatches(string term, var rows)
  function searchRadio(term, limit) {
    return radioAvailable && !!term && player.send("radio-search", {query: term, limit: limit || 30})
  }
  function rejectRadioLogo(source) {
    if (liveRadio && source && source === artUrl)
      player.send("radio-logo-failed", {station: stationPath, source: source})
  }
  property var musicSearchResults: []
  property string musicSearchQuery: ""
  property bool musicSearching: false
  property string musicSearchError: ""
  property string musicSearchMessage: ""
  property bool creatingStation: false
  property string creatingMusicId: ""
  property string pinAfterSave: ""
  property string createStationError: ""
  property int nativeSearchRevision: 0
  property int nativeSearchInFlight: 0
  property int nativeCreationRevision: 0
  property int editRevision: 0
  property bool editBusy: false
  property string removingRadioPin: ""
  property string editError: ""
  signal stationEdited()

  function editStation(station, action, name) {
    if (editBusy || !connected || !station) return
    editError = ""
    removingRadioPin = action === "remove" && station.live && isPinned(station.path) ? station.pinKey || "" : ""
    editBusy = player.send("edit-station", {request: ++editRevision, key: station.path,
      original: station.name, action: action, name: name})
    if (!editBusy) editError = "Pandora is not connected."
  }
  signal stationCreated(string stationPath, string stationName)
  signal stationPickPlaying()
  property string pendingStationPick: ""
  property string savedPlaybackRetry: ""
  readonly property string savedPlaybackMessage: savedPlaybackRetry
    ? "Station saved. Playback couldn’t start." : ""
  function retrySavedPlayback() {
    const path = savedPlaybackRetry
    if (!path || !connected || pendingStationPick) return
    if (!stations.some(s => s.path === path)) {
      savedPlaybackRetry = ""
      return
    }
    commandError = ""
    activateStation(path)
  }

  // Only an explicit selection can dismiss the list. Consume it once, so
  // resume, track changes and status updates never close a reopened drawer.
  function finishStationPickIfPlaying() {
    if (!pendingStationPick || !playing || stationPath !== pendingStationPick) return
    rememberStation(pendingStationPick)
    pendingStationPick = ""
    if (autoHideStations) stationPickPlaying()
  }
  property var paletteColors: ({})
  property string paletteSnapshot: "{}"

  // Replacement bars get a panel-only shell API. Share just the mini player's
  // display state and controls, keeping account and backend access in the service.
  QtObject {
    id: miniControls
    readonly property alias sessionPending: root.sessionPending
    readonly property alias connected: root.connected
    readonly property alias playing: root.playing
    readonly property alias liveRadio: root.liveRadio
    readonly property alias radioCaption: root.radioCaption
    readonly property alias radioError: root.radioError
    readonly property alias radioSong: root.radioSong
    readonly property alias radioBadge: root.radioBadge
    readonly property alias stationPath: root.stationPath
    readonly property alias startingRadio: root.startingRadio
    function rejectRadioLogo(source) { root.rejectRadioLogo(source) }
    readonly property alias reconnecting: root.reconnecting
    readonly property alias hasMedia: root.hasMedia
    readonly property alias playerAvailable: root.playerAvailable
    readonly property alias canRate: root.canRate
    readonly property alias canSnooze: root.canSnooze
    readonly property alias thumbedDown: root.thumbedDown
    readonly property alias loved: root.loved
    readonly property alias volumeSupported: root.volumeSupported
    readonly property alias canTogglePlayback: root.canTogglePlayback
    readonly property alias canStop: root.canStop
    readonly property alias canGoNext: root.canGoNext
    readonly property alias useOmarchyTheme: root.useOmarchyTheme
    readonly property alias title: root.title
    readonly property alias artist: root.artist
    readonly property alias album: root.album
    readonly property alias stationName: root.stationName
    readonly property alias orderedStations: root.orderedStations
    readonly property int pinCount: root.pinnedStations.length
    function savedStationCover(url, tile) { return root.savedStationCover(url, tile) }
    function activateStation(path) { root.activateStation(path) }
    readonly property alias backdropUrl: root.backdropUrl
    readonly property alias artUrl: root.artUrl
    readonly property alias artPalette: root.artPalette
    readonly property alias lastError: root.lastError
    readonly property alias volume: root.volume
    readonly property alias lastAudibleVolume: root.lastAudibleVolume
    readonly property alias lengthSeconds: root.lengthSeconds
    readonly property alias positionSeconds: root.positionSeconds
    readonly property alias showTrackTitle: root.showTrackTitle
    readonly property alias showArtistName: root.showArtistName
    readonly property alias showPausedTrack: root.showPausedTrack
    readonly property alias scrollBarText: root.scrollBarText
    readonly property alias maxBarTextWidth: root.maxBarTextWidth
    readonly property var status: ({skipReason: root.status.skipReason || ""})

    function play() { root.play() }
    function pause() { root.pause() }
    function togglePlayback() { root.togglePlayback() }
    function stopPlayback() { root.stopPlayback() }
    function stopAndQuit() { root.stopAndQuit() }
    function activatePlayer() { root.activatePlayer() }
    function next() { root.next() }
    function snooze() { root.snooze() }
    function toggleLove() { root.toggleLove() }
    function ban() { root.ban() }
    function setVolume(value) { root.setVolume(value) }
    function adjustVolume(delta) { root.adjustVolume(delta) }
    function openFullPlayer(screen, page) { root.openFullPlayer(screen, page) }
    function applySettings(settings) { root.applySettings(settings) }
    function registerPlayerSurface(surface) { root.registerPlayerSurface(surface) }
    function unregisterPlayerSurface(surface) { root.unregisterPlayerSurface(surface) }

    Component.onCompleted: Mini.MiniPlayerLink.controls = miniControls
    Component.onDestruction: {
      if (Mini.MiniPlayerLink.controls === miniControls) Mini.MiniPlayerLink.controls = null
    }
  }

  AccountController { id: accountController }

  UpdateController {
    id: updateController
    currentVersion: root.manifest ? String(root.manifest.version || "") : ""
  }

  property alias stationSidebarCollapsed: viewPreferences.sidebarCollapsed
  readonly property alias listening: listeningState
  ListeningState {
    id: listeningState
    service: root
    preferences: viewPreferences
    onClearStationHistory: {
      root.recentPaths = []
      if (root.libraryScope) viewPreferences.setValue("recent/" + root.libraryScope, "[]")
    }
  }
  property alias motionChoice: viewPreferences.motionChoice
  property alias visualizerMode: viewPreferences.visualizerMode
  property alias lyricsOn: viewPreferences.lyricsOn
  property alias winampSkin: viewPreferences.winampSkin
  property alias winampEnabled: viewPreferences.winampEnabled
  property alias useOmarchyTheme: viewPreferences.useOmarchyTheme
  property alias autoHideStations: viewPreferences.autoHideStations

  Core.Settings {
    id: viewPreferences
    location: Qt.resolvedUrl("file://" + Quickshell.stateDir + "/micro-pandora-view.ini")
    category: "Player"
    property bool sidebarCollapsed: false
    // Settings use this only when no mode is saved; 0 remains Spectrum.
    property string motionChoice: "full"
    property string favoriteEffects: ""
    property real visualIntensity: 1
    property string localRegion: ""
    property bool scheduledTheme: false
    property string manualTheme: "album"
    property string stationCollections: "{}"
    property int visualizerMode: 8 // Random, matching Visualizer.randomId
    property bool lyricsOn: true
    property bool autoHideStations: true
    property int winampSkin: 0
    property bool winampEnabled: false
    property bool useOmarchyTheme: false
    property string lyricsOffsetsJson: "{}"
    property string stationOrderJson: "{}"
  }

  // Store only confirmed picks and opaque station IDs. Resolve the current
  // name and artwork from this listener's library, never from history.
  readonly property string libraryScope: radioAvailable ? String(status.libraryScope || "") : ""
  property var recentPaths: []
  onLibraryScopeChanged: {
    recentPaths = []
    if (!libraryScope) return
    try {
      const paths = JSON.parse(viewPreferences.value("recent/" + libraryScope, "[]"))
      if (Array.isArray(paths)) recentPaths = paths.filter(Api.isNativeStationPath).slice(0, 30)
    } catch (error) { /* A corrupt history must never block sign-in. */ }
  }
  onRadioAvailableChanged: if (!radioAvailable) recentPaths = []
  function rememberStation(path) {
    if (!radioAvailable || !Api.isNativeStationPath(path) || recentPaths[0] === path) return
    recentPaths = [path].concat(recentPaths.filter(key => key !== path).slice(0, 29))
    if (libraryScope) viewPreferences.setValue("recent/" + libraryScope, JSON.stringify(recentPaths))
  }

  property string preferredScreenName: ""
  readonly property alias currentPins: nativePinFile
  readonly property string pinsError: currentPins && currentPins.state === "unreadable"
    ? "Could not read the station pins at " + currentPins.path + "."
    : ""

  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "io.github.micro23.micro-pandora"
  readonly property bool connected: !!status.connected
  readonly property bool musicSourcesAvailable: !!(typeof AppPlatform !== "undefined"
    && AppPlatform && AppPlatform.musicSourcesSupported && player.ready)
  readonly property bool personalActive: status.musicSource === "personal"
  function openMusicSources() {
    if (musicSourcesAvailable) AppPlatform.openMusicSources(player.resumeAllowed)
  }
  readonly property bool sessionPending: !connected && player.resumeAllowed && !player.shuttingDown
    && !player.error && (player.initialRestorePending || !player.ready || player.restoring || player.snapshot.connected === undefined)
  readonly property alias playing: transport.playing
  readonly property bool hasMedia: connected && (title !== "" || artist !== "")
  // Read one snapshot so clearing the old title and starting the handoff
  // cannot briefly route any of the player surfaces to the launch grid.
  readonly property bool playerAvailable: !!status.connected
    && (!!status.switchingStation || !!status.trackId || !!status.radioError || cleanTrackTitle(status.title) !== "")
  readonly property alias canRate: transport.canRate
  readonly property alias canSnooze: transport.canSnooze
  readonly property bool thumbedDown: !!status.thumbedDown
  readonly property string nativeAudioStream: String(status.audioStream || "")

  function cleanTrackTitle(raw) {
    if (!raw) return ""
    return String(raw).replace(/\s*[\(\[\{]\s*explicit(\s+version|\s+content)?\s*[\)\]\}]\s*/gi, " ").trim()
  }
  readonly property string title: liveRadio ? stationName || String(status.title || "") : cleanTrackTitle(status.title)
  readonly property string artist: String(status.artist || "")
  readonly property string album: cleanTrackTitle(status.album)
  readonly property string artUrl: String(status.artUrl || "")
  readonly property string backdropUrl: String(status.backdropUrl || "")
  readonly property var artPalette: paletteColors
  readonly property string stationName: String(status.stationName || "")
  readonly property string stationPath: String(status.stationPath || "")
  readonly property bool liveRadio: stationPath.startsWith("FM:") && !personalActive
  readonly property string radioBadge: liveRadio ? Api.broadcastBadge(stations.find(row => row.path === stationPath)) : ""
  readonly property string radioTitle: liveRadio ? String(status.radioTitle || "").trim() : ""
  readonly property string radioArtist: liveRadio ? String(status.radioArtist || "").trim() : ""
  readonly property string radioSong: [radioTitle, radioArtist].filter(Boolean).join(" — ")
  readonly property string radioError: liveRadio ? String(status.radioError || "") : ""
  readonly property bool startingRadio: liveRadio && !radioError && !!status.trackId && status.status === "Stopped"
  readonly property string radioCaption: !liveRadio ? "" : radioError ? "Unavailable" : reconnecting ? "Reconnecting…"
    : startingRadio || status.switchingStation ? "Connecting…" : playing ? "LIVE" : "Paused"
  readonly property var stations: stationRows
  readonly property bool loved: !!status.loved
  readonly property real volume: Api.clampUnit(status.volume)
  readonly property bool volumeSupported: !!status.volumeSupported
  // Switching between the full and mini player while muted must preserve the last audible level.
  property real lastAudibleVolume: 0
  onVolumeChanged: if (volume > 0.001) lastAudibleVolume = volume
  readonly property real lengthSeconds: Number(status.lengthMs || 0) / 1000
  readonly property real positionSeconds: {
    const value = Number(status.positionMs || 0) / 1000
    return Math.max(0, lengthSeconds > 0 ? Math.min(value, lengthSeconds) : value)
  }

  // ── Synced lyrics from lrclib.net ────────────
  readonly property real lyricPositionSeconds: {
    // A player that survived a shell upgrade still uses the 300 ms Pulse buffer.
    const delay = Number.isFinite(status.outputDelayMs) ? status.outputDelayMs : (nativeAudioStream ? 360 : 0)
    return positionSeconds - Math.max(0, delay) / 1000
  }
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
  readonly property string lyricsKey: personalActive || status.isAd ? ""
    : liveRadio ? (radioArtist && radioTitle && !radioError
      ? JSON.stringify(["radio", stationPath, radioArtist, radioTitle]) : "")
    : title !== "" ? JSON.stringify([artist, title, album, Math.round(lengthSeconds)]) : ""
  // Offsets belong to the recording. A lookup belongs to one playback instance.
  readonly property string lyricsRequestKey: connected && lyricsKey
    ? JSON.stringify([status.trackId, lyricsKey]) : ""
  property int lyricFailures: 0
  readonly property bool shouldFetchLyrics: (lyricsPanelVisible || listeningState.readingLyrics) && lyricsOn && lyricsRequestKey !== ""
  readonly property real lyricsOffsetSeconds: {
    var _ver = lyricsOffsetRevision
    if (!lyricsKey || liveRadio) return 0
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
    if (!lyricsKey || liveRadio) return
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
    var input = String(rawText || "")
    var source = input.slice(0, maxLyricsTextChars)
    var rows = source.split(/\r?\n/, maxLyricsLines)
    if (input.length > source.length && rows.length < maxLyricsLines
        && !source.endsWith("\n") && !/[\r\n]/.test(input.charAt(source.length))) rows.pop()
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

      var body = line.trim()
      var wordTimes = null
      wordTagRe.lastIndex = 0
      var wm = wordTagRe.exec(body)
      // Drop damaged numeric tags from the display; a damaged row still has line timing.
      var cleanBody = body.replace(/<\d+:[^<>\s]*>?/g, "").replace(/\s+/g, " ").trim()
      if (wm && totalWordTimes < maxLyricsWords) {
        var parsedWords = []
        var lastIdx = 0
        var pendingTime = times[0]
        var ordered = true
        var wordTagCount = 0

        function appendTimedWords(chunk) {
          var pieces = chunk.trim().split(/\s+/)
          for (var p = 0; p < pieces.length && parsedWords.length < maxLyricsWordsPerLine; p++) {
            if (pieces[p]) parsedWords.push({time: pendingTime, text: pieces[p].slice(0, maxLyricsWordChars)})
          }
        }

        while (wm && wordTagCount < maxLyricsWordsPerLine) {
          var chunk = body.slice(lastIdx, wm.index)
          if (/<\d+:/.test(chunk)) ordered = false
          appendTimedWords(chunk)
          var at = Math.max(0, parseLrcTimestamp(wm[1], wm[2]) - offsetSeconds)
          if (at < pendingTime) ordered = false
          pendingTime = at
          lastIdx = wordTagRe.lastIndex
          wordTagCount++
          wm = wordTagRe.exec(body)
        }
        if (!wm) {
          var tail = body.slice(lastIdx).trim()
          if (/<\d+:/.test(tail)) ordered = false
          if (tail) appendTimedWords(tail)
          else if (parsedWords.length && pendingTime > parsedWords[parsedWords.length - 1].time
                   && parsedWords.length < maxLyricsWordsPerLine)
            parsedWords.push({time: pendingTime, text: "", rest: true})
        }
        if (ordered && parsedWords.length) wordTimes = parsedWords
      }

      for (var t = 0; t < times.length && out.length < maxLyricsEntries; t++) {
        var entry = {time: times[t], text: cleanBody, order: out.length}
        if (wordTimes && totalWordTimes + wordTimes.length <= maxLyricsWords) {
          // Repeated chorus timestamps share the first occurrence's relative word offsets.
          var shift = times[t] - times[0]
          entry.wordTimes = shift === 0 ? wordTimes : wordTimes.map(function(word) {
            return Object.assign({}, word, {time: Math.max(0, Math.min(86400, word.time + shift))})
          })
          totalWordTimes += wordTimes.length
        }
        out.push(entry)
      }
    }
    out.sort(function(a, b) { return a.time - b.time || a.order - b.order })

    var result = []
    for (var first = 0; first < out.length;) {
      var end = first + 1
      while (end < out.length && out[end].time === out[first].time) end++
      var nextTime = end < out.length ? out[end].time : lengthSeconds > 0 ? lengthSeconds + 0.5 : Infinity
      var groupStart = result.length
      var rest = null
      var unique = new Map()
      for (var j = first; j < end; j++) {
        var row = out[j]
        delete row.order
        if (!row.text) { rest = row; continue }
        var cues = row.wordTimes
        if (cues) {
          var last = cues[cues.length - 1]
          if (last.rest && last.time >= nextTime) cues = cues.slice(0, -1)
          if (!cues.length || cues[cues.length - 1].time >= nextTime) delete row.wordTimes
          else row.wordTimes = cues
        }
        var duplicate = unique.get(row.text)
        if (!duplicate) {
          unique.set(row.text, row)
          result.push(row)
        } else if (!duplicate.wordTimes && row.wordTimes) duplicate.wordTimes = row.wordTimes
      }
      // A blank simultaneous marker ends a preceding phrase. A new vocal takes priority.
      if (result.length === groupStart && rest) result.push(rest)
      first = end
    }
    return result
  }

  function requestLyricsIfNeeded() {
    lyricsDebounce.stop()
    lyricFailures = 0
    if (lyricsRequestKey && lyricsRequestKey === lyricsFetchedKey) return
    lyricsFetchedKey = ""
    lyricLines = []
    lyricState = shouldFetchLyrics ? "loading" : "none"
    if (lyricsProc.trackKey) {
      // Wait for onExited before reusing the output collector.
      lyricsProc.cancelled = true
      lyricsProc.running = false
    } else if (shouldFetchLyrics) {
      lyricsDebounce.interval = 350
      lyricsDebounce.start()
    }
  }

  onLyricsRequestKeyChanged: requestLyricsIfNeeded()
  onShouldFetchLyricsChanged: requestLyricsIfNeeded()

  Timer {
    id: lyricsDebounce
    interval: 350
    onTriggered: {
      if (!root.shouldFetchLyrics || root.lyricsRequestKey === root.lyricsFetchedKey) return
      lyricsProc.cancelled = false
      lyricsProc.trackKey = root.lyricsRequestKey
      var len = root.lengthSeconds > 0 && root.lengthSeconds < 36000 ? Math.round(root.lengthSeconds) : 0
      lyricsProc.command = root.liveRadio
        ? ["timeout", "15", root.lyricsHelper, root.radioArtist, root.radioTitle, "", "radio"]
        : ["timeout", "15", root.lyricsHelper, root.artist, root.title, root.album, String(len)]
      lyricsProc.running = true
    }
  }

  TransportController {
    id: transport
    player: root.nativeBackend
    status: root.status
    hasMedia: root.hasMedia
    startingRadio: root.startingRadio
    radioError: root.radioError
    stationPath: root.stationPath
    onRetryStation: path => root.activateStation(path)
    onBrowse: page => root.openFullPlayer("", page)
  }
  readonly property alias canGoNext: transport.canGoNext
  readonly property alias canPlay: transport.canPlay
  readonly property alias canPause: transport.canPause
  readonly property alias canTogglePlayback: transport.canTogglePlayback
  readonly property alias canStop: transport.canStop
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
  // An old unscoped array has no provable owner. Leave it untouched until
  // the first explicit move rather than applying it to another listener.
  readonly property var libraryOrders: {
    try {
      const saved = JSON.parse(viewPreferences.stationOrderJson)
      if (saved && typeof saved === "object" && !Array.isArray(saved)) return saved
    } catch (_) {}
    return ({})
  }
  readonly property var stationRanks: {
    const scope = listeningState.scope
    const saved = scope && libraryOrders[scope]
    const order = Array.isArray(saved) ? saved.filter(path => typeof path === "string") : []
    return new Map(order.map((path, index) => [path, index]))
  }
  function sortStations(group) {
    const rank = stationRanks
    if (!rank.size) return group
    return group.sort((a, b) => (rank.get(a.path) ?? rank.size) - (rank.get(b.path) ?? rank.size))
  }
  readonly property var pinnedStations: {
    if (!connected) return []
    var saved = currentPins.pins.slice()
    for (var change of pinSaver.changes) {
      if (change.pinned) {
        if (!saved.some(item => Api.stationPath(item) === change.path)) saved.push(change)
      } else {
        saved = saved.filter(item => Api.stationPath(item) !== change.path)
      }
    }
    // Only display saved pins that still belong to the signed-in library.
    const live = new Map(stations.map(station => [station.pinKey || station.path, station]))
    const out = []
    for (const savedPin of saved) {
      const station = live.get(Api.stationPath(savedPin))
      if (!station || !Api.isNativeStationPath(station.path)) continue
      const path = station.path
      out.push(Object.assign({}, station, {path: path, locked: !!station.locked,
        name: station.name || savedPin.name || "Station", id: station.id || savedPin.id || "", thumbnail: station.thumbnail || ""}))
    }
    return sortStations(out)
  }
  // Build once when pins change. Both the library split and the mounted
  // cards query membership, including during a saved-to-live refresh.
  readonly property var pinnedPaths: new Set(pinnedStations.map(item => String(item.path)))
  readonly property var unpinnedStations: {
    var all = stations
    var out = []
    for (var i = 0; i < all.length; i++)
      if (!isPinned(all[i].path)) out.push(all[i])
    return sortStations(out)
  }
  readonly property var orderedStations: pinnedStations.concat(unpinnedStations)
  function setting(key, fallback) {
    if (settings && settings[key] !== undefined && settings[key] !== null)
      return settings[key]
    return fallback
  }

  function applySettings(next) {
    if (next && typeof next === "object") settings = next
  }

  function registerPlayerSurface(surface) {
    if (!surface) return
    if (playerSurfaces.indexOf(surface) === -1)
      playerSurfaces = playerSurfaces.concat([surface])
  }

  function unregisterPlayerSurface(surface) {
    playerSurfaces = playerSurfaces.filter(function(item) { return item !== surface })
  }

  function applyStatus(parsed) {
    const nextStations = parsed.connected === false ? [] : parsed.stations
    const sourceChanged = (status.musicSource || "pandora") !== (parsed.musicSource || "pandora")
    if (sourceChanged || !parsed.connected || parsed.libraryScope !== status.libraryScope
        || (Array.isArray(nextStations) && !nextStations.some(s => s.path === savedPlaybackRetry)))
      savedPlaybackRetry = ""
    if (sourceChanged) pendingStationPick = ""
    if (sourceChanged || (connected && parsed.connected === false)) {
      clearMusicSearch()
      nativeSearchInFlight = 0
      ++editRevision
      editBusy = false
      removingRadioPin = ""
      editError = ""
      ++nativeCreationRevision
      creatingStation = false
      creatingMusicId = ""
      pinAfterSave = ""
      createStationError = ""
    }
    if (parsed.connected === false) stationCoverFiles = ({})
    else if (parsed.stationCoverFiles !== undefined) stationCoverFiles = parsed.stationCoverFiles
    var incomingPalette = parsed.artPalette || ({})
    var stationKey = Array.isArray(nextStations) ? JSON.stringify(nextStations) : stationSnapshot
    var paletteKey = parsed.artPalette === undefined || incomingPalette === paletteColors
      ? paletteSnapshot : JSON.stringify(incomingPalette)
    if (stationKey !== stationSnapshot) {
      stationSnapshot = stationKey
      stationRows = nextStations
    }
    if (paletteKey !== paletteSnapshot) {
      paletteSnapshot = paletteKey
      paletteColors = incomingPalette
    }
    if (parsed.backdropUrl === undefined && parsed.artUrl === status.artUrl)
      parsed.backdropUrl = status.backdropUrl || ""
    // Apply list changes after scope bindings have cleared the previous library.
    const previous = status
    status = parsed
    listeningState.applyMusicChanges(parsed, previous)
    if (radioAvailable && parsed.radioQuery && Array.isArray(parsed.radioMatches))
      radioMatches(parsed.radioQuery, parsed.radioMatches)
    // Pause can arrive before the first live packet. A canceled connection
    // must not leave its card marked Starting or block the next selection.
    if (!connected || (pendingStationPick === stationPath && !reconnecting && !parsed.switchingStation
        && (radioError || parsed.status === "Paused" || !parsed.trackId))) pendingStationPick = ""
    else finishStationPickIfPlaying()
  }

  function refreshLibrary() {
    if (connected) player.refreshStations()
  }

  function play() { transport.play() }
  function pause() { transport.pause() }
  function stopPlayback() { transport.stopPlayback() }
  function togglePlayback() { transport.togglePlayback() }
  function next() { transport.next() }
  function snooze() { transport.snooze() }
  function rate(rating) { transport.rate(rating) }
  function toggleLove() { transport.toggleLove() }
  function ban() { transport.ban() }

  function setVolume(value) {
    if (volumeSupported) player.setVolume(Api.clampUnit(value))
  }
  function adjustVolume(delta) { setVolume(volume + delta) }

  function activateStation(path) {
    if (!connected || !Api.isNativeStationPath(path) || (path.startsWith("FM:") && !radioAvailable)) return
    if (savedPlaybackRetry) {
      savedPlaybackRetry = ""
      commandError = ""
    }
    pendingStationPick = player.play(String(path)) ? String(path) : ""
    finishStationPickIfPlaying()
  }

  function clearMusicSearch() {
    nativeSearchRevision++
    if (!creatingStation) createStationError = ""
    musicSearchQuery = ""
    musicSearchResults = []
    musicSearchError = ""
    musicSearchMessage = ""
    musicSearching = false
  }

  function searchPandoraMusic(query) {
    if (!connected || creatingStation) return
    createStationError = ""
    var needle = String(query || "").trim()
    if (!needle) {
      clearMusicSearch()
      return
    }
    musicSearchQuery = needle
    musicSearchError = ""
    musicSearchMessage = ""
    musicSearching = true
    nativeSearchRevision++
    musicSearchResults = []
    startNativeSearch()
  }

  function startNativeSearch() {
    if (!connected || nativeSearchInFlight === nativeSearchRevision || musicSearchQuery === "") return
    if (player.search(nativeSearchRevision, musicSearchQuery.slice(0, 128))) {
      nativeSearchInFlight = nativeSearchRevision
    } else {
      musicSearching = false
      musicSearchError = "Pandora is not connected."
    }
  }

  function createPandoraStation(musicId, playAfter) {
    const token = String(musicId || "").trim()
    if (!connected || !token || creatingStation) return
    creatingStation = true
    creatingMusicId = token
    createStationError = ""
    musicSearchMessage = ""
    if (!player.createStation(++nativeCreationRevision, token, playAfter)) {
      finishStationCreation(null, "Pandora is not connected.")
    }
  }

  function finishStationCreation(station, error, playAfter, playbackError) {
    const pin = pinAfterSave
    pinAfterSave = ""
    creatingStation = false
    creatingMusicId = ""
    if (error) {
      createStationError = error
      if (pin) { commandError = error; errorTimeout.restart() }
      return
    }
    if (!station || !station.id) {
      createStationError = "Station was created, but its details were unavailable."
      refreshLibrary()
      return
    }
    createStationError = ""
    var name = String(station.name || "")
    var path = String(station.path || "")
    if (pin === path && !isPinned(path)) togglePin(station, true)
    musicSearchMessage = "Added \"" + (name || "station") + "\" to your stations."
    stationCreated(path, name)
    savedPlaybackRetry = playbackError && connected ? path : ""
    if (playbackError) {
      commandError = playbackError
      errorTimeout.restart()
    } else if (playAfter !== false) {
      pendingStationPick = path
      finishStationPickIfPlaying()
    }
  }

  function isPinned(path) {
    return pinnedPaths.has(String(path || ""))
  }

  function setStationOrder(paths) {
    if (!connected || !Array.isArray(paths)) return
    const remaining = new Set(orderedStations.map(station => String(station.path)))
    const next = []
    for (const path of paths) {
      const key = String(path || "")
      if (key && remaining.delete(key)) next.push(key)
    }
    for (const key of remaining) next.push(key)
    const scope = listeningState.scope
    if (!scope) return
    // A preview is only a subset. Permute its slots, leaving unloaded IDs in place.
    const visible = new Set(next)
    let cursor = 0
    const merged = Array.from(stationRanks.keys(), key => visible.has(key) ? next[cursor++] : key)
    const orders = Object.assign({}, libraryOrders)
    orders[scope] = merged.concat(next.slice(cursor))
    viewPreferences.stationOrderJson = JSON.stringify(orders)
  }

  function togglePin(station, justSaved) {
    if (!connected || !station || currentPins.state !== "ok") return
    var path = Api.stationPath(station)
    if (!path || !Api.isNativeStationPath(path) || (path.startsWith("FM:") && !radioAvailable)) return
    if (!justSaved && path.startsWith("FM:") && !stations.some(row => row.path === path)) {
      if (creatingStation) return
      pinAfterSave = path
      createPandoraStation(path, false)
      return
    }
    const radio = path.startsWith("FM:")
    const key = radio ? (station.pinKey || stations.find(row => row.path === path)?.pinKey) : path
    if (!key) return
    savePin(key, !isPinned(path), radio ? "" : station.name, radio ? "" : station.id)
  }

  function savePin(key, pinned, name, id) {
    pinSaver.changes = pinSaver.changes.concat([{
      path: key, name: String(name || ""), id: String(id || ""), pinned: pinned
    }])
    if (!pinSaver.running) pinSaver.running = true
  }

  function activatePlayer() { player.activate() }

  function stopAndQuit() {
    if (shell && typeof shell.quitPlayer === "function") shell.quitPlayer()
    else player.quitPlayer()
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
    surface.openMiniPopup()
    return true
  }

  function openFullPlayer(screenName, page) {
    if (!shell) return
    rememberScreen(screenName || focusedScreenName())
    for (var i = 0; i < playerSurfaces.length; i++) {
      var surface = playerSurfaces[i]
      if (surface && surface.opened) surface.close()
    }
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
    function quitPlayer(): string {
      root.stopAndQuit()
      for (var surface of root.playerSurfaces) if (surface && surface.opened) surface.close()
      if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
      return "ok"
    }
    function next(): string { root.next(); return "ok" }
    function love(): string { root.toggleLove(); return "ok" }
  }

  Process { id: pinMonProc }

  Process {
    id: lyricsProc
    property bool cancelled: false
    property string trackKey: ""
    stdout: StdioCollector { id: lyricsOut; waitForEnd: true }
    stderr: StdioCollector { id: lyricsErr; waitForEnd: true }
    onExited: function(code) {
      const completedKey = trackKey
      trackKey = ""
      if (cancelled || completedKey !== root.lyricsRequestKey) {
        root.requestLyricsIfNeeded()
        return
      }
      if (!root.shouldFetchLyrics) return
      if (code !== 0) {
        root.lyricLines = []
        root.lyricState = "unavailable"
        console.warn("Micro-Pandora lyrics lookup failed:", "exit " + code)
        root.lyricFailures++
        if (root.lyricFailures <= 3) {
          lyricsDebounce.interval = 1500 * Math.pow(2, root.lyricFailures - 1)
          lyricsDebounce.restart()
        }
        return
      }
      root.lyricFailures = 0
      root.lyricsFetchedKey = completedKey
      // Radio carries no playhead. Render plain lines in a manual scroller,
      // never against stream uptime or Pandora's lyric synchronization.
      var out = root.liveRadio
        ? (lyricsOut.text.startsWith("#plain\n")
            ? lyricsOut.text.slice(7, root.maxLyricsTextChars).trim().split(/\r?\n/, root.maxLyricsLines)
                .filter(line => line.trim()).map(line => ({text: line.slice(0, root.maxLyricsLineChars)})) : [])
        : root.parseLyricsLrc(lyricsOut.text)
      root.lyricLines = out
      root.lyricState = out.length ? "ready" : "none"
    }
  }

  NativePandoraController {
    id: player
    onSnapshotChanged: root.applyStatus(snapshot)
    onErrorChanged: if (error) root.pendingStationPick = ""
    onReadyChanged: {
      if (ready) return
      root.nativeSearchInFlight = 0
      if (root.musicSearching) {
        root.musicSearching = false
        root.musicSearchError = "Pandora is not connected."
      }
      if (root.editBusy) {
        root.editBusy = false
        root.editError = "Connection lost. Refresh your stations to check the change."
      }
      if (root.creatingStation) root.finishStationCreation(null, "Pandora is not connected.")
    }
    onStationResponse: function(message) {
      if (message.type === "edit-station" && message.request === root.editRevision) {
        root.editBusy = false
        root.editError = String(message.error || "")
        if (!root.editError && root.removingRadioPin) root.savePin(root.removingRadioPin, false, "", "")
        root.removingRadioPin = ""
        if (!root.editError) root.stationEdited()
      } else if (message.type === "search" && message.request === root.nativeSearchInFlight) {
        if (!message.partial) root.nativeSearchInFlight = 0
        if (message.request !== root.nativeSearchRevision) {
          root.startNativeSearch()
          return
        }
        root.musicSearching = false
        root.musicSearchError = String(message.error || "")
        root.musicSearchResults = Array.isArray(message.results) ? message.results : []
      } else if (message.type === "create" && root.creatingStation && message.request === root.nativeCreationRevision) {
        root.finishStationCreation(message.station, String(message.error || ""),
                                   message.playAfter, String(message.playbackError || ""))
      }
    }
  }

  Timer {
    id: errorTimeout
    interval: 8000
    onTriggered: root.commandError = ""
  }

  // Send one change at a time so other pins on disk are preserved.
  Process {
    id: pinSaver
    property var changes: []
    command: ["timeout", "-k", "5", "10", Api.helperPath(Qt.resolvedUrl("../helpers/pins_store.py")),
      "--native"]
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
      if (result && Array.isArray(result.pins)) {
        nativePinFile.pins = result.pins
        root.commandError = ""
      } else {
        root.commandError = String(pinSaverErr.text || "Could not save pins.").trim()
        errorTimeout.restart()
      }
      changes = changes.slice(1)
      if (changes.length) running = true
      nativePinFile.reload()
    }
  }

  FileView {
    id: nativePinFile
    path: Quickshell.env("HOME") + "/.config/omarchy/micro-pandora-native-pins.json"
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
