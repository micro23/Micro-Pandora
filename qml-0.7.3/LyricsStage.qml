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

  implicitHeight: Math.max(Commons.Style.space(44), row.implicitHeight + Commons.Style.space(12))
  height: implicitHeight
  clip: true

  // ── Words with estimated or inline times ────────────────
  // Rough syllable count: vowel groups for Latin words, length fallback for
  // numbers and non-Latin scripts so every token gets proportional time.
  function syllables(word) {
    var raw = String(word || "").trim()
    var latin = raw.toLowerCase().replace(/[^a-z]/g, "")
    if (latin) {
      var n = (latin.replace(/e$/, "").match(/[aeiouy]+/g) || []).length
      return Math.max(1, n)
    }
    var stripped = raw.replace(/[\s.,!?;:'"()\[\]{}-]/g, "")
    return Math.max(1, Math.min(5, Math.ceil(stripped.length / 2)))
  }

  property var words: []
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
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      var t = Number(entry.time) || 0
      var nextT = i + 1 < entries.length ? Number(entries[i + 1].time) : t + 4
      if (Array.isArray(entry.wordTimes) && entry.wordTimes.length > 0) {
        for (var w = 0; w < entry.wordTimes.length; w++) {
          out.push({
            text: entry.wordTimes[w].text,
            time: entry.wordTimes[w].time,
            line: i,
            lineStart: w === 0
          })
        }
        continue
      }
      var parts = String(entry.text || "").split(/\s+/).filter(function(w) { return w !== "" })
      if (!parts.length) {
        out.push({ text: "♪", time: t, line: i, lineStart: true })
        continue
      }
      // Spread the words over the whole line by syllables (singers hold long
      // words longer). Clamp gap so duplicate timestamps never invert timing.
      var syl = parts.map(stage.syllables)
      var total = syl.reduce(function(n, v) { return n + v }, 0)
      var gap = Math.max(0.25, nextT - t)
      var span = Math.min(gap * 0.92, Math.max(0.8, total * 0.42 + 0.7))
      var at = t
      for (var k = 0; k < parts.length; k++) {
        out.push({ text: parts[k], time: at, line: i, lineStart: k === 0 })
        at += span * syl[k] / total
      }
    }
    words = out
  }

  // Smooth position between the service's reports.
  // A report a hair behind our running clock is ignored (it would step the
  // word back); a real jump (seek, new song) is taken as is.
  property real smooth: 0
  property real base: 0
  property real stamp: 0
  onPositionChanged: {
    var est = playing ? base + (Date.now() - stamp) / 1000 : smooth
    base = (position < est && est - position < 0.8) ? est : position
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
    var target = smooth + 0.12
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

  readonly property var activeItem: current >= 0 ? strip.itemAt(current) : null
  readonly property real activeLeftInset: activeItem ? activeItem.leftPadding : 0
  readonly property real activeWordWidth: activeItem ? Math.max(0, activeItem.width - activeLeftInset) : 0

  function slotCenter(i) {
    var item = strip.itemAt(i)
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
      visible: stage.current >= 0 && stage.activeItem !== null && stage.activeWordWidth > 0
      readonly property real padX: Commons.Style.space(10)
      readonly property real pillHeight: Math.min(stage.height - Commons.Style.space(4),
        (stage.activeItem ? stage.activeItem.height : Commons.Style.space(28)) + Commons.Style.space(8))
      x: stage.activeItem ? row.x + stage.activeItem.x + stage.activeLeftInset - padX : 0
      y: Math.round((stage.height - pillHeight) / 2)
      width: stage.activeWordWidth + padX * 2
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
        return stage.slotCenter(Math.max(0, stage.current))
      }
      x: stage.targetCenterX - activeOffset

      Behavior on x {
        NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic }
      }

      Repeater {
        id: strip
        model: stage.words

        Text {
          id: wordItem
          objectName: "lyricWord"
          required property var modelData
          required property int index
          readonly property bool singing: index === stage.current
          readonly property int distance: stage.current >= 0 ? Math.abs(index - stage.current) : index
          readonly property bool showBreakDot: !!(modelData.lineStart && index > 0)
          readonly property real wordScreenCenter: row.x + x + leftPadding + (width - leftPadding) / 2
          readonly property real edgeZone: Math.max(Commons.Style.space(48), stage.width * 0.10)
          readonly property real edgeFactor: singing || stage.width <= 0 ? 1.0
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
}
