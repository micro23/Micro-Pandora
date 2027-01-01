.pragma library

function settingOn(value, fallback) {
  var text = String(value === undefined || value === null ? fallback : value)
  return text !== "Off"
}

function barTrackText(title, artist, showTitle, showArtist, playing, showPaused) {
  if (!playing && !showPaused) return ""
  var parts = []
  if (showTitle && title) parts.push(String(title))
  if (showArtist && metadataIsDistinct(artist, parts)) parts.push(String(artist))
  return parts.join(" — ")
}

function barSlotWidth(cap, fitted, barSize) {
  var width = fitted
  if (cap > 0) width = Math.min(width, cap)
  return Math.max(barSize || 0, Math.ceil(width))
}

function metadataIsDistinct(value, otherValues) {
  var normalized = String(value || "").trim().replace(/\s+/g, " ").toLowerCase()
  if (!normalized) return false
  var others = otherValues || []
  for (var i = 0; i < others.length; ++i) {
    var other = String(others[i] || "").trim().replace(/\s+/g, " ").toLowerCase()
    if (other && normalized === other) return false
  }
  return true
}

function packagedRadioMark(source) {
  return /^file:\/\/\/[^?#]+\/radio_marks\/[a-z0-9_-]+\.(?:jpg|webp|png)$/i.test(String(source || ""))
}

function broadcastBadge(row) {
  return row && String(row.callSign || row.frequency || "").trim() || ""
}

function stationScope(row) {
  if (row.saved !== false && row.type !== "live") return "Saved"
  return row.scope === "local" ? "Local" : row.scope === "national" ? "National" : "Live"
}

function stationDetail(row, filtering) {
  if (!filtering) return row.live ? ["Live radio", row.location].filter(Boolean).join(" · ") : ""
  const kind = row.saved === false ? stationScope(row) + " · Play or pin"
    : row.live ? "Saved · Live radio" : row.path?.startsWith("ST:personal:") ? "Personal" : "Saved · Pandora"
  return [kind, row.location].filter(Boolean).join(" · ")
}

// Reuse the existing viewport when saved stations receive live data,
// search results narrow or another page arrives. Update only changed slots.
// Give optional fields explicit defaults so a recycled row can lose its art.
function updateStationView(entries, rows) {
  const count = rows.length
  if (entries.count > count) entries.remove(count, entries.count - count)
  const existing = entries.count
  for (let i = 0; i < count; ++i) {
    const row = rows[i]
    const old = i < existing ? entries.get(i).station : null
    const badge = broadcastBadge(row)
    if (old && old.path === row.path && old.name === row.name
        && old.id === (row.id || "") && old.thumbnail === (row.thumbnail || "")
        && old.live === !!row.live && old.location === (row.location || "")
        && old.saved === (row.saved !== false) && old.scope === (row.scope || "")
        && old.badge === badge && old.cachedThumbnail === (row.cachedThumbnail || "")) continue
    const station = { path: row.path, id: row.id || "", name: row.name, thumbnail: row.thumbnail || "",
                      live: !!row.live, location: row.location || "", saved: row.saved !== false,
                      scope: row.scope || "", badge: badge, cachedThumbnail: row.cachedThumbnail || "" }
    if (old) entries.set(i, {station: station})
    else entries.append({station: station})
  }
}

function searchKey(value) {
  return String(value || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
}

// The library view owns its search keys. Other callers get a temporary
// array. Verify mutable fields again on edits and before reusing a slot.
function filterStations(stations, query, keys = []) {
  const needle = searchKey(query).trim()
  if (!needle) return stations
  const terms = needle.split(/\s+/)
  const matches = []
  keys.length = stations.length
  for (let row = 0; row < stations.length; ++row) {
    const station = stations[row]
    const stored = keys[row]
    let key
    if (stored && stored.name === station.name && stored.live === station.live
        && (!station.live || (stored.call === station.callSign && stored.dial === station.frequency
          && stored.place === station.location))) {
      key = stored.key
    } else {
      key = searchKey(station.live ? [station.name, station.callSign, station.frequency, station.location].join(" ") : station.name)
      keys[row] = {key: key, name: station.name, live: station.live, call: station.callSign,
        dial: station.frequency, place: station.location}
    }
    let i = 0
    while (i < terms.length && key.includes(terms[i])) ++i
    if (i === terms.length) matches.push(station)
  }
  return matches
}

function mergeStationResults(all, matches, radioTerm, radioResults) {
  if (!radioTerm) return matches
  const saved = matches.map(row => Object.assign({}, row, {saved: true}))
  if (!radioResults.length) return saved
  // A directory lookup can find a renamed station by its original callsign.
  // Retain local names, pin keys and artwork. Show each path only once.
  const library = new Map(all.map(row => [row.path, row]))
  const found = new Set(radioResults.map(row => row.path))
  const rows = saved.filter(row => !found.has(row.path))
  const exact = "FM:" + radioTerm.toLowerCase()
  for (const match of radioResults) {
    const local = library.get(match.path)
    const row = Object.assign({}, match, local || {}, {
      saved: !!local,
      cachedThumbnail: local?.cachedThumbnail || match.cachedThumbnail || "",
      scope: match.scope || local?.scope || "live"
    })
    if (row.path === exact) rows.unshift(row)
    else rows.push(row)
  }
  return rows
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
  return /^ST(?::[A-Za-z0-9_-]{1,64}){1,4}$/.test(path) || /^FM:[A-Za-z0-9][A-Za-z0-9_-]{0,60}$/.test(path)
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

function chroma(c) {
  return Math.max(c.r, c.g, c.b) - Math.min(c.r, c.g, c.b)
}

// Orbit follows area, including neutral backgrounds. Keep the first
// swatch on ties and limit the lift of near-black compression noise.
function orbitGlow(swatches) {
  let weight = 0, dominant = "#808080"
  for (const s of swatches || []) {
    const n = Number(s.weight)
    if (n > weight && isFinite(n)) {
      dominant = s.color
      weight = n
    }
  }
  const c = Qt.color(dominant)
  const level = Math.max(.60, Math.min(.78, c.hslLightness))
  const saturation = Math.min(c.hslSaturation, 5 * chroma(c))
  return saturation < .02 ? Qt.rgba(level, level, level, 1) : Qt.hsla(c.hslHue, saturation, level, 1)
}

function hueDistance(a, b) {
  const delta = Math.abs(a.hslHue - b.hslHue)
  return Math.min(delta, 1 - delta)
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

// Limit software backing surfaces to the area of one 1080p frame.
function visualizerCanvasScale(software, width, height) {
  if (!software || width <= 0 || height <= 0) return 1
  return Math.max(1, Math.sqrt(width * height / (1920 * 1080)))
}

function luma(color) {
  const linear = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
  return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
}


// Change exposure without shifting a cover's hue. Limit saturation on
// nearly neutral pixels to keep compression noise from tinting gray art.
function albumLight(c, level) {
  const saturation = Math.min(c.hslSaturation * 1.08, chroma(c) * 4.8, 1)
  if (saturation < .018) return Qt.rgba(level, level, level, 1)
  return Qt.hsla(c.hslHue, saturation, level, 1)
}

// Weight area and chroma together so a small patch of colored lettering
// can illuminate an otherwise black sleeve.
function albumLamps(swatches) {
  const colors = swatches.filter(s => s.weight > 0 && isFinite(s.weight))
    .map(s => {
      const c = Qt.color(s.color)
      return {c, rank: Math.sqrt(s.weight) * (.065 + chroma(c))}
    }).sort((a, b) => b.rank - a.rank)
  const key = colors.length ? colors[0].c : Qt.color("#808080")
  const second = colors.find(s => s.rank >= colors[0].rank * .15 &&
    chroma(s.c) >= .075 && hueDistance(key, s.c) >= .085)
  return { key, fill: second ? second.c : key }
}

// Lift an edge without changing the swatch or its share of the spectrum.
// The maximum RGB channel is a poor contrast estimate for saturated blues.
// Find the first readable tint in this color family once per stop, before
// either renderer interpolates the gradient.
function stageInk(ink, background) {
  const dark = background < 0.18
  // Preserve grayscale and reserve slightly cooler, more saturated light
  // for the blue family. A navy edge would turn gray when mixed with white.
  if (dark && chroma(ink) >= 0.09) {
    const h = ink.hslHue
    const blue = Math.max(0, 1 - Math.abs(h - 0.61) / 0.11)
    ink = Qt.hsla(h - 0.055 * blue, Math.min(1, ink.hslSaturation * 1.38 + 0.16),
                  Math.max(0.49, ink.hslLightness), 1)
  }
  const target = dark ? Math.min(0.84, (background + 0.05) * 6.6 - 0.05)
                      : Math.max(0, (background + 0.05) / 4.5 - 0.05)
  const readable = c => dark ? luma(c) >= target : luma(c) <= target
  if (readable(ink)) return ink
  let low = ink
  let high = dark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1)
  if (dark && chroma(ink) >= 0.09) {
    // Increase exposure before adding any white to the illuminated edge.
    const peak = Math.max(ink.r, ink.g, ink.b)
    const full = Qt.rgba(ink.r / peak, ink.g / peak, ink.b / peak, 1)
    if (readable(full)) high = full
    else low = full
  }
  for (let i = 0; i < 7; ++i) {
    const mid = Qt.rgba((low.r + high.r) / 2, (low.g + high.g) / 2, (low.b + high.b) / 2, 1)
    if (readable(mid)) high = mid
    else low = mid
  }
  return high
}

// Lay out one half from the outside toward the center. Each swatch owns half
// its share of the full width. Hue and lightness break ties in weight.
function paletteStops(swatches, backdrop) {
  const ranked = swatches.filter(s => s.weight > 0 && isFinite(s.weight))
    .map(s => ({color: Qt.color(s.color), weight: Number(s.weight)}))
    .sort((a, b) => b.weight - a.weight || a.color.hslHue - b.color.hslHue
      || a.color.hslLightness - b.color.hslLightness)
  if (!ranked.length) return []
  const total = ranked.reduce((sum, s) => sum + s.weight, 0)
  const background = luma(backdrop)
  const contrast = c => (Math.max(background, luma(c)) + 0.05) / (Math.min(background, luma(c)) + 0.05)
  // Give low-contrast pigment an edge from the same part of the palette.
  // A tiny warm accent on a charcoal cover must never outline every bar.
  const colors = ranked.map(s => s.color)
  function edgeFor(color) {
    if (contrast(color) >= 3) return color
    const neutral = chroma(color) < 0.09
    let edge = color, best = Infinity
    for (const candidate of colors) {
      const ch = chroma(candidate)
      if (neutral !== (ch < 0.09)) continue
      const distance = neutral ? ch : hueDistance(color, candidate)
      if (!neutral && distance > 0.085) continue
      // Prefer a readable, nearby lightness. When none reaches the target,
      // keep the most visible shade in the same family.
      const score = 4 * Math.max(0, 3 - contrast(candidate)) + 2 * distance
                  + Math.abs(color.hslLightness - candidate.hslLightness)
      if (score < best) { best = score; edge = candidate }
    }
    return edge
  }
  function stop(at, color) {
    return {at, color, ink: edgeFor(color)}
  }
  const stops = [stop(0, ranked[0].color)]
  let boundary = 0
  for (let i = 0; i + 1 < ranked.length; i++) {
    const current = ranked[i], next = ranked[i + 1]
    boundary += current.weight / (2 * total)
    // Center each blend on the true boundary. Equal amounts blend in each
    // direction, so even a very narrow neighbor retains its full share.
    const feather = Math.min(0.025, 0.45 * next.weight / (2 * total))
    stops.push(stop(boundary - feather, current.color), stop(boundary + feather, next.color))
  }
  stops.push(stop(0.5, ranked[ranked.length - 1].color))
  return stops
}

function gradientSamples(stops, count, role) {
  if (!stops.length || count < 1) return []
  const half = Math.ceil(count / 2)
  const samples = []
  let right = 0
  for (let i = 0; i < half; i++) {
    // Sample each bar at its physical center. Forcing an even pair to 0.5
    // can turn a fraction-of-a-percent accent into two full bars.
    const t = (i + 0.5) / count
    while (right + 1 < stops.length && stops[right].at < t) right++
    const a = stops[Math.max(0, right - 1)], b = stops[right]
    const f = a === b ? 0 : clampUnit((t - a.at) / (b.at - a.at))
    const c = b[role]
    samples.push(Qt.tint(a[role], Qt.rgba(c.r, c.g, c.b, f)))
  }
  return samples.concat(samples.slice(0, Math.floor(count / 2)).reverse())
}

// Two moving sums give exactly the triangular kernel [1, 2, ..., reach+1,
// ..., 2, 1]. Extend the outermost pigments before either pass so edges
// keep their full weight, even on a sharply divided cover.
function diffuseSamples(samples, radius) {
  const count = samples.length
  if (count < 2) return samples
  const reach = Math.max(1, Math.round(count * radius))
  const mass = (reach + 1) * (reach + 1)
  function blur(channel) {
    const boxes = [], result = []
    let box = reach * samples[0][channel], total = 0
    for (let i = 0; i < count + reach; ++i) {
      box += samples[Math.min(i, count - 1)][channel]
      boxes.push(box)
      box -= samples[Math.max(0, i - reach)][channel]
      total += boxes[i]
      if (i >= reach) {
        result.push(total / mass)
        total -= boxes[i - reach]
      }
    }
    return result
  }
  const red = blur("r"), green = blur("g"), blue = blur("b")
  return red.map((v, i) => Qt.rgba(v, green[i], blue[i], 1))
}

function paletteBrush(ctx, colors, left, width) {
  const brush = ctx.createLinearGradient(left, 0, left + width, 0)
  for (let i = 0; i < colors.length; i++)
    brush.addColorStop((i + 0.5) / colors.length, colors[i])
  return brush
}
