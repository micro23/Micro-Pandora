import QtQuick
import qs.Commons
import qs.Ui

Button {
  id: root

  property bool currentStation: false
  property bool playingStation: false

  Accessible.role: Accessible.Button
  Accessible.selected: active
  Accessible.name: root.text
  Accessible.description: root.currentStation ? "Current station" : ""
  Accessible.onPressAction: if (root.enabled) root.clicked()

  leftAlign: true
  height: Style.space(41)
  fontSize: Style.font.title * 1.08
  radius: Style.space(8)
  horizontalPadding: Style.space(11)
  verticalPadding: Style.space(4)
  iconSize: Style.font.title * 1.05
  fontFamily: "Adwaita Sans"
  background: currentStation ? Util.alpha(accent, 0.30)
    : active ? Util.alpha(accent, 0.10) : "transparent"
  color: hot ? Util.alpha(accent, 0.20) : background
  borderSpec: Border.flat(Util.alpha(accent, currentStation ? 0.52 : active || bordered ? 0.18 : 0), 1)
  rightPadding: playingStation ? Style.space(24) : horizontalPadding

  Rectangle {
    anchors.left: parent.left
    anchors.leftMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(2)
    height: parent.height * 0.55
    radius: width / 2
    color: root.accent
    visible: root.currentStation
    opacity: root.playingStation ? 0.86 : 0.44

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(145); easing.type: Easing.OutCubic }
    }
  }

  PlaybackIndicator {
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    width: Style.space(12)
    height: width
    visible: root.playingStation
    playing: root.playingStation
    tone: root.accent
  }
}
