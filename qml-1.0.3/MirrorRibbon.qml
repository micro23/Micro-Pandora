pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api
import qs.Commons as Commons

Item {
  id: root
  required property var paletteTexture

  required property var levels
  required property var peakLevels
  required property var tones
  required property bool playing
  required property real centerHeight
  required property var heightLimit
  property bool lyricsBelow: false
  property real protectedCenterX: width / 2
  property real protectedWidth: 0
  property real targetCenterX: width / 2
  property real phase: 0
  property real flash: 0
  property real bass: 0
  property real mid: 0
  property real high: 0
  property real midAccent: 0
  property real highAccent: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0
  property vector4d bands0: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands1: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands2: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands3: Qt.vector4d(0, 0, 0, 0)

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property real axis: height - (lyricsBelow ? Math.min(14, height * 0.08) : centerHeight * 0.44)
  readonly property int segments: Math.min(24, Math.ceil(levels.length / 2))
  ShaderEffect {
    objectName: "mirrorShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.axis)
    readonly property vector4d motion: Qt.vector4d(root.targetCenterX, root.phase,
      root.flash, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.bass, root.mid, root.high, root.midAccent)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength, root.highAccent, 0)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d b0: root.bands0
    readonly property vector4d b1: root.bands1
    readonly property vector4d b2: root.bands2
    readonly property vector4d b3: root.bands3
    property var paletteStrip: root.paletteTexture
    fragmentShader: "mirror.frag.qsb"
  }

  // Software fallback
  readonly property var limits: {
    if (!software || !visible) return []
    const result = []
    for (let i = 0; i < segments; i++) {
      const x = (i + 1) * width / (segments + 1)
      result.push(playing ? Math.min(axis * 0.73, heightLimit(x, 0) * 0.66) : centerHeight * 0.22)
    }
    return result
  }
  readonly property var curves: {
    if (!software || !visible) return { main: [], peak: [] }
    const main = []
    const peak = []
    for (let i = 0; i < segments; i++) {
      const from = Math.floor(i * levels.length / segments)
      const to = Math.floor((i + 1) * levels.length / segments)
      let average = 0
      let maximum = 0
      let crest = 0
      for (let bin = from; bin < to; bin++) {
        const level = levels[bin] || 0
        average += level
        maximum = Math.max(maximum, level)
        crest = Math.max(crest, peakLevels[bin] || level)
      }
      const energy = average / Math.max(1, to - from) * 0.48 + maximum * 0.52
      main.push(2 + energy * limits[i])
      if (peakLevels.length) peak.push(2 + (energy + crest) * 0.5 * limits[i])
    }
    return { main: main, peak: peak }
  }

  Canvas {
    anchors.fill: parent
    visible: root.software && root.visible
    property var curves: root.curves
    property var colors: root.tones
    onCurvesChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const brush = Api.paletteBrush(ctx, colors, 0, width)
      ctx.fillStyle = brush
      ctx.strokeStyle = brush
      const axis = root.axis
      function ribbon(values, scale, intensity, filled, lineWidth) {
        if (!values.length) return
        const dx = width / (values.length + 1)
        ctx.beginPath()
        ctx.moveTo(0, axis)
        for (let i = 0; i < values.length; i++) {
          const next = values[i + 1] || 0
          ctx.quadraticCurveTo((i + 1) * dx, axis - scale * values[i],
            (i + 1.5) * dx, axis - scale * (values[i] + next) / 2)
        }
        ctx.lineTo(width, axis)
        ctx.lineWidth = lineWidth
        ctx.globalAlpha = intensity
        ctx.stroke()
        if (filled) {
          ctx.globalAlpha = intensity * 0.24
          ctx.fill()
        }
      }
      ribbon(curves.main, -0.33, 0.43, true, 1.3)
      ribbon(curves.peak, 1, 0.23, false, 1.3)
      ribbon(curves.main, 1, root.playing ? 0.86 : 0.33, true, 2.25)
      ribbon(curves.main, 0.71, 0.33, false, 1.3)
      ribbon(curves.main, 0.39, 0.22, false, 1.3)
      ctx.globalAlpha = 0.5
      ctx.fillRect(0, axis, width, 1)
    }
  }
}
