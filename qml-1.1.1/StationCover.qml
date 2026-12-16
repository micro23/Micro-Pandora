import QtQuick
import qs.Commons
import qs.Ui

Rectangle {
  id: root
  required property color tone
  property string thumbnail: ""
  radius: Style.space(6)
  color: Util.alpha(tone, 0.15)

  OpticalGlyph {
    visible: photo.status !== Image.Ready
    anchors.centerIn: parent
    width: parent.width * 0.56
    height: width
    text: "󰐹"
    color: root.tone
    fontFamily: Style.font.family
    fontSize: width
  }
  Image {
    id: photo
    anchors.fill: parent
    asynchronous: true
    sourceSize.width: 128
    sourceSize.height: 128
    fillMode: Image.PreserveAspectCrop
    clip: true
    source: root.visible && /^https:\/\/[a-z0-9.-]+\.(?:pandora\.com|p-cdn\.com|p-cdn\.us)\//i.test(root.thumbnail)
      ? root.thumbnail : ""
  }
}
