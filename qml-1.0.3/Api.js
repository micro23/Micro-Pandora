.pragma library

function settingOn(value, fallback) {
  var text = String(value === undefined || value === null ? fallback : value)
  return text !== "Off"
}

function barTrackText(title, artist, showTitle, showArtist, playing, showPaused) {
  if (!playing && !showPaused) return ""
  var parts = []
  if (showTitle && title) parts.push(String(title))
  if (showArtist && artist) parts.push(String(artist))
  return parts.join(" — ")
}

function barSlotWidth(cap, fitted, barSize) {
  var width = fitted
  if (cap > 0) width = Math.min(width, cap)
  return Math.max(barSize || 0, Math.ceil(width))
}

function clampUnit(value) {
  return Math.max(0, Math.min(1, Number(value) || 0))
}

// Omarchy consumes global media keys. Handle any that the compositor sends
// directly to the focused player, without installing desktop shortcuts.
function handleMediaKey(event, player, toggleMute) {
  if (!player || event.modifiers !== Qt.NoModifier) return false
  switch (event.key) {
  case Qt.Key_MediaNext:
    if (!event.isAutoRepeat && player.canGoNext) player.next()
    break
  case Qt.Key_MediaPlay:
    if (!event.isAutoRepeat) player.play()
    break
  case Qt.Key_MediaPause:
    if (!event.isAutoRepeat) player.pause()
    break
  case Qt.Key_MediaTogglePlayPause:
    if (!event.isAutoRepeat) player.togglePlayback()
    break
  case Qt.Key_MediaStop:
    if (!event.isAutoRepeat && player.canStop) player.stopPlayback()
    break
  case Qt.Key_VolumeUp:
  case Qt.Key_VolumeDown:
    if (player.volumeSupported) player.adjustVolume(event.key === Qt.Key_VolumeUp ? 0.05 : -0.05)
    break
  case Qt.Key_VolumeMute:
    if (!event.isAutoRepeat) toggleMute()
    break
  default:
    return false
  }
  return true
}

function parseStatus(text) {
  try {
    var data = JSON.parse(String(text || "{}"))
    if (data && typeof data === "object") return data
  } catch (error) {
    return null
  }
  return null
}

function helperPath(url) {
  return decodeURIComponent(String(url || "").replace(/^file:\/\//, ""))
}

function millisecondsToClock(milliseconds) {
  var seconds = Math.max(0, Math.floor((Number(milliseconds) || 0) / 1000))
  var minutes = Math.floor(seconds / 60)
  var remainder = seconds % 60
  return minutes + ":" + (remainder < 10 ? "0" : "") + remainder
}

// Return null for damaged pins so they cannot be overwritten as an empty list.
function readPinnedStations(raw) {
  var text = String(raw || "").trim()
  if (!text) return []
  try {
    var parsed = JSON.parse(text)
    return parsed instanceof Array ? parsed : null
  } catch (error) {
    return null
  }
}

function stationPath(item) {
  if (!item) return ""
  if (typeof item === "string") return item
  return String(item.path || "")
}

function isNativeStationPath(path) {
  return /^ST(?::[A-Za-z0-9_-]{1,64}){1,4}$/.test(path)
}

function playbackSliderFeedbackComplete(sourceValue, pendingValue, sourcePending,
    elapsed, tolerance, minimumMs, timeoutMs) {
  if (elapsed >= timeoutMs) return true
  if (elapsed < minimumMs) return false
  if (sourcePending) return false
  return Math.abs((Number(sourceValue) || 0) - (Number(pendingValue) || 0)) <= tolerance
}

function downsampleBands(values, targetCount, peakWeight) {
  var out = []
  var src = values && values.length ? values : null
  var weight = Number(peakWeight) || 0
  for (var i = 0; i < targetCount; i++) {
    if (!src) {
      out.push(0)
      continue
    }
    var from = Math.floor(i * src.length / targetCount)
    var to = Math.max(from + 1, Math.floor((i + 1) * src.length / targetCount))
    var sum = 0
    var peak = 0
    for (var j = from; j < to; j++) {
      var v = Number(src[j]) || 0
      sum += v
      if (v > peak) peak = v
    }
    var mean = sum / Math.max(1, to - from)
    out.push(weight > 0 ? mean * (1 - weight) + peak * weight : mean)
  }
  return out
}
