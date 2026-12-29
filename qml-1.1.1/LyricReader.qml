import QtQuick

ListView {
  id: reader
  required property real position
  required property bool playing
  required property bool live
  required property color ink
  required property color accent
  property bool following: true
  property real elapsed: 0
  property double anchor: Date.now()
  readonly property real clock: position + elapsed
  readonly property int phrase: {
    if (live || !model) return -1
    let lo = 0, hi = model.length
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      if (model[mid].time <= clock) lo = mid + 1
      else hi = mid
    }
    return lo - 1
  }
  clip: true
  spacing: 14
  // Keep the user's scroll independent of ListView's keyboard selection.
  currentIndex: -1
  function resetClock() {
    anchor = Date.now()
    elapsed = 0
  }
  function centerPhrase() {
    if (following && !moving && phrase >= 0) positionViewAtIndex(phrase, ListView.Center)
  }
  function resume() {
    cancelFlick()
    following = true
    centerPhrase()
  }
  onPositionChanged: resetClock()
  onPlayingChanged: resetClock()
  onVisibleChanged: resetClock()
  onModelChanged: {
    following = true
    resetClock()
    Qt.callLater(centerPhrase)
  }
  onPhraseChanged: Qt.callLater(centerPhrase)
  onHeightChanged: Qt.callLater(centerPhrase)
  onWidthChanged: Qt.callLater(centerPhrase)
  onMovementStarted: following = false
  onMovementEnded: centerPhrase()
  Keys.onSpacePressed: if (!live) resume()
  Timer {
    // Bridge one decoder interval only. Never extrapolate indefinitely on a stall.
    interval: 40
    repeat: true
    running: reader.visible && reader.playing && !reader.live && reader.count > 0
      && reader.elapsed < 0.25 && Qt.application.state === Qt.ApplicationActive
    onTriggered: reader.elapsed = Math.max(0, Math.min(0.25, (Date.now() - reader.anchor) / 1000))
  }
  delegate: Text {
    required property int index
    required property var modelData
    width: reader.width
    text: modelData.text
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: reader.phrase === index ? reader.accent : reader.ink
    // Keep metrics stable across short, rapid phrases and long wrapped verses.
    font.pointSize: 17
    font.weight: Font.Medium
    lineHeight: 1.15
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    Accessible.selected: reader.phrase === index
  }
}
