import QtQuick
import QtQuick.Effects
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
  readonly property int maxRenderedWords: 31
  property var words: []
  readonly property int firstVisibleWord: {
    if (words.length <= maxRenderedWords) return 0
    var center = current >= 0 ? current : 0
    return Math.max(0, Math.min(words.length - maxRenderedWords,
      center - Math.floor(maxRenderedWords / 2)))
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
        globalIndex: start + i
      })
    }
    return out
  }
  readonly property int activeIndex: current >= firstVisibleWord
    && current < firstVisibleWord + visibleWords.length
    ? current - firstVisibleWord : -1
  readonly property var activeItem: activeIndex >= 0 ? strip.itemAt(activeIndex) : null
  readonly property real activeLeftInset: activeItem ? activeItem.leftPadding : 0
  readonly property real activeWordWidth: activeItem ? Math.max(0, activeItem.width - activeLeftInset) : 0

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
          out.push({
            text: timedText,
            time: isFinite(timedAt) ? Math.max(0, Math.min(86400, timedAt)) : t,
            line: i,
            lineStart: w === 0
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
        out.push({ text: "♪", time: t, line: i, lineStart: true, rest: true })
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
      var at = t
      for (var m = 0; m < parts.length && out.length < maxWords; m++) {
        out.push({ text: parts[m], time: at, line: i, lineStart: m === 0 })
        at += span * weights[m] / Math.max(0.1, totalWeight)
      }
      if (out.length < maxWords && i + 1 < entryCount && gap - span >= 3.0) {
        out.push({ text: "♪", time: t + span + 0.45, line: i, lineStart: true, rest: true })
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
    var target = smooth + syncOffset + 0.10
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

  function slotCenter(i) {
    var item = strip.itemAt(i - firstVisibleWord)
    if (!item) return 0
    var inset = item.leftPadding || 0
    return item.x + inset + (item.width - inset) / 2
  }

  readonly property bool useShaderMask: GraphicsInfo.api !== GraphicsInfo.Software
    && GraphicsInfo.api !== GraphicsInfo.Null

  Rectangle {
    id: edgeFadeMask
    anchors.fill: parent
    visible: false
    layer.enabled: stage.useShaderMask && width > 0 && height > 0
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: 0.08; color: "white" }
      GradientStop { position: 0.92; color: "white" }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }

  Item {
    id: stripViewport
    anchors.fill: parent
    layer.enabled: stage.useShaderMask && width > 0 && height > 0
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: edgeFadeMask
      maskThresholdMin: 0.0
      maskSpreadAtMin: 1.0
    }

    Rectangle {
      id: activePill
      visible: !!stage && stage.current >= 0 && stage.activeItem !== null && stage.activeWordWidth > 0
      readonly property real padX: Commons.Style.space(10)
      readonly property real pillHeight: stage ? Math.min(stage.height - Commons.Style.space(4),
        (stage.activeItem ? stage.activeItem.height : Commons.Style.space(28)) + Commons.Style.space(8)) : 0
      x: stage && stage.activeItem ? row.x + stage.activeItem.x + stage.activeLeftInset - padX : 0
      y: stage ? Math.round((stage.height - pillHeight) / 2) : 0
      width: stage ? stage.activeWordWidth + padX * 2 : 0
      height: pillHeight
      radius: Commons.Style.space(9)
      color: Qt.tint(Commons.Util.alpha("#05070a", 0.44), Commons.Util.alpha(stage.accent, 0.24))
      border.width: 1
      border.color: Commons.Util.alpha(stage.accent, 0.56)

      Behavior on x {
        NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic }
      }
      Behavior on width {
        NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic }
      }

      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 1
        width: Math.max(Commons.Style.space(12), parent.width * 0.52)
        height: 2
        radius: 1
        color: stage.accent
      }
    }

    Row {
      id: row
      spacing: Commons.Style.space(12)
      height: parent.height
      readonly property real activeOffset: {
        var _w = childrenRect.width
        return stage ? stage.slotCenter(Math.max(0, stage.current)) : 0
      }
      x: stage.targetCenterX - activeOffset

      Behavior on x {
        NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic }
      }

      Repeater {
        id: strip
        model: stage.visibleWords

        Text {
          id: wordItem
          objectName: "lyricWord"
          required property var modelData
          required property int index
          readonly property int globalIndex: modelData.globalIndex
          readonly property bool singing: globalIndex === stage.current
          readonly property int distance: stage.current >= 0 ? Math.abs(globalIndex - stage.current) : globalIndex
          readonly property bool showBreakDot: !!(modelData.lineStart && globalIndex > 0)
          readonly property real wordScreenCenter: row.x + x + leftPadding + (width - leftPadding) / 2
          readonly property real edgeZone: stage ? Math.max(Commons.Style.space(48), stage.width * 0.10) : Commons.Style.space(48)
          readonly property real edgeFactor: !stage || singing || stage.width <= 0 ? 1.0
            : Math.max(0.15, Math.min(1.0,
                Math.min(wordScreenCenter, stage.width - wordScreenCenter) / edgeZone))

          anchors.verticalCenter: parent.verticalCenter
          leftPadding: showBreakDot ? Commons.Style.space(18) : 0
          text: modelData.text
          textFormat: Text.PlainText
          color: singing
            ? stage.foreground
            : (index > stage.current
              ? Qt.tint(stage.foreground, Commons.Util.alpha(stage.accentAlt, 0.35))
              : stage.foreground)
          opacity: (singing ? 1.0 : Math.max(0.24, (index < stage.current ? 0.42 : 0.72) - distance * 0.035))
            * (stage.useShaderMask ? 1.0 : edgeFactor)
          style: Text.Outline
          styleColor: "#aa000000"
          font.family: stage.fontFamily
          font.pixelSize: Commons.Style.space(22)
          font.weight: singing ? Font.Bold : Font.DemiBold

          Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
          Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(140) } }

          Rectangle {
            visible: wordItem.showBreakDot
            width: Commons.Style.space(4)
            height: width
            radius: width / 2
            x: Commons.Style.space(3)
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Util.alpha(stage.accentAlt, 0.52)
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
