import QtQuick
import qs.Commons as Commons
import "LyricPhrases.js" as Phrases

Item {
  id: stage
  property var timedLines: []
  property real position: 0
  property real trackDuration: 0
  property bool playing: false
  property bool active: visible
  property bool touchLayout: false
  readonly property real previewSize: touchLayout ? 15 : Commons.Style.space(20)
  property color background: "#10121a"
  property color foreground: "white"
  property color accent: "white"
  property color accentAlt: "white"
  property string fontFamily: ""
  property real targetCenterX: width / 2
  property real syncOffset: 0
  property real reportInterval: 0.1
  signal nudgeRequested(real delta)
  signal resetRequested()

  readonly property real sidePad: Commons.Style.space(14)
  readonly property real phraseWidth: Math.max(1, Math.min(width - 2 * sidePad, Commons.Style.space(820)))
  readonly property real phraseCenter: Math.max(sidePad + phraseWidth / 2,
    Math.min(width - sidePad - phraseWidth / 2, targetCenterX))
  readonly property real typeSize: touchLayout ? (width < 350 ? 17 : 19) : Commons.Style.space(width < Commons.Style.space(550) ? 23 : 31)
  FontMetrics { id: metrics; font.family: stage.fontFamily; font.pixelSize: stage.typeSize; font.weight: Font.DemiBold }
  readonly property int layoutWidth: Math.max(96, Math.floor(phraseWidth / 24) * 24)
  readonly property var score: Phrases.build(timedLines, trackDuration, layoutWidth,
    text => metrics.advanceWidth(text))
  readonly property var words: score.words
  readonly property var cue: current >= 0 ? words[current] : null
  // A recording can end with a long instrumental and no explicit closing timestamp.
  readonly property bool finished: !!cue && current === words.length - 1
    && (cue.rest || lyricTime - cue.time >= Math.max(2.4, cue.text.length * 0.12))
  readonly property var page: cue && !finished && cue.page >= 0 ? score.pages[cue.page] : null
  readonly property int nextPage: !cue ? 0 : cue.rest ? cue.nextPage : cue.page + 1
  readonly property string preview: nextPage >= 0 && nextPage < score.pages.length ? score.pages[nextPage].text : ""
  readonly property bool singingNow: active && playing && !!page
  readonly property bool highlight: !!page && page.first !== page.last
  readonly property real lineHeight: Math.ceil(metrics.height)
  readonly property int singingRows: Math.min(4, Math.max(2, Math.ceil(score.widest / (layoutWidth * 0.92))))
  readonly property int previewRows: score.widest > layoutWidth ? 2 : 1
  FontMetrics { id: previewMetrics; font.family: stage.fontFamily; font.pixelSize: stage.previewSize }
  readonly property int secondsUntilEntry: !page && nextPage >= 0 && nextPage < score.pages.length
    ? Math.ceil(score.pages[nextPage].time - lyricTime) : 0
  // Reserve space once per track, so wrapping a line never shifts the album or transport.
  implicitHeight: singingRows * lineHeight + previewRows * Math.ceil(previewMetrics.height) + Commons.Style.space(15)
  height: implicitHeight
  clip: true

  onTimedLinesChanged: syncClock()
  onActiveChanged: if (active) syncClock()

  property real smooth: 0
  property real sinceReport: 0
  property real previousReport: 0

  function syncClock() {
    smooth = position
    sinceReport = 0
    previousReport = position
  }

  function advanceClock(seconds) {
    if (!playing || !active || !words.length) return
    // Interpolate briefly between reports. A stalled backend must also stall the lyrics.
    const elapsed = Math.max(0, seconds)
    sinceReport = Math.min(reportInterval * 1.5 + 0.05, sinceReport + elapsed)
    const target = position + sinceReport
    const predicted = smooth + elapsed
    smooth = Math.max(smooth, Math.min(position + reportInterval * 1.5 + 0.05,
      predicted + (target - predicted) * (1 - Math.exp(-elapsed / 0.055))))
  }

  onPositionChanged: {
    sinceReport = 0
    if (!playing || !active || position < previousReport || position - smooth > 0.12) syncClock()
    previousReport = position
  }
  onPlayingChanged: {
    syncClock()
  }
  FrameAnimation {
    running: stage.active && stage.playing && stage.words.length > 0
    onTriggered: stage.advanceClock(frameTime)
  }

  readonly property real lyricTime: smooth + syncOffset
  readonly property int current: wordIndexAt(lyricTime)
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


  Rectangle {
    objectName: "lyricBackdrop"
    readonly property real horizontalPad: Commons.Style.space(12)
    readonly property real verticalPad: Commons.Style.space(5)
    // Measure the laid-out lines so the backdrop also fits wrapped lyrics.
    visible: !!stage.page || stage.preview.length > 0
    width: Math.min(stage.width, Math.ceil(Math.max(phrase.contentWidth, previewLabel.contentWidth))
                    + 2 * horizontalPad)
    x: stage.phraseCenter - width / 2
    y: Math.max(0, phrase.y - verticalPad)
    height: Math.min(stage.height, (previewLabel.text ? previewLabel.y + previewLabel.contentHeight
                                                      : phrase.y + phrase.height) + verticalPad) - y
    radius: Commons.Style.space(10)
    gradient: Gradient {
      GradientStop { position: 0; color: Commons.Util.alpha(Qt.tint(stage.background, Commons.Util.alpha(stage.accentAlt, 0.12)), 0.94) }
      GradientStop { position: 1; color: Commons.Util.alpha(stage.background, 0.94) }
    }
  }

  TextEdit {
    id: phrase
    objectName: "lyricPhrase"
    x: stage.phraseCenter - width / 2
    width: stage.phraseWidth
    y: Math.max(0, (stage.height - height
                    - (previewLabel.text ? previewLabel.implicitHeight + Commons.Style.space(2) : 0)) / 2)
    height: Math.min(stage.singingRows * stage.lineHeight, Math.max(stage.lineHeight, contentHeight))
    text: stage.page ? stage.page.text : stage.preview
    textFormat: TextEdit.PlainText
    readOnly: true
    activeFocusOnPress: false
    selectByMouse: false
    selectByKeyboard: false
    persistentSelection: true
    cursorVisible: false
    wrapMode: TextEdit.Wrap
    horizontalAlignment: TextEdit.AlignHCenter
    verticalAlignment: TextEdit.AlignVCenter
    font.family: stage.fontFamily
    font.weight: Font.DemiBold
    font.pixelSize: stage.typeSize
    color: stage.page ? stage.foreground : stage.accentAlt
    selectionColor: Qt.tint(stage.background, Commons.Util.alpha(stage.accentAlt, 0.46))
    selectedTextColor: stage.foreground
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    function markCue() {
      if (stage.highlight) select(stage.cue.from, stage.cue.to)
      else deselect()
    }
    onTextChanged: Qt.callLater(markCue)
    Connections {
      target: stage
      function onCueChanged() { phrase.markCue() }
      function onHighlightChanged() { phrase.markCue() }
    }
  }

  Text {
    id: previewLabel
    objectName: "nextLyricPhrase"
    x: stage.phraseCenter - width / 2
    anchors.top: phrase.bottom
    anchors.topMargin: Commons.Style.space(2)
    width: stage.phraseWidth
    text: stage.page ? stage.preview : !stage.preview ? ""
      : stage.secondsUntilEntry > 0 && stage.secondsUntilEntry <= 5 ? "♪  " + stage.secondsUntilEntry : "♪"
    textFormat: Text.PlainText
    font.family: stage.fontFamily
    font.pixelSize: stage.previewSize
    font.weight: Font.Medium
    color: Qt.tint(stage.foreground, Commons.Util.alpha(stage.accentAlt, 0.34))
    opacity: 0.91
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    maximumLineCount: stage.previewRows
    elide: Text.ElideRight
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
    color: Commons.Util.alpha(stage.background, 0.96)
    border.width: 1
    border.color: Commons.Util.alpha(stage.accentAlt, 0.32)
    opacity: !stage.touchLayout && (stageHover.hovered || nudgeHover.hovered || stage.nudgeFlash) && stage.words.length > 0 ? 1 : 0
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
            stage.nudgeRequested(-0.05)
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
            stage.nudgeRequested(0.05)
            stage.flashSyncNudge()
          }
        }
      }
    }
  }
}
