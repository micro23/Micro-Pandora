pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api

Item {
  id: root
  required property var paletteTexture
  objectName: "nebulaVisualizer"

  required property var swatches
  required property var tones
  // The light and shadow of a passing front come from this cover, including
  // neutral artwork for which a change of hue alone carries little contrast.
  readonly property var lightRange: {
    let low = 2, high = -1, shadow = "transparent", glint = "transparent"
    for (const entry of swatches) {
      const c = Qt.color(entry.color)
      const value = Api.luma(c)
      if (value < low) { low = value; shadow = c }
      if (value > high) { high = value; glint = c }
    }
    return {shadow, glint}
  }
  required property bool playing
  required property real centerHeight
  required property real protectedCenterX
  required property real protectedWidth
  required property real targetCenterX
  required property real phase
  required property vector4d wave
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
    readonly property vector4d wave: root.wave
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    readonly property color shadowTone: root.lightRange.shadow
    readonly property color glintTone: root.lightRange.glint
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
    property vector4d wave: root.wave
    property vector2d onsets: Qt.vector2d(root.midAccent, root.highAccent)
    onWaveChanged: if (visible) requestPaint()
    onOnsetsChanged: if (visible) requestPaint()
    property var lightRange: root.lightRange
    onLightRangeChanged: if (visible) requestPaint()
    property var colors: root.tones
    onColorsChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!colors.length) return
      function kick(distance, age, strength) {
        const delta = (distance - 1.38 * age) / (0.065 + 0.065 * age)
        return Math.exp(-delta * delta) * Math.sqrt(strength) * (1 - age)
      }
      const energies = [root.bass, root.mid, root.high]
      const count = Math.min(16, colors.length)
      for (let i = 0; i < count; i++) {
        const u = (i + 0.5) / count
        const energy = energies[Math.min(2, Math.floor(u * 3))]
        const cx = root.targetCenterX + (u - 0.5) * width * 0.78
        const distance = Math.abs(cx - root.targetCenterX) / Math.max(120, Math.min(width * 0.55, height * 0.95))
        const hit = Math.max(kick(distance, wave.x, wave.y), 0.70 * kick(distance, wave.z, wave.w))
        const cy = height - root.centerHeight * (0.46 + 0.18 * Math.sin(u * 5 + phase * 0.35)
          + energy * 0.15 + root.mid * 0.27 + onsets.x * 0.18 + hit * 0.14)
        const r = Math.max(40, width * (0.12 + energy * 0.07))
        const grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, r)
        const tone = colors[Math.min(colors.length - 1, Math.floor(u * colors.length))]
        const glint = lightRange.glint
        const lit = Qt.tint(tone, Qt.rgba(glint.r, glint.g, glint.b, hit * 0.78))
        const strength = root.playing ? 0.10 + energy * 0.22 + 0.51 * hit : 0.05
        grad.addColorStop(0, Qt.rgba(lit.r, lit.g, lit.b, Math.min(1, strength)))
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
        const y = height - root.centerHeight * (0.30 + 0.42 * root.mid + 0.21 * onsets.x
                  + 0.13 * Math.sin(12 * u + phase * 0.35) + 0.07 * Math.sin(26 * u - phase * 0.23))
        if (i === 0) ctx.moveTo(left, y)
        else ctx.lineTo(left + span * u, y)
      }
      ctx.save()
      ctx.translate(0, Math.max(2, root.centerHeight * 0.024))
      ctx.strokeStyle = lightRange.shadow
      ctx.lineWidth = Math.max(4, root.centerHeight * 0.035)
      ctx.globalAlpha = root.playing ? 0.14 * root.mid : 0
      ctx.stroke()
      ctx.restore()
      ctx.strokeStyle = fold
      ctx.lineJoin = "round"
      for (let layer = 3; layer >= 1; layer--) {
        ctx.lineWidth = Math.max(1.2, root.centerHeight * 0.009 * layer * layer)
        ctx.globalAlpha = (0.10 + root.mid * 0.58 + onsets.x * 0.20) / layer
        ctx.stroke()
      }
      // Fixed star positions make a treble onset readable against the drifting fog.
      const attack = 1 - Math.exp(-5 * onsets.y)
      ctx.globalAlpha = root.playing ? Math.min(1, 0.035 + 0.22 * root.high + 1.3 * attack) : 0
      for (let i = 0; i < 44; i++) {
        const u = (i * 0.61803399 + 0.17) % 1
        const v = (i * 0.41421356 + 0.42) % 1
        const x = width * (0.06 + 0.88 * u)
        const y = height - root.centerHeight * (0.18 + 0.82 * v)
        const r = 0.9 + 2.1 * attack
        ctx.fillStyle = i % 3 === 0 ? lightRange.glint : colors[Math.floor(u * colors.length)]
        ctx.fillRect(x - r, y - 0.6, r * 2, 1.2)
        ctx.fillRect(x - 0.6, y - r, 1.2, r * 2)
      }
    }
  }
}
