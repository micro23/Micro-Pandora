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
  readonly property int listCacheBuffer: Math.max(Commons.Style.space(1400), width * 4)
  property var words: []

  onTimedLinesChanged: {
    rebuildWords()
    syncClock()
  }
  onActiveChanged: if (active) { syncClock(); updateTickerScroll() }

  function syncClock() {
    smooth = position
    clockRate = 1
    lastClockTick = Date.now()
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

  // Keep the lyric clock continuous between backend reports. Correct small
  // drift by changing its rate, not by jumping its position on every poll.
  property real smooth: 0
  property real clockRate: 1
  property real lastClockTick: 0

  function advanceClock(now) {
    if (!playing || !active || !words.length) return
    var elapsed = Math.max(0, Math.min(0.1, (Number(now) - lastClockTick) / 1000))
    lastClockTick = Number(now)
    smooth += elapsed * clockRate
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
    clockRate = Math.max(0.97, Math.min(1.03, 1 + drift * 0.12))
  }
  onPlayingChanged: {
    lastClockTick = Date.now()
    clockRate = 1
    if (!playing) smooth = position
  }
  Timer {
    interval: 16
    repeat: true
    running: stage.active && stage.playing && stage.words.length > 0
    onTriggered: stage.advanceClock(Date.now())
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
  readonly property var activeItem: current >= 0 ? row.itemAtIndex(current)
    : (words.length ? row.itemAtIndex(0) : null)
  readonly property var nextItem: current >= 0 && current + 1 < words.length
    ? row.itemAtIndex(current + 1) : null
  readonly property real activeWordCenterX: activeItem
    ? activeItem.x - row.contentX + activeItem.width / 2 : scrollAnchorX
  readonly property real scrollProgress: {
    var at = current >= 0 ? current : 0
    if (current < 0 || at + 1 >= words.length) return 0
    var start = Number(words[at].time)
    var end = Number(words[at + 1].time)
    if (!isFinite(start) || !isFinite(end) || end <= start) return 0
    var target = smooth + syncOffset + lyricLeadSeconds
    return Math.max(0, Math.min(1, (target - start) / (end - start)))
  }

  function updateTickerScroll() {
    if (!active || row.count <= 0) return
    var index = Math.max(0, Math.min(row.count - 1, current >= 0 ? current : 0))
    var fromItem = row.itemAtIndex(index)
    if (!fromItem || fromItem.index !== index) {
      alignRetry.restart()
      return
    }
    var toItem = row.itemAtIndex(Math.min(index + 1, row.count - 1))
    if (!toItem) {
      alignRetry.restart()
      return
    }
    var from = fromItem.x + fromItem.width / 2
    var to = toItem.x + toItem.width / 2
    row.contentX = from + (to - from) * scrollProgress - scrollAnchorX
  }

  function resetTickerModel() {
    if (!active || row.count <= 0) return
    var index = Math.max(0, Math.min(row.count - 1, current >= 0 ? current : 0))
    row.positionViewAtIndex(index, ListView.Center)
    updateTickerScroll()
  }

  Timer {
    id: alignRetry
    interval: 16
    repeat: false
    onTriggered: stage.updateTickerScroll()
  }

  onSmoothChanged: updateTickerScroll()
  onScrollAnchorXChanged: updateTickerScroll()
  onWidthChanged: updateTickerScroll()
  onSyncOffsetChanged: updateTickerScroll()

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
      visible: stage.current >= 0 && stage.activeItem !== null
      readonly property real padX: Commons.Style.space(9)
      readonly property real markerHeight: Commons.Style.space(34)
      x: stage.activeWordCenterX - width / 2
      y: Math.round((stage.height - height) / 2)
      width: stage.activeItem ? stage.activeItem.textWidth + padX * 2 : 0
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

    ListView {
      id: row
      objectName: "lyricsTicker"
      anchors.fill: parent
      orientation: ListView.Horizontal
      spacing: Commons.Style.space(16)
      clip: true
      interactive: false
      boundsBehavior: Flickable.StopAtBounds
      cacheBuffer: stage.listCacheBuffer
      model: stage.words
      currentIndex: stage.current >= 0 ? stage.current : 0
      onWidthChanged: stage.updateTickerScroll()
      onModelChanged: stage.resetTickerModel()
      Component.onCompleted: stage.resetTickerModel()
      headerPositioning: ListView.InlineHeader
      header: Item { width: stage.scrollAnchorX; height: row.height }
      footer: Item {
        width: stage.width - stage.scrollAnchorX + Commons.Style.space(240)
        height: row.height
      }

      delegate: Item {
          id: lyricWord
          objectName: "lyricWord"
          required property var modelData
          required property int index
          readonly property int globalIndex: index
          readonly property bool singing: globalIndex === stage.current
          readonly property bool showBreakDot: !!modelData.lineStart && globalIndex > 0
          readonly property real leftPadding: showBreakDot ? Commons.Style.space(14) : 0
          readonly property real textWidth: lyricLabel.implicitWidth
          width: textWidth + leftPadding * 2
          height: row.height

          Text {
            id: lyricLabel
            x: lyricWord.leftPadding
            anchors.verticalCenter: parent.verticalCenter
            text: lyricWord.modelData.text
            textFormat: Text.PlainText
            color: lyricWord.singing ? stage.foreground
              : Qt.tint(stage.foreground, Commons.Util.alpha(
                  lyricWord.globalIndex > stage.current ? stage.accentAlt : stage.accent,
                  lyricWord.globalIndex > stage.current ? 0.42 : 0.24))
            opacity: lyricWord.singing ? 1
              : (lyricWord.globalIndex < stage.current ? 0.62 : 0.90)
            style: Text.Outline
            styleColor: "#aa000000"
            font.family: stage.fontFamily
            font.pixelSize: Commons.Style.space(24)
            font.weight: Font.DemiBold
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
