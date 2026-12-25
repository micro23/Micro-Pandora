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
  property bool darkSky: false
  readonly property real previewSize: Math.round(typeSize * (touchLayout ? .83 : .78))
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

  readonly property real sidePad: touchLayout ? 8 : Commons.Style.space(14)
  readonly property real phraseWidth: Math.max(1, Math.min(width - 2 * sidePad, Commons.Style.space(1100)))
  readonly property real phraseCenter: Math.max(sidePad + phraseWidth / 2,
    Math.min(width - sidePad - phraseWidth / 2, targetCenterX))
  readonly property real typeSize: touchLayout ? (width < 340 ? 17 : width < 400 ? 19 : 21)
    : Math.round(Commons.Style.space(1) * Math.max(21, Math.min(34, 17 + phraseWidth / Commons.Style.space(62))))
  FontMetrics { id: metrics; font.family: stage.fontFamily; font.pixelSize: stage.typeSize; font.weight: stage.darkSky ? Font.Medium : Font.DemiBold }
  FontMetrics { id: previewMetrics; font.family: stage.fontFamily; font.pixelSize: stage.previewSize; font.weight: stage.darkSky ? Font.Normal : Font.Medium }
  readonly property int layoutWidth: Math.max(64, Math.floor((phraseWidth - 4) / 8) * 8)
  readonly property var score: {
    // advanceWidth() alone doesn't tell the binding when the underlying fonts
    // change. Observe both fonts, including a size change in the same width bucket.
    const ready = metrics.font.pixelSize > 0 && previewMetrics.font.pixelSize > 0
    return Phrases.build(ready ? timedLines : [], trackDuration, layoutWidth,
      text => metrics.advanceWidth(text), text => previewMetrics.advanceWidth(text))
  }
  readonly property var words: score.words
  readonly property var cue: current >= 0 ? words[current] : null
  readonly property int pageIndex: Phrases.indexAt(score.pages, lyricTime)
  readonly property var page: pageIndex >= 0 && lyricTime < score.pages[pageIndex].end ? score.pages[pageIndex] : null
  readonly property var upcoming: score.pages[pageIndex + 1] || null
  readonly property string preview: upcoming ? upcoming.text : ""
  readonly property bool singingNow: active && playing && !!page
  readonly property int secondsUntilEntry: upcoming ? Math.ceil(upcoming.time - lyricTime) : 0
  readonly property bool showNext: !!upcoming && (!!page || secondsUntilEntry <= 5)
  readonly property real lineHeight: Math.ceil(metrics.height)
  readonly property int singingRows: score.rows
  readonly property int previewRows: score.previewRows
  readonly property real rowGap: touchLayout ? 3 : Commons.Style.space(darkSky ? 2 : 4)
  // Use the actual row counts for this recording. Changing a cue must never
  // move the album, transport or visualizer.
  implicitHeight: singingRows * lineHeight + previewRows * Math.ceil(previewMetrics.height) + rowGap + 12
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
  function wordIndexAt(target) { return Phrases.indexAt(words, target) }

  Rectangle {
    objectName: "lyricBackdrop"
    opacity: stage.darkSky ? 0.16 : 1
    readonly property real horizontalPad: stage.touchLayout ? 9 : Commons.Style.space(10)
    readonly property real verticalPad: stage.touchLayout ? 4 : Commons.Style.space(5)
    // Measure the laid-out lines so the backdrop also fits wrapped lyrics.
    visible: !!stage.page || stage.showNext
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

  Text {
    id: phrase
    objectName: "lyricPhrase"
    x: stage.phraseCenter - width / 2
    width: stage.phraseWidth
    y: Math.max(0, (stage.height - implicitHeight
                    - (previewLabel.text ? previewLabel.implicitHeight + stage.rowGap : 0)) / 2)
    text: stage.page ? stage.page.display : stage.showNext ? stage.upcoming.display : ""
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    style: stage.darkSky ? Text.Raised : Text.Normal
    styleColor: "#aa000000"
    font: metrics.font
    color: stage.foreground
    Accessible.role: Accessible.StaticText
    Accessible.name: text
  }

  Text {
    id: previewLabel
    objectName: "nextLyricPhrase"
    x: stage.phraseCenter - width / 2
    anchors.top: phrase.bottom
    anchors.topMargin: stage.rowGap
    width: stage.phraseWidth
    text: !stage.showNext ? "" : stage.page ? stage.upcoming.preview : "♪  " + stage.secondsUntilEntry
    textFormat: Text.PlainText
    style: stage.darkSky ? Text.Raised : Text.Normal
    styleColor: "#aa000000"
    font: previewMetrics.font
    color: Qt.tint(stage.foreground, Commons.Util.alpha(stage.accentAlt, 0.26))
    opacity: 0.88
    horizontalAlignment: Text.AlignHCenter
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
