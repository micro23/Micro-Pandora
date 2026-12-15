import QtQuick
import QtQuick.Controls
import qs.Commons

Item {
  id: root
  property var bar
  property string text
  property string tooltipText
  property bool hasVisualContent
  property real slotSize
  property real opticalSize
  property real fontSize
  property bool active
  property color foreground
  property color activeColor
  property real fixedWidth: -1
  property real fixedHeight: -1
  readonly property real scaledHorizontalMargin: 4
  signal pressed(int button)
  signal wheelMoved(int delta)
  implicitWidth: fixedWidth >= 0 ? fixedWidth : slotSize
  implicitHeight: fixedHeight >= 0 ? fixedHeight : slotSize

  OpticalGlyph {
    anchors.centerIn: parent
    width: root.opticalSize
    height: width
    text: root.text
    color: root.active ? root.activeColor : root.foreground
    fontSize: root.fontSize
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    hoverEnabled: true
    onClicked: function(event) { root.pressed(event.button) }
    onWheel: function(event) { root.wheelMoved(event.angleDelta.y) }
  }
  ToolTip.visible: mouse.containsMouse && !!tooltipText
  ToolTip.text: tooltipText
}
