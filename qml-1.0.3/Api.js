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

// Group shades around their strongest representative. Gray tones use
// lightness because their hue is unstable, especially near black or white.
function chroma(c) {
  return Math.max(c.r, c.g, c.b) - Math.min(c.r, c.g, c.b)
}

function hueDistance(a, b) {
  const delta = Math.abs(a.hslHue - b.hslHue)
  return Math.min(delta, 1 - delta)
}

function shadeDistance(a, b) {
  const neutralA = chroma(a) < 0.11, neutralB = chroma(b) < 0.11
  if (neutralA !== neutralB) return Infinity
  const light = Math.abs(a.hslLightness - b.hslLightness)
  if (neutralA) return light / 0.24
  return hueDistance(a, b) / 0.095 + light * 0.32
}

function paletteBands(swatches, count) {
  if (!swatches.length || count < 1) return []
  const entries = swatches.slice().sort((a, b) => b.weight - a.weight).slice(0, count)
  const total = entries.reduce((sum, entry) => sum + entry.weight, 0)
  const sizes = entries.map(() => 1)
  const quotas = entries.map(entry => count * entry.weight / total)
  for (let left = count - sizes.length; left > 0; left--) {
    let best = 0
    for (let i = 1; i < sizes.length; i++)
      if (quotas[i] - sizes[i] > quotas[best] - sizes[best]) best = i
    sizes[best]++
  }

  const families = []
  entries.forEach((entry, i) => {
    const color = Qt.color(entry.color)
    let family, closest = 1
    for (const candidate of families) {
      const distance = shadeDistance(color, candidate.anchor)
      if (distance < closest) { family = candidate; closest = distance }
    }
    if (!family) {
      family = {anchor: color, weight: 0, size: 0, shades: []}
      families.push(family)
    }
    family.weight += entry.weight
    family.size += sizes[i]
    family.shades.push({color: entry.color, size: sizes[i]})
  })
  families.sort((a, b) => b.weight - a.weight)

  // Build inward from both ends. Keep each family together on one side
  // where it fits. An oversized family can occupy both outer shoulders.
  const left = [], right = []
  const middle = Math.ceil(count / 2)
  for (const family of families) {
    const roomL = middle - left.length, roomR = count - middle - right.length
    const first = roomL >= roomR ? left : right
    const second = first === left ? right : left
    const space = Math.max(roomL, roomR)
    const firstShare = family.size <= space ? family.size
      : Math.ceil((family.size + Math.abs(roomL - roomR)) / 2)
    const wings = [{bands: first, room: firstShare}, {bands: second, room: family.size - firstShare}]
    for (const shade of family.shades) {
      // Take the larger remaining share first so a shade stays contiguous.
      wings.sort((a, b) => b.room - a.room)
      const n = Math.min(wings[0].room, shade.size)
      wings[0].bands.push(...Array(n).fill(shade.color))
      wings[1].bands.push(...Array(shade.size - n).fill(shade.color))
      wings[0].room -= n
      wings[1].room -= shade.size - n
    }
  }
  return left.concat(right.reverse())
}

function themeSwatches(text, fallback) {
  const weights = new Map()
  for (const line of text.split("\n")) {
    const match = /^\s*(accent|(?:bright_)?(?:red|orange|yellow|green|cyan|blue|magenta|brown)|color(?:[0-9]|1[0-5])|foreground|background|muted)\s*=\s*["']?(#[\da-f]{6})["']?\s*(?:#.*)?$/i.exec(line)
    if (match) {
      const color = match[2].toLowerCase()
      weights.set(color, Math.max(weights.get(color) || 0, match[1].toLowerCase() === "accent" ? 4 : 1))
    }
  }
  if (!weights.size) fallback.forEach((c, i) => {
    const color = String(c)
    weights.set(color, Math.max(weights.get(color) || 0, i === 0 ? 4 : 1))
  })
  return Array.from(weights, ([color, weight]) => ({color, weight}))
}

function luma(color) {
  const linear = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
  return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
}

// The centers of weighted runs anchor the gradient. Keep a second shade for
// illuminated edges so a dark swatch can still form the body of a visible bar.
function paletteStops(bands, backdrop) {
  const background = luma(backdrop)
  const contrast = c => (Math.max(background, luma(c)) + 0.05) / (Math.min(background, luma(c)) + 0.05)
  let rim, best = -1
  const colors = [...new Set(bands)].map(value => Qt.color(value))
  const readable = colors.filter(c => contrast(c) >= 3 && chroma(c) >= 0.11)
  for (const c of colors) {
    const score = Math.min(contrast(c) / 5, 1) * (1 + 0.65 * chroma(c))
    if (score > best) { best = score; rim = c }
  }
  const stops = []
  for (let first = 0; first < bands.length;) {
    let end = first + 1
    while (end < bands.length && bands[end] === bands[first]) end++
    const color = Qt.color(bands[first])
    const lift = clampUnit((3.5 - contrast(color)) / 2.5)
    let edge = rim
    if (lift > 0 && chroma(color) >= 0.11) {
      let closest = 0.17
      for (const candidate of readable) {
        const distance = hueDistance(color, candidate) + 0.04 * Math.abs(color.hslLightness - candidate.hslLightness)
        if (distance < closest) { closest = distance; edge = candidate }
      }
    }
    const ink = Qt.tint(color, Qt.rgba(edge.r, edge.g, edge.b, lift))
    stops.push({at: (first + end) / (2 * bands.length), color, ink})
    first = end
  }
  return stops
}

function gradientSamples(stops, count, role) {
  if (!stops.length) return []
  const samples = []
  let right = 0
  for (let i = 0; i < count; i++) {
    const t = (i + 0.5) / count
    while (right + 1 < stops.length && stops[right].at < t) right++
    const a = stops[Math.max(0, right - 1)], b = stops[right]
    const f = a === b ? 0 : clampUnit((t - a.at) / (b.at - a.at))
    const c = b[role]
    samples.push(Qt.tint(a[role], Qt.rgba(c.r, c.g, c.b, f)))
  }
  return samples
}

function paletteBrush(ctx, colors, left, width) {
  const brush = ctx.createLinearGradient(left, 0, left + width, 0)
  for (let i = 0; i < colors.length; i++)
    brush.addColorStop((i + 0.5) / colors.length, colors[i])
  return brush
}
