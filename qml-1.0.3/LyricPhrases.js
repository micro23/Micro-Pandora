.pragma library

// Only long line-timed passages need estimated page turns. Leave short lines
// intact and never present an estimated word as a recording timestamp.
function lineParts(text, start, end, measure, width) {
  const tokens = text.match(/\S+/g) || []
  const duration = end - start
  const count = Math.min(tokens.length, Math.floor(duration / 1.8),
    Math.max(Math.ceil(tokens.length / 10), Math.ceil(measure(text) / (width * 1.65))))
  if (count < 2) return [{time: start, text: text}]
  const weights = [0]
  for (const token of tokens)
    weights.push(weights[weights.length - 1] + Math.sqrt(Array.from(token).length) + 0.6)
  const parts = []
  let first = 0
  for (let part = 0; part < count; part++) {
    let last = tokens.length
    if (part + 1 < count) {
      const target = weights[first] + (weights[tokens.length] - weights[first]) / (count - part)
      let best = Infinity
      for (let i = first + 1; i <= tokens.length - (count - part - 1); i++) {
        const distance = Math.abs(weights[i] - target)
        const cost = distance - (/[,.!?;:，。！？]$/.test(tokens[i - 1]) ? 2.2 : 0)
        if (cost < best) { best = cost; last = i }
        if (weights[i] > target + 3) break
      }
    }
    parts.push({time: start + duration * weights[first] / weights[tokens.length],
      text: tokens.slice(first, last).join(" ")})
    first = last
  }
  return parts
}

function build(entries, trackDuration, width, measure) {
  const words = [], pages = []
  let chars = 0
  const rows = (entries || []).slice(0, 1200)
  for (let line = 0; line < rows.length && words.length < 4096 && chars < 200000; line++) {
    const row = rows[line]
    if (!row || !isFinite(row.time)) continue
    const start = Math.max(0, row.time)
    const text = String(row.text || "").trim().slice(0, Math.min(4096, 200000 - chars))
    chars += text.length
    const enhanced = Array.isArray(row.wordTimes) && row.wordTimes.length > 0
    const end = line + 1 < rows.length && rows[line + 1] ? rows[line + 1].time : trackDuration
    const pieces = enhanced ? row.wordTimes.slice(0, 128) : lineParts(text, start, end, measure, width)
    let cursor = 0
    for (let i = 0; i < pieces.length && words.length < 4096; i++) {
      const piece = pieces[i]
      if (!piece || !isFinite(piece.time)) continue
      const label = String(piece.text || "").trim().slice(0, enhanced ? 128 : 4096)
      const at = text.indexOf(label, cursor)
      const separator = i && enhanced && at === cursor ? "" : " "
      if (at >= 0) cursor = at + label.length
      const time = Math.max(0, piece.time)
      const prev = words[words.length - 1]
      if (enhanced && prev && prev.line === line && prev.time === time && label && !prev.rest)
        prev.text += separator + label
      else
        words.push({time: time, text: label, line: line, order: words.length, separator: separator, rest: !label,
          // A long line split by lineParts has its own readable pages.
          newPage: !enhanced && i > 0})
    }
  }
  words.sort((a, b) => a.time - b.time || Number(b.rest) - Number(a.rest) || a.order - b.order)
  let page = null
  for (let i = 0; i < words.length; i++) {
    const cue = words[i], prev = words[i - 1]
    if (cue.rest) { page = null; cue.page = -1; continue }
    // Keep a quick exchange on one page. Once it is on screen, only the
    // highlight moves. A recorded word boundary is always authoritative.
    const join = page && prev.line === cue.line ? cue.separator : " "
    if (!page || (cue.time > page.time && (cue.newPage
        || (prev.line !== cue.line && cue.time - page.time >= 1.65)
        || (cue.time - page.time >= 1.35 && measure(page.text + join + cue.text) > width * 1.58)))) {
      page = {time: cue.time, text: "", first: i, last: i}
      pages.push(page)
    }
    if (page.text) page.text += join
    cue.from = page.text.length
    page.text += cue.text
    cue.to = page.text.length
    cue.page = pages.length - 1
    page.last = i
  }
  // Resolve instrumental breaks once, even when a source contains many empty tags.
  let nextPage = -1
  for (let i = words.length - 1; i >= 0; i--) {
    if (words[i].page >= 0) nextPage = words[i].page
    else words[i].nextPage = nextPage
  }
  let widest = 0
  for (const group of pages) widest = Math.max(widest, measure(group.text))
  return {words: words, pages: pages, widest: widest}
}
