pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api
import qs.Commons as Commons

Item {
  id: root
  required property var paletteTexture
  objectName: "reactorVisualizer"

  required property var tones
  required property AudioEnvelope envelope
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  ShaderEffect {
    objectName: "reactorShader"
    anchors.fill: parent
    visible: !root.software
    readonly property vector4d drive: Qt.vector4d(root.envelope.bass, root.envelope.mid, root.envelope.high, root.envelope.phase)
    readonly property vector2d accents: Qt.vector2d(root.envelope.midAccent, root.envelope.highAccent)
    readonly property vector2d pulse: Qt.vector2d(root.envelope.pulseAge, root.envelope.pulseStrength)
    readonly property vector4d lowerBands: root.envelope.lowerBands
    readonly property vector4d upperBands: root.envelope.upperBands
    readonly property vector4d lyric: Qt.vector4d(root.envelope.lyricPulse, root.envelope.lyricPresence, root.envelope.vocal, 0)
    property var paletteStrip: root.paletteTexture
    fragmentShader: "reactor.frag.qsb"
  }

  Canvas {
    anchors.fill: parent
    visible: root.software && root.visible
    property var colors: root.tones
    property vector4d drive: Qt.vector4d(root.envelope.bass, root.envelope.mid,
      root.envelope.high, root.envelope.highAccent)
    onDriveChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      ctx.translate(0, height / 2)
      ctx.scale(width / 200, height / 100 * (0.55 + drive.x * 0.23 + drive.y * 0.40))
      ctx.strokeStyle = Api.paletteBrush(ctx, colors, 3, 194)
      ctx.lineWidth = 1.2
      for (const side of [-1, 1]) {
        ctx.beginPath()
        ctx.moveTo(3, side)
        ctx.bezierCurveTo(43, side, 43, -37 * side, 74, -16 * side)
        ctx.bezierCurveTo(89, -5 * side, 89, 3 * side, 100, 0)
        ctx.bezierCurveTo(111, -3 * side, 107, -8 * side, 126, 16 * side)
        ctx.bezierCurveTo(145, 40 * side, 158, side, 197, side)
        ctx.globalAlpha = side > 0 ? 0.48 + drive.y * 0.48 : 0.30 + drive.z * 0.44 + drive.w * 0.25
        ctx.stroke()
      }
      ctx.globalAlpha = 0.35 + drive.x * 0.60
      ctx.beginPath()
      ctx.moveTo(90, 0)
      ctx.lineTo(100, -22)
      ctx.lineTo(110, 0)
      ctx.lineTo(100, 22)
      ctx.closePath()
      ctx.stroke()
    }
  }
}
