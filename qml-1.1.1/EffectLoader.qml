import QtQuick

// Keep the final frame during a switch. Hidden, paused and reduced-motion
// scenes release immediately, even if a fade was interrupted.
Loader {
  required property bool selected
  required property int fadeMs
  anchors.fill: parent
  active: visible && (selected || (fadeMs > 0 && opacity > 0))
  opacity: selected ? 1 : 0
  Behavior on opacity {
    enabled: visible && fadeMs > 0
    NumberAnimation { duration: fadeMs; easing.type: Easing.OutCubic }
  }
}
