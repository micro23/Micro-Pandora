import QtQuick
import qs.Commons as Commons

// lrclib times whole lines (and occasional <mm:ss.xx> word tags).
// Estimate word timing by syllable count when explicit word tags are absent.
Item {
  id: stage

  property var timedLines: []              // [{ time, text, wordTimes? }] from the service
  property real position: 0                // play position the service reports, seconds
  property bool playing: false
  property bool active: visible
  property color foreground: "white"
  property color accent: "white"
  property color accentAlt: "white"
  property string fontFamily: ""
  property real targetCenterX: width / 2
  property real syncOffset: 0
  readonly property real lyricLeadSeconds: 0.08
  readonly property real fastCueInterval: 0.28
  property int cueSlideDuration: Commons.Style.duration(240)

  signal nudgeRequested(real delta)
  signal resetRequested()

  implicitHeight: Math.max(Commons.Style.space(44), metrics.height + Commons.Style.space(12))
  height: implicitHeight
  clip: true

  // ── Words with estimated or inline times ────────────────
  // Rough syllable count: vowel groups for Latin words (handling syllabic
  // endings like -le/-nt/-sm), plus length fallback for numbers/non-Latin text.
  function syllables(word) {
    var raw = String(word || "").trim()
    var latin = raw.toLowerCase().replace(/[^a-z]/g, "")
    if (latin) {
      var trimmed = latin.replace(/(?:[^aeiouy])e$/, function(m) { return m.charAt(0) })
      var n = (trimmed.match(/[aeiouy]+/g) || []).length
      if (/[bcdfghjklmnpqrstvwxz](?:le|nt|sm)$/.test(latin)) n += 1
      return Math.max(1, n)
    }
    var stripped = raw.replace(/[\s.,!?;:'"()\[\]{}-]/g, "")
    return Math.max(1, Math.min(5, Math.ceil(stripped.length / 2)))
  }

  function wordWeight(word, isLastInLine, tightLine) {
    var raw = String(word || "").trim()
    var weight = syllables(raw)
    var bare = raw.toLowerCase().replace(/[^a-z']/g, "")
    if (/^(a|an|the|in|on|at|to|of|and|or|is|it|my|you|i|we|for|so)$/.test(bare))
      weight *= 0.78
    if (/[,;:]$/.test(raw)) weight += 0.40
    else if (/[.!?—\-]$/.test(raw)) weight += 0.65
    if (isLastInLine && !tightLine) weight += 0.35
    return Math.max(0.5, weight)
  }

  readonly property int maxTimedLines: 1200
  readonly property int maxInputChars: 200000
  readonly property int maxLineChars: 4096
  readonly property int maxWordsPerLine: 128
  readonly property int maxWordChars: 128
  readonly property int maxWords: 4096
  readonly property real overscan: Math.max(Commons.Style.space(280), width * 0.45)
  readonly property real wordSpacing: Commons.Style.space(16)
  property var words: []

  onTimedLinesChanged: {
    rebuildWords()
    resetTickerGeometry()
    syncClock()
  }
  onActiveChanged: if (active) { syncClock(); updateTickerScroll() }

  function syncClock() {
    smooth = position
    clockRate = 1
  }

  function rebuildWords() {
    var entries = timedLines || []
    var out = []
    var totalChars = 0
    var lastWordTime = 0
    var entryCount = Math.min(entries.length, maxTimedLines)
    for (var i = 0; i < entryCount && out.length < maxWords; i++) {
      var entry = entries[i]
      if (!entry || typeof entry !== "object") continue
      var t = Number(entry.time)
      if (!isFinite(t)) t = 0
      t = Math.max(0, Math.min(86400, t))
      var nextT = t + 4
      if (i + 1 < entryCount) {
        nextT = Number(entries[i + 1].time)
        if (!isFinite(nextT)) nextT = t + 4
        nextT = Math.max(0, Math.min(86400, nextT))
      }

      if (Array.isArray(entry.wordTimes) && entry.wordTimes.length > 0) {
        var timedCount = Math.min(entry.wordTimes.length, maxWordsPerLine, maxWords - out.length)
        let groupStart = 0
        let groupEnd = 0
        let groupSpan = 0
        for (var w = 0; w < timedCount; w++) {
          var timedWord = entry.wordTimes[w]
          if (!timedWord || typeof timedWord !== "object") continue
          var timedText = String(timedWord.text || "").slice(0, maxWordChars)
          if (!timedText) continue
          if (totalChars + timedText.length > maxInputChars) break
          totalChars += timedText.length
          let timedAt = Number(timedWord.time)
          if (!isFinite(timedAt)) timedAt = t
          if (w >= groupEnd) {
            groupStart = w
            groupEnd = w + 1
            // A single enhanced-LRC tag can introduce several words. Spread
            // those words until the next tagged cue without shifting that cue.
            while (groupEnd < timedCount && Number(entry.wordTimes[groupEnd]?.time) === timedAt)
              groupEnd++
            const following = groupEnd < timedCount ? Number(entry.wordTimes[groupEnd]?.time) : nextT
            groupSpan = Math.max(0, Math.min((groupEnd - groupStart) * 0.24, following - timedAt))
            if (!isFinite(groupSpan)) groupSpan = 0
          }
          timedAt += groupSpan * (w - groupStart) / (groupEnd - groupStart)
          timedAt = Math.max(lastWordTime, Math.max(0, Math.min(86400, timedAt)))
          lastWordTime = timedAt
          out.push({
            text: timedText,
            time: timedAt,
            line: i,
            lineStart: w === 0,
            explicitTiming: w === groupStart
          })
          if (out.length >= maxWords) break
        }
        if (totalChars >= maxInputChars) break
        continue
      }

      var rawText = String(entry.text || "")
      var remainingChars = maxInputChars - totalChars
      if (remainingChars <= 0) break
      var text = rawText.slice(0, Math.min(maxLineChars, remainingChars))
      totalChars += text.length
      var parts = []
      var wordPattern = /\S+/g
      var wordMatch = wordPattern.exec(text)
      while (wordMatch && parts.length < maxWordsPerLine) {
        parts.push(wordMatch[0].slice(0, maxWordChars))
        wordMatch = wordPattern.exec(text)
      }
      if (!parts.length) {
        var restAt = Math.max(lastWordTime, t)
        lastWordTime = restAt
        out.push({ text: "♪", time: restAt, line: i, lineStart: true, rest: true,
          explicitTiming: false })
        continue
      }

      // Spread words across the line by syllable, punctuation cadence, and
      // final-note hold; mark long instrumental gaps (> 3s) with a ♪ rest.
      var gap = Math.max(0.25, nextT - t)
      var totalSyl = 0
      for (var s = 0; s < parts.length; s++) totalSyl += syllables(parts[s])
      const syllablesPerSecond = totalSyl / gap
      const density = Math.max(0, Math.min(1, (syllablesPerSecond - 3.5) / 3.5))
      var span = Math.min(gap * (0.92 + 0.07 * density), Math.max(0.7, totalSyl * 0.34 + 0.45))
      var tightLine = gap <= span * 1.1
      var weights = []
      var totalWeight = 0
      for (var k = 0; k < parts.length; k++) {
        const stress = wordWeight(parts[k], k === parts.length - 1, tightLine)
        // Syllable and punctuation heuristics can exaggerate pauses in fast
        // verses. Blend them towards even spacing as the line gets denser.
        var wt = stress * (1 - 0.67 * density) + totalSyl / parts.length * 0.67 * density
        weights.push(wt)
        totalWeight += wt
      }
      var at = Math.max(lastWordTime, t)
      for (var m = 0; m < parts.length && out.length < maxWords; m++) {
        at = Math.max(lastWordTime, at)
        out.push({ text: parts[m], time: at, line: i, lineStart: m === 0,
          explicitTiming: false })
        lastWordTime = at
        at += span * weights[m] / Math.max(0.1, totalWeight)
      }
      if (out.length < maxWords && i + 1 < entryCount && gap - span >= 3.0) {
        var gapRestAt = Math.max(lastWordTime, t + span + 0.45)
        lastWordTime = gapRestAt
        out.push({ text: "♪", time: gapRestAt, line: i, lineStart: true,
          rest: true, explicitTiming: false })
      }
    }
    words = out
  }

  // Keep the lyric clock continuous between backend reports. Correct small
  // drift by changing its rate, not by jumping its position on every poll.
  property real smooth: 0
  property real clockRate: 1

  function advanceClock(seconds) {
    if (!playing || !active || !words.length) return
    smooth += Math.max(0, Math.min(0.50, seconds)) * clockRate
  }

  onPositionChanged: {
    if (!playing) {
      syncClock()
      return
    }
    var drift = position - smooth
    if (!isFinite(drift)) return
    if (Math.abs(drift) >= 1.5) {
      syncClock()
      return
    }
    const limit = Math.abs(drift) > 0.35 ? 0.10 : 0.03
    clockRate = Math.max(1 - limit, Math.min(1 + limit, 1 + drift * 0.12))
  }
  onPlayingChanged: {
    clockRate = 1
    if (!playing) smooth = position
    updateTickerScroll()
  }
  FrameAnimation {
    running: stage.active && stage.playing && stage.words.length > 0
    onTriggered: stage.advanceClock(frameTime)
  }

  readonly property real lyricTime: smooth + syncOffset + lyricLeadSeconds
  readonly property int current: wordIndexAt(lyricTime)
  readonly property bool singingNow: active && playing && current >= 0
    && current < words.length && (lyricTime - words[current].time) < 2.4

  function wordIndexAt(target) {
    var list = words
    var count = list.length
    if (!count) return -1
    if (list[0].time > target) return -1
    var lo = 0
    var hi = count - 1
    while (lo < hi) {
      var mid = (lo + hi + 1) >> 1
      if (list[mid].time <= target) lo = mid
      else hi = mid - 1
    }
    return lo
  }

  readonly property real scrollAnchorX: Math.max(Commons.Style.space(40),
    Math.min(width - Commons.Style.space(40), targetCenterX))
  property var wordGeometry: []
  property var activeWordLayout: null
  property real stripOffset: 0
  property int firstRendered: 0
  property bool tickerReady: false
  readonly property real activeWordCenterX: activeWordLayout
    ? activeWordLayout.center - stripOffset : scrollAnchorX

  TextMetrics {
    id: metrics
    font.family: stage.fontFamily
    font.pixelSize: Commons.Style.space(24)
    font.weight: Font.DemiBold
    onFontChanged: if (stage) stage.resetTickerGeometry()
  }

  ListModel { id: visibleWords }

  // Measure each word once, as it approaches the viewport. Its X never
  // changes when other words enter or leave the overscan area.
  function measureThrough(index, rightEdge) {
    const layout = wordGeometry
    let x = layout.length ? layout[layout.length - 1].end + wordSpacing : 0
    while (layout.length < words.length && (layout.length <= index || x < rightEdge)) {
      const i = layout.length
      const word = words[i]
      metrics.text = word.text
      const textWidth = Math.ceil(Math.max(metrics.advanceWidth, metrics.boundingRect.width))
      const dot = !!word.lineStart && i > 0
      const padding = dot ? Commons.Style.space(14) : 0
      const width = textWidth + padding * 2
      layout.push({ wordIndex: i, label: word.text, showBreakDot: dot,
        start: x, end: x + width, center: x + width / 2, labelWidth: textWidth, padding: padding })
      x += width + wordSpacing
    }
  }

  function wordAtX(x) {
    let lo = 0
    let hi = wordGeometry.length
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      if (wordGeometry[mid].end < x) lo = mid + 1
      else hi = mid
    }
    return lo
  }

  function updateWordWindow(x) {
    const left = x - overscan
    const right = x + width + overscan
    const count = visibleWords.count
    if (count) {
      const last = firstRendered + count - 1
      if ((firstRendered === 0 || wordGeometry[firstRendered].start <= x - overscan / 2)
          && (last === words.length - 1 || wordGeometry[last].end >= x + width + overscan / 2))
        return
    }
    measureThrough(-1, right)
    const first = wordAtX(left)
    const end = Math.min(wordGeometry.length, wordAtX(right) + 1)
    if (first >= firstRendered + count || end <= firstRendered) {
      visibleWords.clear()
      firstRendered = first
    } else {
      const trailing = Math.max(0, firstRendered + count - end)
      if (trailing) visibleWords.remove(count - trailing, trailing)
      if (first > firstRendered) {
        visibleWords.remove(0, first - firstRendered)
        firstRendered = first
      }
    }
    while (firstRendered > first) {
      firstRendered--
      visibleWords.insert(0, wordGeometry[firstRendered])
    }
    while (firstRendered + visibleWords.count < end)
      visibleWords.append(wordGeometry[firstRendered + visibleWords.count])
  }

  function nextDistinctCue(index) {
    let next = index + 1
    while (next + 1 < words.length && words[next + 1].time === words[next].time) next++
    return next
  }

  // Adjacent rapid cues share the same velocity at the join. A slower
  // phrase still stops at the center between glides.
  function glideProgress(index, next, t, span, distance) {
    if (span <= 0 || distance <= 0) return t
    const interval = words[next].time - words[index].time
    let startSlope = 0
    let endSlope = 0
    if (interval <= fastCueInterval) {
      let prev = index - 1
      while (prev >= 0 && words[prev].time === words[index].time) prev--
      const prevInterval = prev >= 0 ? words[index].time - words[prev].time : 0
      if (prevInterval > 0 && prevInterval <= fastCueInterval)
        startSlope = Math.min(1, (wordGeometry[index].center - wordGeometry[prev].center)
          / prevInterval * span / distance)
      if (next + 1 < words.length) {
        const after = nextDistinctCue(next)
        const nextInterval = words[after].time - words[next].time
        if (nextInterval > 0 && nextInterval <= fastCueInterval) {
          measureThrough(after, 0)
          endSlope = Math.min(1, (wordGeometry[after].center - wordGeometry[next].center)
            / nextInterval * span / distance)
        }
      }
    }
    const t2 = t * t
    const t3 = t2 * t
    return t2 * (3 - 2 * t) + (t3 - 2 * t2 + t) * startSlope + (t3 - t2) * endSlope
  }

  function updateTickerScroll() {
    if (!tickerReady || !active || !words.length) return
    const liveIndex = wordIndexAt(lyricTime)
    const index = Math.max(0, liveIndex)
    measureThrough(index, 0)
    const word = wordGeometry[index]
    activeWordLayout = liveIndex >= 0 ? word : null
    let center = word.center
    if (playing && liveIndex >= 0 && index + 1 < words.length && cueSlideDuration > 0) {
      const nextIndex = nextDistinctCue(index)
      const nextTime = words[nextIndex].time
      const interval = nextTime - words[index].time
      const span = interval <= fastCueInterval ? interval : Math.min(interval, cueSlideDuration / 1000)
      if (span > 0 && lyricTime > nextTime - span) {
        measureThrough(nextIndex, 0)
        const distance = wordGeometry[nextIndex].center - center
        const t = Math.min(1, 1 - (nextTime - lyricTime) / span)
        center += distance * glideProgress(index, nextIndex, t, span, distance)
      }
    }

    const x = center - scrollAnchorX
    updateWordWindow(x)
    stripOffset = x
  }

  function resetTickerGeometry() {
    if (!tickerReady) return
    visibleWords.clear()
    firstRendered = 0
    wordGeometry = []
    activeWordLayout = null
    updateTickerScroll()
  }

  Component.onCompleted: {
    tickerReady = true
    resetTickerGeometry()
  }

  onWidthChanged: updateTickerScroll()
  onWordSpacingChanged: resetTickerGeometry()
  onScrollAnchorXChanged: updateTickerScroll()
  onLyricTimeChanged: updateTickerScroll()
  onCueSlideDurationChanged: updateTickerScroll()

  Item {
    id: stripViewport
    anchors.fill: parent

    Rectangle {
      objectName: "lyricsThemeRail"
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Commons.Style.space(2)
      opacity: 0.72
      gradient: Gradient {
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.18; color: Commons.Util.alpha(stage.accentAlt, 0.38) }
        GradientStop { position: 0.50; color: Commons.Util.alpha(stage.accent, 0.78) }
        GradientStop { position: 0.82; color: Commons.Util.alpha(stage.accentAlt, 0.38) }
        GradientStop { position: 1.0; color: "transparent" }
      }
    }

    Rectangle {
      id: activeWordGlow
      objectName: "lyricsActiveWordGlow"
      visible: stage.activeWordLayout !== null
      readonly property real padX: Commons.Style.space(9)
      readonly property real markerHeight: Commons.Style.space(34)
      x: stage.activeWordCenterX - width / 2
      y: Math.round((stage.height - height) / 2)
      width: stage.activeWordLayout ? stage.activeWordLayout.labelWidth + padX * 2 : 0
      height: Math.min(stage.height - Commons.Style.space(2), markerHeight)
      radius: Commons.Style.space(10)
      gradient: Gradient {
        GradientStop { position: 0.0; color: Commons.Util.alpha(stage.accent, 0.48) }
        GradientStop { position: 0.5; color: Commons.Util.alpha(stage.accent, 0.34) }
        GradientStop { position: 1.0; color: Commons.Util.alpha(stage.accent, 0.44) }
      }
      border.width: 1
      border.color: Commons.Util.alpha(stage.accentAlt, 0.96)

      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: parent.radius - 1
        color: "transparent"
        border.width: 1
        border.color: Commons.Util.alpha(stage.accentAlt, 0.24)
      }
    }

    Item {
      id: tape
      objectName: "lyricsTicker"
      x: -stage.stripOffset
      height: stage.height

      Repeater {
        model: visibleWords

        Item {
          id: lyricWord
          objectName: "lyricWord"
          required property int wordIndex
          required property string label
          required property real start
          required property real end
          required property real labelWidth
          required property real padding
          required property bool showBreakDot
          readonly property bool singing: wordIndex === stage.current
          x: start
          width: end - start
          height: tape.height

          Text {
            x: lyricWord.padding
            width: lyricWord.labelWidth
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            text: lyricWord.label
            textFormat: Text.PlainText
            color: lyricWord.singing ? stage.foreground
              : Qt.tint(stage.foreground, Commons.Util.alpha(
                  lyricWord.wordIndex > stage.current ? stage.accentAlt : stage.accent,
                  lyricWord.wordIndex > stage.current ? 0.42 : 0.24))
            opacity: lyricWord.singing ? 1
              : (lyricWord.wordIndex < stage.current ? 0.62 : 0.90)
            style: Text.Outline
            styleColor: "#aa000000"
            font: metrics.font
          }

          Rectangle {
            visible: lyricWord.showBreakDot
            width: Commons.Style.space(4)
            height: width
            radius: width / 2
            x: Commons.Style.space(3)
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Util.alpha(stage.accentAlt, 0.72)
          }
        }
      }
    }
  }

  HoverHandler { id: stageHover }

  property bool nudgeFlash: false
  function flashSyncNudge() {
    nudgeFlash = true
    nudgeFlashTimer.restart()
  }
  Timer {
    id: nudgeFlashTimer
    interval: 1600
    onTriggered: stage.nudgeFlash = false
  }

  Rectangle {
    id: syncNudgePill
    objectName: "lyricsSyncNudge"
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: nudgeRow.implicitWidth + Commons.Style.space(12)
    height: Commons.Style.space(28)
    radius: height / 2
    color: Commons.Util.alpha("#05070a", 0.76)
    border.width: 1
    border.color: Commons.Util.alpha(stage.accentAlt, 0.32)
    opacity: (stageHover.hovered || nudgeHover.hovered || stage.nudgeFlash) && stage.words.length > 0 ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(150); easing.type: Easing.OutCubic } }

    HoverHandler { id: nudgeHover }

    Row {
      id: nudgeRow
      anchors.centerIn: parent
      spacing: Commons.Style.space(4)

      Text {
        textFormat: Text.PlainText
        text: "−"
        color: minusArea.containsMouse ? stage.accent : stage.foreground
        font.family: stage.fontFamily
        font.pixelSize: Commons.Style.font.body
        font.weight: Font.Bold
        leftPadding: Commons.Style.space(4)
        rightPadding: Commons.Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        MouseArea {
          id: minusArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            stage.nudgeRequested(-0.25)
            stage.flashSyncNudge()
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: (stage.syncOffset >= 0 ? "+" : "") + stage.syncOffset.toFixed(2) + "s"
        color: Math.abs(stage.syncOffset) >= 0.01 ? stage.accent : stage.foreground
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
        anchors.verticalCenter: parent.verticalCenter
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            stage.resetRequested()
            stage.flashSyncNudge()
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: "+"
        color: plusArea.containsMouse ? stage.accent : stage.foreground
        font.family: stage.fontFamily
        font.pixelSize: Commons.Style.font.body
        font.weight: Font.Bold
        leftPadding: Commons.Style.space(4)
        rightPadding: Commons.Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        MouseArea {
          id: plusArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            stage.nudgeRequested(0.25)
            stage.flashSyncNudge()
          }
        }
      }
    }
  }
}
