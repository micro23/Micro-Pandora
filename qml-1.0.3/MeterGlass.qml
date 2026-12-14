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
  property bool beveled: false

  Canvas {
    id: face
    readonly property url material: Qt.resolvedUrl("meter-glass.png")
    readonly property color pigment: root.pigment
    readonly property color glint: {
      const v = Math.max(pigment.r, pigment.g, pigment.b)
      const k = Math.max(root.glint.r, root.glint.g, root.glint.b)
      if (!root.beveled || v < 0.01 || k <= v) return root.glint
      const chroma = (v - Math.min(pigment.r, pigment.g, pigment.b)) / v
      const f = 0.63 * Math.min(1, Math.max(0, (chroma - 0.10) / 0.32)) * Math.min(1, (k - v) / 0.22)
      return Qt.tint(root.glint, Qt.rgba(pigment.r * k / v, pigment.g * k / v, pigment.b * k / v, f))
    }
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
      if (root.beveled && !reflected) {
        ctx.globalCompositeOperation = "source-over"
        const edge = ctx.createLinearGradient(0, 0, width * 0.19, 0)
        edge.addColorStop(0, Qt.rgba(glint.r, glint.g, glint.b, 0.06))
        edge.addColorStop(0.46, Qt.rgba(glint.r, glint.g, glint.b, 0.47))
        edge.addColorStop(1, Qt.rgba(glint.r, glint.g, glint.b, 0))
        ctx.fillStyle = edge
        ctx.fillRect(0, 0, width * 0.19, height)
        const seam = ctx.createLinearGradient(width * 0.65, 0, width * 0.77, 0)
        seam.addColorStop(0, Qt.rgba(glint.r, glint.g, glint.b, 0))
        seam.addColorStop(0.5, Qt.rgba(glint.r, glint.g, glint.b, 0.21))
        seam.addColorStop(1, Qt.rgba(glint.r, glint.g, glint.b, 0))
        ctx.fillStyle = seam
        ctx.fillRect(width * 0.65, 0, width * 0.12, height)
        ctx.beginPath()
        ctx.moveTo(width * 0.06, height * 0.007)
        ctx.lineTo(width * 0.68, height * 0.007)
        ctx.lineTo(width * 0.94, height * 0.021)
        ctx.strokeStyle = Qt.rgba(glint.r, glint.g, glint.b, 0.70)
        ctx.lineWidth = 1.45
        ctx.stroke()
        ctx.globalCompositeOperation = "destination-in"
        ctx.beginPath()
        ctx.moveTo(0, height)
        ctx.lineTo(0, height * 0.013)
        ctx.quadraticCurveTo(0, 0, width * 0.105, 0)
        ctx.lineTo(width * 0.895, 0)
        ctx.quadraticCurveTo(width, 0, width, height * 0.013)
        ctx.lineTo(width, height)
        ctx.closePath()
        ctx.fillStyle = "white"
        ctx.fill()
      }
      mask(reflected ? 3 : 1)
      if (root.beveled && !reflected) {
        const body = ctx.createLinearGradient(0, 0, 0, height)
        body.addColorStop(0, "rgba(0,0,0,1)")
        body.addColorStop(0.50, "rgba(0,0,0,0.885)")
        body.addColorStop(1, "rgba(0,0,0,1)")
        ctx.fillStyle = body
        ctx.fillRect(0, 0, width, height)
      }
      ctx.globalCompositeOperation = "source-over"
    }
  }
}
