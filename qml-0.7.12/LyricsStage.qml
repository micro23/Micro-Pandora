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
  readonly property real lyricLeadSeconds: 0.20

  signal nudgeRequested(real delta)
  signal resetRequested()

  implicitHeight: Math.max(Commons.Style.space(44), row.implicitHeight + Commons.Style.space(12))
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
  readonly property int maxRenderedWords: 41
  readonly property int windowShift: 20
  readonly property int wordsBeforeAnchor: 8
  property var words: []
  readonly property int firstVisibleWord: {
    if (!words.length) return 0
    var latestStart = Math.max(0, words.length - maxRenderedWords)
    var desiredStart = Math.max(0, (current >= 0 ? current : 0) - wordsBeforeAnchor)
    return Math.min(latestStart, Math.floor(desiredStart / windowShift) * windowShift)
  }
  readonly property var visibleWords: {
    var start = firstVisibleWord
    var out = []
    for (var i = 0; i < maxRenderedWords && start + i < words.length; i++) {
      var word = words[start + i]
      out.push({
        text: word.text,
        time: word.time,
        line: word.line,
        lineStart: word.lineStart,
        rest: word.rest === true,
        explicitTiming: word.explicitTiming === true,
        globalIndex: start + i
      })
    }
    return out
  }

  onTimedLinesChanged: {
    rebuildWords()
    syncClock()
  }
  onActiveChanged: if (active) syncClock()

  function syncClock() {
    base = position
    stamp = Date.now()
    smooth = position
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
        for (var w = 0; w < timedCount; w++) {
          var timedWord = entry.wordTimes[w]
          if (!timedWord || typeof timedWord !== "object") continue
          var timedText = String(timedWord.text || "").slice(0, maxWordChars)
          if (!timedText) continue
          if (totalChars + timedText.length > maxInputChars) break
          totalChars += timedText.length
          var timedAt = Number(timedWord.time)
          timedAt = Math.max(lastWordTime,
            isFinite(timedAt) ? Math.max(0, Math.min(86400, timedAt)) : t)
          lastWordTime = timedAt
          out.push({
            text: timedText,
            time: timedAt,
            line: i,
            lineStart: w === 0,
            explicitTiming: true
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
      var span = Math.min(gap * 0.92, Math.max(0.7, totalSyl * 0.34 + 0.45))
      var tightLine = gap <= span * 1.1
      var weights = []
      var totalWeight = 0
      for (var k = 0; k < parts.length; k++) {
        var wt = wordWeight(parts[k], k === parts.length - 1, tightLine)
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

  // Smooth position between the service's reports with gradual drift convergence.
  property real smooth: 0
  property real base: 0
  property real stamp: 0
  onPositionChanged: {
    var est = playing ? base + (Date.now() - stamp) / 1000 : smooth
    var drift = est - position
    if (!playing || Math.abs(drift) >= 0.65) {
      base = position
    } else if (Math.abs(drift) > 0.12) {
      base = est - drift * 0.35
    } else {
      base = est
    }
    stamp = Date.now()
    smooth = base
  }
  // pause/resume: the clock picks up where it stopped
  onPlayingChanged: { base = smooth; stamp = Date.now() }
  Timer {
    interval: 20
    repeat: true
    running: stage.active && stage.playing && stage.words.length > 0
    onTriggered: stage.smooth = stage.base + (Date.now() - stage.stamp) / 1000
  }

  readonly property int current: {
    var list = words
    var count = list.length
    if (!count) return -1
    var target = smooth + syncOffset + lyricLeadSeconds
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
  readonly property real scrollProgress: {
    var at = current >= 0 ? current : 0
    if (at + 1 >= words.length) return 0
    var start = Number(words[at].time)
    var end = Number(words[at + 1].time)
    if (!isFinite(start) || !isFinite(end) || end <= start) return 0
    var target = smooth + syncOffset + lyricLeadSeconds
    return Math.max(0, Math.min(1, (target - start) / (end - start)))
  }
  readonly property var activeItem: current >= firstVisibleWord
    ? strip.itemAt(current - firstVisibleWord) : (words.length ? strip.itemAt(0) : null)
  readonly property var nextItem: current + 1 >= firstVisibleWord
    ? strip.itemAt(current - firstVisibleWord + 1) : null

  Item {
    id: stripViewport
    anchors.fill: parent

    Rectangle {
      id: activeWordGlow
      objectName: "lyricsActiveWordGlow"
      visible: stage.current >= 0 && stage.activeItem !== null
      readonly property real padX: Commons.Style.space(9)
      readonly property real markerHeight: Commons.Style.space(34)
      x: stage.activeItem
        ? row.x + stage.activeItem.x + stage.activeItem.leftPadding - padX
        : stage.scrollAnchorX - width / 2
      y: Math.round((stage.height - height) / 2)
      width: stage.activeItem
        ? Math.max(0, stage.activeItem.width - stage.activeItem.leftPadding) + padX * 2 : 0
      height: Math.min(stage.height - Commons.Style.space(2), markerHeight)
      radius: Commons.Style.space(10)
      gradient: Gradient {
        GradientStop { position: 0.0; color: Commons.Util.alpha(stage.accent, 0.28) }
        GradientStop { position: 0.5; color: Commons.Util.alpha(stage.accent, 0.17) }
        GradientStop { position: 1.0; color: Commons.Util.alpha(stage.accent, 0.24) }
      }
      border.width: 1
      border.color: Commons.Util.alpha(stage.accent, 0.8)

      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: parent.radius - 1
        color: "transparent"
        border.width: 1
        border.color: Commons.Util.alpha(stage.accent, 0.16)
      }
    }

    Row {
      id: row
      objectName: "lyricsTicker"
      spacing: Commons.Style.space(13)
      height: parent.height
      x: {
        if (!stage.activeItem) return stage.scrollAnchorX
        var from = stage.activeItem.x + (stage.activeItem.width + stage.activeItem.leftPadding) / 2
        if (stage.current < 0) return stage.scrollAnchorX - from
        var to = stage.nextItem
          ? stage.nextItem.x + (stage.nextItem.width + stage.nextItem.leftPadding) / 2 : from
        return stage.scrollAnchorX - (from + (to - from) * stage.scrollProgress)
      }

      Repeater {
        id: strip
        model: stage.visibleWords

        Text {
          id: lyricWord
          objectName: "lyricWord"
          required property var modelData
          required property int index
          readonly property int globalIndex: modelData.globalIndex
          readonly property bool singing: globalIndex === stage.current
          readonly property bool showBreakDot: !!modelData.lineStart && globalIndex > 0
          readonly property real textCenterX: x + (width + leftPadding) / 2
          anchors.verticalCenter: parent.verticalCenter
          leftPadding: showBreakDot ? Commons.Style.space(14) : 0
          text: modelData.text
          textFormat: Text.PlainText
          color: stage.foreground
          opacity: singing ? 1 : (globalIndex < stage.current ? 0.7 : 0.94)
          style: Text.Outline
          styleColor: "#aa000000"
          font.family: stage.fontFamily
          font.pixelSize: Commons.Style.space(22)
          font.weight: Font.DemiBold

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
