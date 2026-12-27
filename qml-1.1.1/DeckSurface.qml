import QtQuick
import qs.Commons
import qs.Ui

BorderSurface {
  id: root

  required property color baseColor
  required property color accent
  property bool themed: false
  property bool emphasized: false
  property bool litEdge: false
  property color secondaryAccent: accent
  property real materialOpacity: litEdge && !lightSurface ? 0.78 : 0.88
  readonly property bool lightSurface: baseColor.hslLightness > 0.55

  radius: Style.space(11)
  color: root.themed ? "transparent" : Util.alpha(root.baseColor, 0.83)
  borderSpec: Border.flat(Util.alpha(root.accent, root.emphasized ? 0.52 : root.litEdge ? 0.45 : 0.19), 1)

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: root.borderTop
    anchors.rightMargin: root.borderRight
    anchors.bottomMargin: root.borderBottom
    anchors.leftMargin: root.borderLeft
    visible: root.themed
    radius: Math.max(0, root.radius - root.borderTop)
    gradient: wash
  }

  Gradient {
    id: wash
    GradientStop { position: 0; color: Util.alpha(Qt.tint(root.baseColor, Util.alpha(root.accent, root.emphasized ? 0.21 : root.litEdge ? 0.18 : 0.12)), root.materialOpacity) }
    GradientStop { position: 0.40; color: Util.alpha(Qt.tint(root.baseColor, Util.alpha(root.accent, 0.028)), root.materialOpacity) }
    GradientStop { position: 1; color: Util.alpha(Qt.tint(Qt.darker(root.baseColor, root.lightSurface ? 1.025 : 1.22), Util.alpha(root.secondaryAccent, 0.05)), root.materialOpacity) }
  }

  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.leftMargin: root.radius
    anchors.rightMargin: root.radius
    anchors.topMargin: 1
    height: 1
    visible: root.litEdge
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: Util.alpha(root.accent, 0) }
      GradientStop { position: 0.21; color: Util.alpha(root.accent, 0.46) }
      GradientStop { position: 0.75; color: Util.alpha(root.secondaryAccent, 0.26) }
      GradientStop { position: 1; color: Util.alpha(root.secondaryAccent, 0) }
    }
  }
}
