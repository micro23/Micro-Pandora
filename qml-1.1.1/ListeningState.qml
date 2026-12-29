import QtQuick

Item {
  id: root
  required property var service
  required property var preferences
  property var queue: []
  property var localMusic: []
  // Consume one-shot rows so artwork and transport snapshots cannot replay them.
  function applyMusicChanges(next, previous) {
    if (next.musicSource !== "personal" || next.connected === false) {
      if (queue.length) queue = []
      if (localMusic.length) localMusic = []
      return
    }
    if (Array.isArray(next.localMusic)) localMusic = next.localMusic
    else if (next.localIndexId !== previous.localIndexId && localMusic.length) localMusic = []
    if (Array.isArray(next.musicQueue)) queue = next.musicQueue
    else if (next.queueId !== previous.queueId) {
      if (queue.length) queue = []
    } else if (next.musicRow) {
      const row = next.musicRow
      if (Number.isInteger(row.index) && row.index >= 0 && row.index < queue.length) {
        queue[row.index] = row
        queueChanged()
      }
    }
    delete next.musicQueue
    delete next.musicRow
    delete next.localMusic
  }
  signal clearStationHistory()
  signal requested(string page)
  property bool readingLyrics: false
  property var recent: []
  property string lastSong: ""
  readonly property string scope: !service.connected ? "" : service.personalActive
    ? "personal" : String(service.status.libraryScope || "")
  readonly property string localQuery: preferences.localRegion.trim() || "local"
  readonly property string song: service.playing && service.connected && !service.status.isAd
      && !service.status.liveRejoining && service.status.trackId
      && (service.liveRadio ? service.radioTitle : service.title)
    ? JSON.stringify([service.status.trackId, service.radioTitle, service.radioArtist]) : ""

  readonly property string playbackState: {
    const s = service.status
    if (s.liveRejoining || s.reconnecting) return "Reconnecting"
    if (s.radioError || (service.lastError && !s.trackId)) return "Unavailable"
    if (s.switchingStation || service.pendingStationPick) return "Starting"
    if (s.trackId && s.status === "Stopped") return "Buffering"
    return s.status || "Stopped"
  }
  // Use fixed labels. Updater messages may include paths or raw network errors.
  readonly property string updateStatus: {
    const u = service.updater
    if (!u) return ""
    if (u.iosManualUpdates) return "Updates · manual installation"
    if (u.installing) return "Updates · installing"
    if (u.busy) return "Updates · checking"
    if (u.failed) return "Updates · check failed"
    if (u.updateAvailable) return "Update available"
    return u.latestVersion ? "Updates · up to date" : "Updates · not checked"
  }
  // Keep a small list of fixed categories only. Provider messages can
  // contain private track names, local paths or temporary addresses.
  property var failures: []
  readonly property string failureType: !service.connected ? "" : service.radioError
    ? "Radio unavailable" : service.savedPlaybackRetry ? "Station start failed"
    : service.lastError ? "Player action failed" : ""
  onFailureTypeChanged: {
    if (failureType && failures[0] !== failureType) failures = [failureType].concat(failures.slice(0, 3))
  }

  // Sample only existing visualization ticks. No extra frame driver.
  property var sample: ({frames: 0, elapsed: 0, longest: 0, slow: 0})
  property string lastFrameRate: ""
  function frame(seconds) {
    if (seconds <= 0 || !Number.isFinite(seconds)) return
    const s = sample
    s.elapsed += seconds
    s.frames++
    s.longest = Math.max(seconds, s.longest)
    if (seconds > 0.034) ++s.slow
    if (s.elapsed < 1) return
    lastFrameRate = Math.round(s.frames / s.elapsed) + " fps · longest " + Math.round(s.longest * 1000) + " ms"
      + " · " + s.slow + " over 34 ms"
    s.frames = s.elapsed = s.longest = s.slow = 0
  }
  property double selectedAt: 0
  property int lastStartMs: 0
  onPlaybackStateChanged: {
    if (playbackState === "Starting" && !selectedAt) selectedAt = Date.now()
    if (playbackState === "Playing" && selectedAt) lastStartMs = Math.max(0, Date.now() - selectedAt)
    if (playbackState !== "Starting" && playbackState !== "Buffering") selectedAt = 0
  }
  onScopeChanged: {
    failures = []
    lastFrameRate = ""
    sample = {frames: 0, elapsed: 0, longest: 0, slow: 0}
    selectedAt = 0
    lastStartMs = 0
    lastSong = ""
    recent = []
    queue = []
    localMusic = []
  }
  onSongChanged: Qt.callLater(recordSong)
  function recordSong() {
    if (!song || song === lastSong) return
    lastSong = song
    const row = {title: service.radioTitle || service.title, artist: service.radioArtist || service.artist,
                 station: service.stationName, path: service.stationPath}
    recent = [row].concat(recent.slice(0, 24))
  }

  function sleep(minutes) {
    return service.nativeBackend.send("sleep-timer", minutes)
  }

  // Keep only paths. Resolve names and station membership from the current
  // library so a rename or a partial refresh cannot leak or erase rows.
  readonly property var collections: {
    if (!scope) return []
    try {
      const groups = JSON.parse(preferences.stationCollections)[scope]
      return Array.isArray(groups) ? groups.filter(g => g && typeof g.name === "string" && Array.isArray(g.paths)) : []
    } catch (_) { return [] }
  }
  function saveCollections(groups) {
    if (!scope) return
    let data = {}
    try { data = JSON.parse(preferences.stationCollections) } catch (_) {}
    if (!data || typeof data !== "object" || Array.isArray(data)) data = {}
    data[scope] = groups
    preferences.stationCollections = JSON.stringify(data)
  }
  function createCollection(name) {
    const label = name.trim().slice(0, 60)
    if (!scope || !label || collections.some(g => g.name.toLowerCase() === label.toLowerCase())) return false
    saveCollections(collections.concat([{name: label, paths: []}]))
    return true
  }
  function toggleMember(name, path) {
    saveCollections(collections.map(g => g.name !== name ? g : {name: name,
      paths: g.paths.includes(path) ? g.paths.filter(p => p !== path) : g.paths.concat([path])}))
  }
  function move(path, delta) {
    const paths = service.orderedStations.map(row => row.path)
    const i = paths.indexOf(path), j = i + delta
    if (i < 0 || j < 0 || j >= paths.length || service.isPinned(path) !== service.isPinned(paths[j])) return
    paths.splice(j, 0, paths.splice(i, 1)[0])
    service.setStationOrder(paths)
  }

  function applyTheme() {
    if (preferences.scheduledTheme && service.themeMode !== undefined) {
      const hour = new Date().getHours()
      service.themeMode = hour >= 7 && hour < 19 ? "light" : "dark"
    }
  }
  function schedule(enabled) {
    if (enabled) preferences.manualTheme = service.themeMode
    preferences.scheduledTheme = enabled
    if (enabled) applyTheme()
    else service.themeMode = preferences.manualTheme
  }
  Timer {
    running: root.preferences.scheduledTheme
    repeat: true
    interval: 60000
    onTriggered: root.applyTheme()
  }
  Component.onCompleted: Qt.callLater(applyTheme)
}
