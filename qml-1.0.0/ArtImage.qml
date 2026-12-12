import QtQuick
import qs.Commons as Commons

// The playback helper validates artwork and saves a local image before QML loads it.
Image {
  id: root

  property string requestedSource: ""
  property bool active: !parent || parent.visible
  property bool fadeIn: false
  property bool hasLoadedCover: false
  readonly property bool hasArtwork: status === Image.Ready
    || (status === Image.Loading && hasLoadedCover)

  retainWhileLoading: true
  autoTransform: true

  onStatusChanged: {
    if (status === Image.Ready) {
      if (fadeIn && !hasLoadedCover && !Commons.Style.reduceMotion) entrance.restart()
      hasLoadedCover = true
    } else if (status !== Image.Loading) {
      if (fadeIn) {
        entrance.stop()
        opacity = 1
      }
      hasLoadedCover = false
    }
  }

  NumberAnimation on opacity {
    id: entrance
    running: false
    from: 0
    to: 1
    duration: Commons.Style.duration(180)
    easing.type: Easing.OutCubic
  }

  function isLocalFile(url) {
    return /^file:\/\/(?:localhost)?\//i.test(String(url || ""))
  }

  source: active && isLocalFile(requestedSource) ? requestedSource : ""
}
