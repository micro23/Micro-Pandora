pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api

Item {
  id: root
  objectName: "reactorVisualizer"
  required property var paletteTexture
  required property var tones
  required property var litTones
  required property AudioEnvelope envelope
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property vector4d drive: Qt.vector4d(envelope.bass, envelope.mid, envelope.high, envelope.phase)
  readonly property vector2d kick: Qt.vector2d(envelope.pulseAge, envelope.pulseStrength)

  ShaderEffect {
    anchors.fill: parent
    objectName: "reactorShader"
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d drive: root.drive
    readonly property vector2d kick: root.kick
    readonly property vector4d lowerBands: root.envelope.lowerBands
    readonly property vector4d upperBands: root.envelope.upperBands
    property var paletteStrip: root.paletteTexture
    fragmentShader: "reactor.frag.qsb"
  }

  Canvas {
    anchors.fill: parent
    visible: root.software && root.visible
    property vector4d drive: root.drive
    property vector2d kick: root.kick
    property vector4d lower: root.envelope.lowerBands
    property vector4d upper: root.envelope.upperBands
    property var colors: root.tones
    property var edges: root.litTones
    onVisibleChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()
    onKickChanged: if (visible) requestPaint()
    onLowerChanged: if (visible) requestPaint()
    onUpperChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onEdgesChanged: if (visible) requestPaint()

    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || !colors.length || !edges.length || width < 1 || height < 1) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const left = width * 0.025, span = width * 0.95
      const phase = drive.w
      const bands = [lower.x, lower.y, lower.z, lower.w, upper.x, upper.y, upper.z, upper.w]
      const shape = []
      const steps = Math.max(64, Math.min(192, Math.ceil(span/4)))
      for (let i = 0; i <= steps; i++) {
        const x = 2*i/steps - 1
        const taper = Math.sqrt(Math.max(0, 1 - x*x))
        const site = 4.35*x + 0.22*Math.sin(5.1*x + phase*0.35) + 0.085*Math.sin(12*x - phase*0.48)
        const index = Math.floor(site + 0.5), d = 2*Math.abs(site - index)
        const peak = Math.pow(1 - d*d, 3)/(1 + 5*d*d)
        const level = bands[Math.max(0, Math.min(7, index + 4))]
        const crest = index === 0 ? 0.18 + 0.42*drive.x : 0.09 + 0.32*level + 0.10*drive.y
        const wave = (Math.abs(x) - kick.x*1.22)/0.15
        const swell = Math.exp(-wave*wave)*kick.y*(1 - kick.x)
        shape.push({
          x: left + span*i/steps, seam: height*(0.69 + taper*0.036*Math.sin(x*7.4 - phase*0.48)),
          top: height*taper*(0.092 + 0.032*Math.cos(6*x - phase*0.39) + crest*peak + 0.12*swell),
          keel: height*taper*(0.080 + 0.014*Math.cos(8*x + phase*0.24) + 0.035*drive.x)
        })
      }
      const body = Api.paletteBrush(ctx, colors, left, span)
      const polish = Api.paletteBrush(ctx, edges, left, span)
      // Wrap the reflected light around the same surface profile as the GPU.
      function contour(i, v) {
        const s = shape[i]
        const u = i/steps
        const bend = 0.10*Math.sin(9*u + phase*0.22) + drive.z*0.028*Math.sin(78*u + phase)
        const at = v + bend*(1 - v*v)
        return s.seam - at*(at > 0 ? s.top : s.keel)
      }
      function ribbon(top, bottom, brush, opacity) {
        ctx.beginPath()
        for (let i = 0; i <= steps; i++) {
          if (i === 0) ctx.moveTo(shape[i].x, contour(i, top))
          else ctx.lineTo(shape[i].x, contour(i, top))
        }
        for (let i = steps; i >= 0; i--) ctx.lineTo(shape[i].x, contour(i, bottom))
        ctx.closePath()
        ctx.fillStyle = brush
        ctx.globalAlpha = opacity
        ctx.fill()
      }
      ribbon(1, -1, body, 0.83)
      ribbon(0.96, 0.43, polish, 0.47)
      ribbon(0.84, 0.68, polish, 0.82)
      ribbon(0.35, -0.35, Qt.rgba(0, 0, 0, 1), 0.45)
      ribbon(-0.38, -0.49, polish, 0.88)
      ribbon(-0.92, -1, polish, 0.55)
    }
  }
}
