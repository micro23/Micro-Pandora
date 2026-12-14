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
  required property real flash
  required property real bass
  required property real mid
  required property real high
  required property real midAccent
  required property real highAccent
  required property vector4d lowerBands
  required property vector4d upperBands
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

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
    readonly property vector4d motion: Qt.vector4d(root.phase, root.flash, root.bass, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.mid, root.high, root.midAccent, root.highAccent)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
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
    property var colors: root.tones
    onColorsChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const energies = [root.bass, root.mid, root.high]
      const count = Math.min(16, colors.length)
      for (let i = 0; i < count; i++) {
        const u = (i + 0.5) / count
        const energy = energies[Math.min(2, Math.floor(u * 3))]
        const cx = root.targetCenterX + (u - 0.5) * width * 0.78
        const cy = height - root.centerHeight * (0.46 + 0.18 * Math.sin(u * 5 + phase * 0.35) + energy * 0.15)
        const r = Math.max(40, width * (0.12 + energy * 0.07))
        const grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, r)
        const tone = colors[Math.min(colors.length - 1, Math.floor(u * colors.length))]
        const strength = root.playing ? 0.10 + energy * 0.22 : 0.05
        grad.addColorStop(0, Qt.rgba(tone.r, tone.g, tone.b, strength))
        grad.addColorStop(0.5, Qt.rgba(tone.r, tone.g, tone.b, strength * 0.38))
        grad.addColorStop(1, Qt.rgba(tone.r, tone.g, tone.b, 0))
        ctx.fillStyle = grad
        ctx.fillRect(cx - r, cy - r, 2 * r, 2 * r)
      }
    }
  }
}
