import QtQuick
import qs.Ui
import qs.Commons as Commons
import "Api.js" as Api

PanelSlider {
  id: root

  property real sourceValue: 0
  property bool sourcePending: false
  property real acknowledgeTolerance: 0.01
  property int minimumFeedbackMs: 300
  property int feedbackTimeoutMs: 8000
  property string contextKey: ""
  property bool liveCommit: false

  property real pendingValue: -1
  property double pendingStartedAt: 0
  property string pendingContextKey: ""
  readonly property bool awaitingFeedback: pendingValue >= minimum

  value: awaitingFeedback ? pendingValue : sourceValue

  Accessible.role: Accessible.Slider
  Accessible.description: Commons.I18n.formatNumber(Math.round(progress * 100)) + "%"
  Accessible.onIncreaseAction: if (enabled && !dragging && value < maximum) released(value + step)
  Accessible.onDecreaseAction: if (enabled && !dragging && value > minimum) released(value - step)

  signal committed(real value, bool live)

  function preview(value) {
    pendingValue = Math.max(minimum, Math.min(maximum, Number(value) || 0))
    if (!pendingContextKey) pendingContextKey = contextKey
  }

  function clearPreview() {
    feedbackTimer.stop()
    pendingValue = -1
    pendingStartedAt = 0
    pendingContextKey = ""
  }

  // A confirmed level must not mask a subsequent mute or keyboard adjustment
  // while the minimum feedback timer is still running.
  function acceptConfirmedValue() {
    if (!awaitingFeedback || dragging || sourcePending) return
    // Native audio reports whole percentages.
    if (Math.round(sourceValue * 100) === Math.round(pendingValue * 100)) clearPreview()
  }

  onSourceValueChanged: acceptConfirmedValue()
  onEnabledChanged: if (!enabled) clearPreview()

  onMoved: function(value) {
    preview(value)
    if (liveCommit && dragging) committed(pendingValue, true)
  }
  onReleased: function(value) {
    preview(value)
    pendingStartedAt = Date.now()
    pendingContextKey = contextKey
    feedbackTimer.restart()
    committed(pendingValue, false)
    acceptConfirmedValue()
  }
  onContextKeyChanged: {
    if (awaitingFeedback && pendingContextKey
        && contextKey !== pendingContextKey) clearPreview()
  }

  Timer {
    id: feedbackTimer
    interval: 50
    repeat: true
    onTriggered: {
      if (!root.awaitingFeedback) {
        stop()
        return
      }
      if (root.dragging) return
      var elapsed = Date.now() - root.pendingStartedAt
      if (Api.playbackSliderFeedbackComplete(root.sourceValue,
          root.pendingValue, root.sourcePending, elapsed,
          root.acknowledgeTolerance, root.minimumFeedbackMs,
          root.feedbackTimeoutMs))
        root.clearPreview()
    }
  }
}
