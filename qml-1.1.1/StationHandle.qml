import QtQuick
import QtQuick.Layouts

Item {
  id: grip
  required property var view
  required property int rowIndex
  required property color tone
  Layout.fillHeight: true
  Layout.preferredWidth: 32
  visible: view.reorderable && view.count > 1
  opacity: drag.active ? 1 : 0.75
  Accessible.name: "Reorder station"
  Accessible.role: Accessible.Grip
  Grid {
    anchors.centerIn: parent
    columns: 2
    spacing: 3
    Repeater {
      model: 6
      Rectangle { width: 3; height: 3; radius: 1.5; color: grip.tone }
    }
  }
  DragHandler {
    id: drag
    target: null
    xAxis.enabled: false
    cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    onActiveChanged: {
      if (active) grip.view.startMove(grip.rowIndex, grip.height)
      else grip.view.finishMove()
    }
    onActiveTranslationChanged: if (active) grip.view.moveTo(activeTranslation.y)
  }
}
