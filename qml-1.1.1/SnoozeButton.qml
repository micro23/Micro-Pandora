import QtQuick
import QtQuick.Shapes

TransportButton {
  id: root
  required property var player
  tooltipText: "Tired of this song"
  enabled: !!(player && player.canSnooze)
  onClicked: if (enabled) player.snooze()

  Shape {
    anchors.centerIn: parent
    width: 24
    height: 24
    scale: Math.min(root.controlSize * 0.66, root.glyphSize) / 24
    ShapePath {
      fillColor: root.foreground
      strokeColor: "transparent"
      PathSvg {
        path: "M 9 4 Q 9 2.5 10.5 3 L 16 5 V 8.5 L 11.5 7 V 17 "
            + "C 11.5 22 2 24 2 18.5 C 2 15.4 6 13.7 9 14.6 Z"
      }
    }
    ShapePath {
      fillColor: "transparent"
      strokeColor: root.hot ? root.accent : root.foreground
      strokeWidth: 1.8
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      PathSvg { path: "M 15 13 H 19 L 15 18 H 19 M 19 6 H 22 L 19 9.5 H 22" }
    }
  }
}
