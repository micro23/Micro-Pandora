import QtQuick

// Keep results visible when a dialog closes or the preferences card scrolls away.
Rectangle {
  id: notice
  objectName: "updateNotice"
  required property var updater
  required property color surface
  required property color ink
  required property color accent
  readonly property string message: label.text
  anchors.horizontalCenter: parent.horizontalCenter
  anchors.top: parent.top
  anchors.topMargin: 18
  z: 1000
  width: Math.min(Math.max(0, parent.width - 32), 510, label.implicitWidth + 42)
  height: label.implicitHeight + 24
  radius: 14
  color: Qt.rgba(surface.r, surface.g, surface.b, 1)
  border.color: accent
  visible: lifetime.running
  Accessible.role: Accessible.AlertMessage
  Accessible.name: message

  Text {
    id: label
    anchors.centerIn: parent
    width: parent.width - 32
    color: notice.ink
    font.family: "Adwaita Sans"
    font.pixelSize: 16
    font.weight: Font.DemiBold
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
  }

  Timer { id: lifetime; interval: 4500 }

  function showMessage(result) {
    label.text = result
    lifetime.restart()
  }

  Connections {
    target: notice.updater
    ignoreUnknownSignals: true
    function onManualResult(result) { notice.showMessage(result) }
  }
}
