pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  required property var paletteTexture
  objectName: "nebulaVisualizer"

  required property var tones
  required property bool playing
  required property real centerHeight
  required property real protectedCenterX
  required property real protectedWidth
  required property real targetCenterX
  required property real phase
  required property real bass
  required property real mid
  required property real high
  required property vector4d lowerBands
  required property vector4d upperBands

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  ShaderEffect {
    objectName: "nebulaShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    // The cloud is diffuse. Bound noise evaluation cost on large or high-DPI stages.
    readonly property real noiseScale: Math.min(Screen.devicePixelRatio, 1280 / Math.max(1, width), 800 / Math.max(1, height))
    layer.enabled: visible && noiseScale < Screen.devicePixelRatio
    layer.textureSize: Qt.size(Math.max(1, Math.round(width * noiseScale)), Math.max(1, Math.round(height * noiseScale)))
    layer.smooth: true
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.targetCenterX)
    readonly property vector4d motion: Qt.vector4d(root.phase, root.bass, root.mid, root.high)
    readonly property real playing: root.playing ? 1 : 0
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    property var paletteStrip: root.paletteTexture
    fragmentShader: "nebula.frag.qsb"
  }

  // Software fallback: soft radial aurora glows
  Canvas {
    visible: root.software && root.visible && width > 0 && height > 0
    anchors.fill: parent
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    property vector3d drive: Qt.vector3d(root.bass, root.mid, root.high)
    property real phase: root.phase
    onPhaseChanged: if (visible) requestPaint()
    property bool playing: root.playing
    onPlayingChanged: if (visible) requestPaint()
    property var colors: root.tones
    onColorsChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!colors.length) return
      const count = Math.min(16, colors.length)
      for (let i = 0; i < count; i++) {
        const u = (i + 0.5) / count
        const cx = root.targetCenterX + (u - 0.5) * width * (0.72 + 0.13 * root.bass)
        const cy = height - root.centerHeight * (0.50 + 0.18 * Math.sin(u * 5 + phase * 0.22) + 0.22 * root.mid)
        const r = Math.max(40, width * 0.15)
        const grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, r)
        const tone = colors[Math.min(colors.length - 1, Math.floor(u * colors.length))]
        const strength = playing ? 0.20 : 0.06
        grad.addColorStop(0, Qt.rgba(tone.r, tone.g, tone.b, strength))
        grad.addColorStop(0.5, Qt.rgba(tone.r, tone.g, tone.b, strength * 0.38))
        grad.addColorStop(1, Qt.rgba(tone.r, tone.g, tone.b, 0))
        ctx.fillStyle = grad
        ctx.fillRect(cx - r, cy - r, 2 * r, 2 * r)
      }
      const left = width * 0.07, span = width * 0.86
      const fold = ctx.createLinearGradient(left, 0, left + span, 0)
      for (let i = 0; i < count; i++) {
        const u = i / Math.max(1, count - 1)
        const c = colors[Math.round(u * (colors.length - 1))]
        fold.addColorStop(u, Qt.rgba(c.r, c.g, c.b, Math.sin(Math.PI * u)))
      }
      ctx.beginPath()
      for (let i = 0; i <= 48; i++) {
        const u = i / 48
        const y = height - root.centerHeight * (0.30 + 0.26 * root.mid
                  + 0.13 * Math.sin(12 * u + phase * 0.35) + 0.07 * Math.sin(26 * u - phase * 0.23))
        if (i === 0) ctx.moveTo(left, y)
        else ctx.lineTo(left + span * u, y)
      }
      ctx.strokeStyle = fold
      ctx.lineJoin = "round"
      for (let layer = 3; layer >= 1; layer--) {
        ctx.lineWidth = Math.max(1.2, root.centerHeight * 0.009 * layer * layer)
        ctx.globalAlpha = (playing ? 0.34 : 0.10) / layer
        ctx.stroke()
      }
      ctx.globalAlpha = playing ? 0.26 : 0.08
      for (let i = 0; i < 44; i++) {
        const u = (i * 0.61803399 + 0.17) % 1
        const v = (i * 0.41421356 + 0.42) % 1
        const x = width * (0.06 + 0.88 * u)
        const y = height - root.centerHeight * (0.18 + 0.82 * v)
        const r = 1.1 + 0.45 * root.high
        ctx.fillStyle = colors[Math.floor(u * colors.length)]
        ctx.fillRect(x - 1, y - 0.6, 2, 1.2)
        ctx.fillRect(x - 0.6, y - r, 1.2, r * 2)
      }
    }
  }
}
