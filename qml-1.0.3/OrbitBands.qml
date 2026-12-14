pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  required property var paletteTexture
  required property AudioEnvelope envelope
  required property var levels
  required property var litTones
  required property var tones
  property real originX: width / 2
  readonly property real span: 2 * Math.max(0, Math.min(originX, width - originX))
  readonly property real fieldWidth: Math.min(span, height * 4.7)
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  ShaderEffect {
    objectName: "orbitShader"
    x: root.originX - width / 2
    width: root.fieldWidth
    height: root.height
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d motion: Qt.vector4d(root.envelope.bass, root.envelope.mid,
      root.envelope.high, root.envelope.phase)
    readonly property vector4d attacks: Qt.vector4d(root.envelope.flash, root.envelope.midAccent,
      root.envelope.highAccent, root.envelope.lyricPulse)
    readonly property vector2d pulse: Qt.vector2d(root.envelope.pulseAge, root.envelope.pulseStrength)
    readonly property vector4d b0: root.envelope.bands0
    readonly property vector4d b1: root.envelope.bands1
    readonly property vector4d b2: root.envelope.bands2
    readonly property vector4d b3: root.envelope.bands3
    property var paletteStrip: root.paletteTexture
    fragmentShader: "orbit.frag.qsb"
  }

  // Paint back-to-front on Qt's software scene graph, which has no fragment shaders.
  Canvas {
    id: disc
    x: root.originX - width / 2
    width: root.fieldWidth
    height: root.height
    visible: root.software && root.visible
    onVisibleChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    Connections {
      target: root
      function onLevelsChanged() { if (disc.visible) disc.requestPaint() }
      function onLitTonesChanged() { if (disc.visible) disc.requestPaint() }
      function onTonesChanged() { if (disc.visible) disc.requestPaint() }
    }
    Connections {
      target: root.envelope
      function onPhaseChanged() { if (disc.visible) disc.requestPaint() }
    }
    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || !root.tones.length || width < 1 || height < 1) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const scale = Math.min(height, width / 3.8)
      const e = root.envelope
      const radius = scale * (0.27 + 0.09 * e.bass + 0.025 * e.flash)
      ctx.save()
      ctx.translate(width / 2, height * 0.51)
      ctx.rotate(-0.105)
      const moonAngle = e.phase * 0.88 + 0.70
      function tone(t, lit = false) {
        const colors = lit ? root.litTones : root.tones
        return colors[Math.round(Math.max(0, Math.min(1, t)) * (colors.length - 1))]
      }
      function moonPoint(angle) {
        const x = scale * 1.42 * Math.cos(angle)
        return {x, y: scale * 0.22 * Math.sin(angle) - x * 0.10}
      }
      function moonLayer(front) {
        for (let i = 24; i > 0; i--) {
          const angle = moonAngle - i * 1.5 / 24
          if ((Math.sin(angle) >= 0) !== front) continue
          const start = moonPoint(angle)
          const end = moonPoint(angle + 1.5 / 24)
          ctx.globalAlpha = (1 - i / 25) * (0.44 + 0.42 * e.high)
          ctx.strokeStyle = tone(0.5 + 0.46 * Math.cos(angle), true)
          ctx.lineWidth = Math.max(1, scale * 0.022 * (1 - i / 25))
          ctx.beginPath()
          ctx.moveTo(start.x, start.y)
          ctx.lineTo(end.x, end.y)
          ctx.stroke()
        }
        const depth = Math.sin(moonAngle)
        if ((depth >= 0) !== front) return
        const point = moonPoint(moonAngle)
        const r = scale * (0.060 + 0.016 * depth + 0.015 * e.bass)
        const tint = tone(0.5 + 0.44 * Math.cos(moonAngle), true)
        const moon = ctx.createRadialGradient(point.x - r * 0.42, point.y - r * 0.44, 0, point.x, point.y, r)
        moon.addColorStop(0, tint)
        moon.addColorStop(0.70, Qt.darker(tint, 1.55))
        moon.addColorStop(1, Qt.darker(tint, 3.6))
        ctx.globalAlpha = 1
        ctx.fillStyle = moon
        ctx.beginPath()
        ctx.arc(point.x, point.y, r, 0, Math.PI * 2)
        ctx.fill()
      }
      function arcLayer(front) {
        const n = Math.max(1, root.levels.length)
        for (let i = 0; i < n; ++i) {
          const angle = (front ? 0 : Math.PI) + (i + 0.5) * Math.PI / n
          const u = front ? i : n - i - 1
          const v = root.levels[u] || 0
          const reach = scale * (1.12 + e.mid * 0.14 + 0.47 * v)
          const flatten = 0.16 + e.mid * 0.05
          const beltU = 0.5 + 0.5 * Math.cos(angle)
          const tint = tone(beltU)
          ctx.strokeStyle = tint
          ctx.lineWidth = Math.max(1.3, scale * 0.017)
          ctx.globalAlpha = (front ? 0.60 : 0.34) + 0.35 * v
          ctx.beginPath()
          ctx.moveTo(Math.cos(angle) * scale * 0.83, Math.sin(angle) * scale * 0.83 * flatten)
          ctx.lineTo(Math.cos(angle) * reach, Math.sin(angle) * reach * flatten)
          ctx.stroke()
          ctx.fillStyle = tone(beltU, true)
          ctx.beginPath()
          ctx.arc(Math.cos(angle) * reach, Math.sin(angle) * reach * flatten,
            Math.max(0.8, scale * (0.007 + 0.016 * v + e.highAccent * 0.005)), 0, Math.PI * 2)
          ctx.fill()
          const wave = 0.70 + e.pulseAge * 1.02
          if (wave * scale < reach && e.pulseStrength > 0.01) {
            ctx.globalAlpha = (1 - e.pulseAge) * e.pulseStrength
            ctx.beginPath()
            ctx.arc(Math.cos(angle) * wave * scale, Math.sin(angle) * wave * scale * flatten,
              Math.max(1, scale * 0.015), 0, Math.PI * 2)
            ctx.fill()
          }
        }
      }
      moonLayer(false)
      arcLayer(false)
      ctx.globalAlpha = 1
      const sphere = ctx.createRadialGradient(-radius * 0.46, -radius * 0.52, 0, 0, 0, radius)
      sphere.addColorStop(0, tone(0.55, true))
      sphere.addColorStop(0.55, tone(0.25))
      sphere.addColorStop(1, Qt.darker(root.tones[0], 3))
      ctx.fillStyle = sphere
      ctx.beginPath()
      ctx.arc(0, 0, radius, 0, Math.PI * 2)
      ctx.fill()
      ctx.save()
      ctx.clip()
      for (let i = -2; i <= 2; i++) {
        const y = radius * i * 0.32
        const bend = Math.sin(e.phase * 0.55 + i) * radius * 0.23
        ctx.beginPath()
        ctx.moveTo(-radius, y)
        ctx.bezierCurveTo(-radius * 0.35, y - bend, radius * 0.32, y + bend, radius, y - radius * 0.14)
        ctx.strokeStyle = tone(0.50 + i * 0.17, true)
        ctx.lineWidth = Math.max(1, radius * (0.055 + e.mid * 0.05))
        ctx.globalAlpha = 0.32 + e.high * 0.35
        ctx.stroke()
      }
      ctx.restore()
      arcLayer(true)
      moonLayer(true)
      ctx.restore()
    }
  }
}
