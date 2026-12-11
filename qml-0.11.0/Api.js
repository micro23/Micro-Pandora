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

function barSlotWidth(fixed, cap, fitted, barSize) {
  var width = fitted
  if (cap > 0) width = Math.min(width, cap)
  if (fixed && cap > 0) width = cap
  return Math.max(barSize || 0, Math.ceil(width))
}

function clampUnit(value) {
  return Math.max(0, Math.min(1, Number(value) || 0))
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

function parsePinnedStations(raw) {
  if (raw instanceof Array) return raw
  var text = String(raw || "").trim()
  if (!text) return []
  try {
    var parsed = JSON.parse(text)
    return parsed instanceof Array ? parsed : []
  } catch (error) {
    return []
  }
}

// Like parsePinnedStations, but returns null when the text is not a JSON
// array, so a damaged pins file can be told apart from an empty one.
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

// The release manifest can enable native playback with a publisher-operated HTTPS origin.
function signInOrigin(value) {
  if (typeof value !== "string" || value.length > 270) return ""
  var match = /^https:\/\/(\[[a-f0-9:.]+\]|[a-z0-9.-]+)(?::443)?\/?$/i.exec(value)
  if (!match) return ""
  try {
    var host = new URL(value).hostname
    return host ? "https://" + match[1].toLowerCase() : ""
  } catch (error) {
    return ""
  }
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
