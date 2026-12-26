import QtQuick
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
  // Keep an already displayed local texture warm even while the drawer is
  // hidden. Offscreen delegates that have never been shown stay unallocated.
  property bool openedOnce: false
  Component.onCompleted: if (visible) openedOnce = true
  onVisibleChanged: if (visible) openedOnce = true
  readonly property bool local: !cachedFailed && /^file:\/\/.*\/[a-f0-9]{64}\.station-image$/i.test(cachedThumbnail)
  Binding {
    // Library refreshes can change the signed URL and its local mapping in
    // the same turn. Resolve them together so an unchanged local image never
    // goes through an empty source or a transient network request.
    target: photo
    property: "source"
    delayed: true
    value: root.openedOnce && root.local ? root.cachedThumbnail
      : root.visible && !root.local && root.cachedThumbnail !== "pending"
        && /^https:\/\/[a-z0-9.-]+\.(?:pandora\.com|p-cdn\.com|p-cdn\.us)\//i.test(root.thumbnail)
      ? root.thumbnail : ""
  }
  property int decodeSize: 256
  property string stationKey: ""
  radius: Style.space(6)
  color: Util.alpha(tone, 0.15)

  OpticalGlyph {
    visible: !root.stationKey && photo.status !== Image.Ready
    anchors.centerIn: parent
    width: parent.width * 0.56
    height: width
    text: "󰐹"
    color: root.tone
    fontFamily: Style.font.family
    fontSize: width
  }
  Loader {
    anchors.fill: parent
    active: root.visible && !!root.stationKey && root.cachedThumbnail !== "pending"
      && ((!root.local && photo.status === Image.Null) || photo.status === Image.Error)
    sourceComponent: StationSleeve {
      stationKey: root.stationKey
      cornerRadius: root.radius
    }
  }
  Image {
    id: photo
    anchors.fill: parent
    asynchronous: true
    sourceSize.width: root.decodeSize
    sourceSize.height: root.decodeSize
    fillMode: Image.PreserveAspectCrop
    clip: true
    cache: true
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
