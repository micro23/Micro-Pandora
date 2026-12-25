import QtQuick
import qs.Commons
import "Api.js" as Api

Item {
  id: root

  required property real position
  required property real duration
  required property color foreground
  required property color muted
  required property color accent
  required property color accentAlt
  property bool inlineTimes: true
  // Reserve equal gutters so long tracks and larger caption fonts keep
  // both clocks clear of the knob, without drifting off the play axis.
  readonly property real clockInset: inlineTimes ? Math.max(Style.space(42),
    Math.max(elapsed.implicitWidth, total.implicitWidth) + Style.space(10)) : 0
  // These are the range properties read by Qt's accessibility bridge.
  readonly property real minimumValue: 0
  readonly property real maximumValue: 100
  readonly property real value: duration > 0 ? 100 * Api.clampUnit(position / duration) : 0

  implicitHeight: inlineTimes ? Style.space(17) : times.implicitHeight + Style.space(10)
  Accessible.role: Accessible.ProgressBar
  Accessible.name: "Track progress"
  Accessible.description: elapsed.text + " / " + total.text

  Rectangle {
    id: line
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: root.clockInset
    anchors.rightMargin: root.clockInset
    anchors.verticalCenter: root.inlineTimes ? parent.verticalCenter : undefined
    anchors.top: root.inlineTimes ? undefined : parent.top
    height: Style.space(4)
    radius: height / 2
    color: Util.alpha(root.foreground, 0.15)

    Rectangle {
      width: parent.width * root.value / root.maximumValue
      height: parent.height
      radius: height / 2
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: root.accentAlt }
        GradientStop { position: 0.66; color: Qt.tint(root.accentAlt, Util.alpha(root.accent, 0.64)) }
        GradientStop { position: 1; color: Qt.lighter(root.accent, 1.13) }
      }

      Behavior on width {
        enabled: root.visible && width > 0
        NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }

      Rectangle {
        x: Math.max(0, Math.min(line.width - width, parent.width - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(8)
        height: width
        radius: width / 2
        visible: root.duration > 0 && line.width >= width
        color: Qt.tint(root.accent, Util.alpha(root.foreground, 0.41))

        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 1.65
          height: width
          radius: width / 2
          color: Util.alpha(root.accent, 0.19)
          z: -1
        }
      }
    }
  }

  Item {
    id: times
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: root.inlineTimes ? undefined : line.bottom
    anchors.topMargin: Style.space(6)
    anchors.verticalCenter: root.inlineTimes ? parent.verticalCenter : undefined
    implicitHeight: elapsed.implicitHeight

    Text {
      id: elapsed
      anchors.left: parent.left
      textFormat: Text.PlainText
      text: Api.millisecondsToClock(root.position * 1000)
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: Math.max(Style.font.caption, Style.space(12))
    }

    Text {
      id: total
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: Api.millisecondsToClock(root.duration * 1000)
      color: root.muted
      font.family: Style.font.family
      font.pixelSize: Math.max(Style.font.caption, Style.space(12))
    }
  }
}
