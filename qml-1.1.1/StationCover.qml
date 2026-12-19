import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Ui

Rectangle {
  id: root
  required property color tone
  property string thumbnail: ""
  property string cachedThumbnail: ""
  // A solid card can round the corners without a separate GPU render target
  // per image. On iPhone a masked layer could stay blank even at Image.Ready.
  property color cardSurface: "transparent"
  readonly property bool directPhoto: cardSurface.a === 1
  property bool cachedFailed: false
  onCachedThumbnailChanged: cachedFailed = false
  property int decodeSize: 256
  property string monogram: ""
  radius: Style.space(6)
  color: Util.alpha(tone, 0.15)

  OpticalGlyph {
    visible: !root.monogram && photo.status !== Image.Ready
    anchors.centerIn: parent
    width: parent.width * 0.56
    height: width
    text: "󰐹"
    color: root.tone
    fontFamily: Style.font.family
    fontSize: width
  }
  Text {
    textFormat: Text.PlainText
    anchors.centerIn: parent
    visible: !!root.monogram && photo.status !== Image.Ready
    text: root.monogram
    color: root.tone
    font.pixelSize: Math.round(Math.min(root.width, root.height) * 0.46)
    font.bold: true
  }
  Rectangle {
    id: mask
    anchors.fill: parent
    visible: false
    radius: root.radius
    layer.enabled: photo.layer.enabled
  }
  Image {
    id: photo
    anchors.fill: parent
    asynchronous: true
    sourceSize.width: root.decodeSize
    sourceSize.height: root.decodeSize
    layer.enabled: !root.directPhoto && root.decodeSize > 256 && GraphicsInfo.api !== GraphicsInfo.Software
    layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; autoPaddingEnabled: false }
    fillMode: Image.PreserveAspectCrop
    clip: true
    source: !root.visible ? "" :
      !root.cachedFailed && /^file:\/\/.*\/[a-f0-9]{64}\.station-image$/i.test(root.cachedThumbnail)
      ? root.cachedThumbnail :
      /^https:\/\/[a-z0-9.-]+\.(?:pandora\.com|p-cdn\.com|p-cdn\.us)\//i.test(root.thumbnail)
      ? root.thumbnail : ""
    onStatusChanged: if (status === Image.Error && String(source) === root.cachedThumbnail)
      root.cachedFailed = true
  }
  // Only the inside edge of this border overlaps the photo. Its center is
  // clear, so the original Image draws directly into the scrolling grid.
  Item {
    anchors.fill: parent
    clip: true
    visible: root.directPhoto && root.radius > 0
    Rectangle {
      anchors.fill: parent
      anchors.margins: -border.width
      radius: root.radius + border.width
      color: "transparent"
      border.color: root.cardSurface
      border.width: Math.ceil(root.radius)
      antialiasing: true
    }
  }
}
