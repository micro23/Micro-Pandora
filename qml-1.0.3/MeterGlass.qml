pragma ComponentBehavior: Bound
import QtQuick

// The software scene graph scales a cached, palette-colored face as the signal
// changes. Retinting the small intensity map only happens on palette changes.
Item {
  id: root
  required property color pigment
  required property color glint
  property bool mirrored: false
  property bool reflected: false

  Canvas {
    id: face
    readonly property url material: Qt.resolvedUrl("meter-glass.png")
    readonly property color pigment: root.pigment
    readonly property color glint: root.glint
    readonly property bool reflected: root.reflected
    width: 48
    height: 120
    x: root.mirrored ? root.width : 0
    transform: Scale {
      xScale: (root.mirrored ? -1 : 1) * root.width / face.width
      yScale: root.height / face.height
    }
    smooth: true
    onPigmentChanged: requestPaint()
    onGlintChanged: requestPaint()
    onReflectedChanged: requestPaint()
    Component.onCompleted: loadImage(material)
    onImageLoaded: requestPaint()
    onPaint: {
      if (!isImageLoaded(material)) return
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      function mask(tile) {
        ctx.globalCompositeOperation = "destination-in"
        ctx.drawImage(material, tile * 48, 0, 48, 120, 0, 0, width, height)
      }
      // The first tile is the GPU's intensity data. The remaining three
      // hold alpha masks for the face, its glint and the reflected foot.
      if (!reflected) {
        ctx.fillStyle = glint
        ctx.fillRect(0, 0, width, height)
        mask(2)
        ctx.globalCompositeOperation = "destination-over"
      }
      ctx.fillStyle = pigment
      ctx.fillRect(0, 0, width, height)
      mask(reflected ? 3 : 1)
      ctx.globalCompositeOperation = "source-over"
    }
  }
}
