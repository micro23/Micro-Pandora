import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Api.js" as Api

Rectangle {
  id: root
  required property color tone
  property string thumbnail: ""
  property string cachedThumbnail: ""
  // A solid card can round the corners without a separate GPU render target
  // per image. On iPhone a masked layer could stay blank even at Image.Ready.
  property color cardSurface: "transparent"
  readonly property bool directPhoto: cardSurface.a === 1
  property var repairService: null
  property bool cachedFailed: false
  onCachedThumbnailChanged: cachedFailed = false
  // Keep an already displayed local texture warm even while the drawer is
  // hidden. Offscreen delegates that have never been shown stay unallocated.
  property bool openedOnce: false
  Component.onCompleted: if (visible) openedOnce = true
  onVisibleChanged: if (visible) openedOnce = true
  readonly property bool local: !cachedFailed && (broadcast && Api.packagedRadioMark(cachedThumbnail)
    || /^file:\/\/.*\/[a-f0-9]{64}\.station-image$/i.test(cachedThumbnail))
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
  property string broadcastBadge: ""
  readonly property bool broadcast: stationKey.startsWith("FM:")
  radius: Style.space(6)
  color: Util.alpha(tone, 0.15)

  OpticalGlyph {
    // Reuse one inexpensive glyph while the local cache or decoder is busy.
    // The station-specific sleeve takes over only for a genuine miss.
    visible: photo.status !== Image.Ready && (!root.stationKey
      || (!root.broadcast && (root.cachedThumbnail === "pending" || photo.status === Image.Loading)))
    anchors.centerIn: parent
    width: parent.width * 0.56
    height: width
    text: "󰐹"
    color: root.tone
    fontFamily: Style.font.family
    fontSize: width
  }
  Component {
    id: stationArt
    StationSleeve {
      stationKey: root.stationKey
      cornerRadius: root.radius
    }
  }
  Component {
    id: broadcastArt
    RadioCover {
      badge: root.broadcastBadge
      stationKey: root.stationKey
      baseColor: root.directPhoto ? root.cardSurface : Commons.Color.background
      foreground: Commons.Color.foreground
      accent: root.tone
      cornerRadius: root.radius
    }
  }
  Loader {
    anchors.fill: parent
    active: root.visible && !!root.stationKey && (root.broadcast ? photo.status !== Image.Ready
      : root.cachedThumbnail !== "pending" && ((!root.local && photo.status === Image.Null) || photo.status === Image.Error))
    sourceComponent: root.broadcast ? broadcastArt : stationArt
  }
  // Keep black and white lettering legible through transparent pixels.
  // Leave the space around a wide mark in the current theme.
  Rectangle {
    anchors.centerIn: parent
    visible: root.broadcast && photo.status === Image.Ready
    width: visible ? photo.paintedWidth : 0
    height: visible ? photo.paintedHeight : 0
    color: "#767a80"
  }
  Image {
    id: photo
    anchors.fill: parent
    asynchronous: true
    sourceSize.width: root.decodeSize
    sourceSize.height: root.decodeSize
    fillMode: root.broadcast ? Image.PreserveAspectFit : Image.PreserveAspectCrop
    clip: true
    cache: true
    onStatusChanged: if (status === Image.Error && String(source) === root.cachedThumbnail) {
      root.cachedFailed = true
      if (!root.broadcast && root.repairService?.nativeBackend && root.thumbnail && root.cachedThumbnail)
        root.repairService.nativeBackend.send("repair-station-art",
          {url: root.thumbnail, path: root.cachedThumbnail})
    }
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
