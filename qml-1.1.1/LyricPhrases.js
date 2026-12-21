.pragma library

// The text renderer follows pages. Individual beats remain available to the
// visualizers, including when several words share the same recorded time.
function indexAt(list, time) {
  let lo = 0, hi = list.length
  while (lo < hi) {
    const mid = (lo + hi) >> 1
    if (list[mid].time <= time) lo = mid + 1
    else hi = mid
  }
  return lo - 1
}

// Prefer a breath near the middle. Only break inside a token when there is
// no usable space (for example, an unspaced Japanese lyric).
function divide(text, measure, width) {
  const size = measure(text)
  let best = -1, cost = Infinity
  const spaces = /\s+/g
  let match
  while ((match = spaces.exec(text))) {
    const at = match.index
    const relative = at / text.length
    const distance = Math.abs(relative - .5)
    const score = distance - (/[,.!?;:，。！？、]$/.test(text.slice(0, at)) ? .13 : 0)
    if (score < cost) { best = at; cost = score }
  }
  if (best < 0) {
    const clusters = []
    for (const ch of Array.from(text)) {
      const last = clusters.length - 1
      if (last >= 0 && (/[\u0300-\u036f\ufe00-\ufe0f\u200d\u3099\u309a]/.test(ch)
          || clusters[last].endsWith("\u200d") || (ch.codePointAt(0) >= 0x1f3fb && ch.codePointAt(0) <= 0x1f3ff)))
        clusters[last] += ch
      else clusters.push(ch)
    }
    best = clusters.slice(0, Math.floor(clusters.length / 2)).join("").length
  } else if (size <= 2 * width && (measure(text.slice(0, best)) > width || measure(text.slice(best).trim()) > width)) {
    // The best punctuation break can leave one over-wide half. Try nearby
    // spaces before making a second page.
    spaces.lastIndex = 0
    let closest = Infinity
    while ((match = spaces.exec(text))) {
      const at = match.index
      const delta = Math.abs(at - text.length / 2)
      if (delta < closest && measure(text.slice(0, at)) <= width && measure(text.slice(at).trim()) <= width) {
        closest = delta
        best = at
      }
    }
  }
  return best
}

function layout(text, width, measure) {
  const length = measure(text)
  if (length <= width) return {display: text, rows: 1}
  const at = divide(text, measure, width)
  if (at <= 0) return {display: text, rows: 1}
  const a = text.slice(0, at).trim(), b = text.slice(at).trim()
  if (measure(a) <= width && measure(b) <= width) return {display: a + "\n" + b, rows: 2}
  return {split: at}
}

function build(entries, trackDuration, width, measureText, previewMeasure) {
  // Measurements cross into Qt and shape the entire string. Reuse repeats
  // (including choruses) only for this font and this recording.
  const widths = new Map()
  function measure(text) {
    if (!widths.has(text)) widths.set(text, measureText(text))
    return widths.get(text)
  }
  const words = [], pages = []
  const rows = (entries || []).slice(0, 1200)
  const limit = Math.max(64, width)
  const smaller = previewMeasure || measure
  let chars = 0, previous = null, maxRows = 1, maxPreview = 1
  let simultaneous = ""
  function append(start, end, text, shaped, join) {
    if (pages.length >= 4096) return
    // A fast exchange reads as one phrase. Never steal from a later verse,
    // join across a marked rest, or run the phrase into a third row.
    if (join && previous && start - previous.time < 1.65 && start <= previous.end + .001) {
      const combined = previous.text + " " + text
      const fit = layout(combined, limit, measure)
      if (fit.display) {
        previous.text = combined
        previous.display = fit.display
        previous.rows = fit.rows
        previous.end = end
        return
      }
    }
    previous = {time: start, end: end, text: text, display: shaped.display, rows: shaped.rows}
    pages.push(previous)
  }

  for (let i = 0; i < rows.length && chars < 200000 && pages.length < 4096; ++i) {
    const row = rows[i]
    if (!row || !isFinite(row.time)) continue
    const start = Math.max(0, row.time)
    let text = String(row.text || "").trim().slice(0, Math.min(4096, 200000 - chars))
    chars += text.length
    const next = rows[i+1]
    const markers = Array.isArray(row.wordTimes) ? row.wordTimes.slice(0, 128) : []
    const last = markers[markers.length - 1]
    const stop = last && last.rest && last.time > start ? last.time : Infinity
    const following = next && isFinite(next.time) ? next.time : Infinity
    const tail = Math.max(start + Math.min(12, Math.max(4, text.length * .12)),
      last && isFinite(last.time) ? last.time + 2.4 : 0)
    const end = Math.min(stop, following, trackDuration > start ? trackDuration : Infinity,
      following === Infinity || following - start > Math.max(9, tail - start + 3) ? tail : Infinity)
    const anchors = []
    let cursor = 0
    for (const mark of markers) {
      if (!mark || !isFinite(mark.time)) continue
      const label = String(mark.text || "").trim()
      const at = text.indexOf(label, cursor)
      const join = at === cursor ? "" : " "
      if (at >= 0 && label) {
        anchors.push({at: at, time: mark.time})
        cursor = at + label.length
      }
      const prev = words[words.length - 1]
      if (prev && prev.line === i && prev.time === mark.time && label && !prev.rest)
        prev.text += join + label
      else if (words.length < 4096)
        words.push({time: mark.time, text: label, rest: !label, line: i})
    }
    if (!markers.length && words.length < 4096) words.push({time: start, text: text, rest: !text, line: i})
    if (!text) { previous = null; continue }

    function place(part, offset, from, to) {
      if (pages.length >= 4096) return
      const fit = layout(part, limit, measure)
      // Split extended verses at a breath when there is enough time to read
      // both halves. Keep rapid, short lines together whenever they fit.
      const at = fit.split || (to - from >= 3.6 && part.split(/\s+/).length > 10
        ? divide(part, measure, limit) : 0)
      if (at > 0) {
        const a = part.slice(0, at).trim(), b = part.slice(at).trim()
        const index = part.length - b.length
        const cue = anchors.find(m => m.at === offset + index && m.time > from && m.time < to)
        const turn = cue ? cue.time : from + (to - from) * index / part.length
        place(a, offset, from, turn)
        place(b, offset + index, turn, to)
      } else append(from, to, part, fit, offset === 0)
    }
    // Stacked vocals share an interval. A zero-duration page would disappear
    // before the first paint. Retain both parts in the original source order.
    if (following === start && next.text && simultaneous.length + text.length < 4096 && chars < 200000) {
      simultaneous += text + " "
      continue
    }
    if (simultaneous) {
      text = simultaneous + text
      for (const anchor of anchors) anchor.at += simultaneous.length
      simultaneous = ""
    }
    place(text, 0, start, end)
    if (stop < following) previous = null
  }
  words.sort((a, b) => a.time - b.time || Number(b.rest) - Number(a.rest) || a.line - b.line)
  for (const group of pages) {
    group.preview = smaller(group.text) <= limit ? group.text : group.display
    maxRows = Math.max(maxRows, group.rows)
    if (group.preview.indexOf("\n") >= 0) maxPreview = 2
  }
  return {words: words, pages: pages, rows: maxRows, previewRows: maxPreview}
}
