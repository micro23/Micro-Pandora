pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  objectName: "reactorVisualizer"
  required property var paletteTexture
  required property var tones
  required property var litTones
  required property AudioEnvelope envelope
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  ShaderEffect {
    anchors.fill: parent
    objectName: "reactorShader"
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector3d drive: Qt.vector3d(root.envelope.bass, root.envelope.mid, root.envelope.phase)
    readonly property vector4d pulses: Qt.vector4d(root.envelope.pulseAge, root.envelope.pulseStrength,
      root.envelope.oldPulseAge, root.envelope.oldPulseStrength)
    readonly property vector3d accents: Qt.vector3d(root.envelope.flash, root.envelope.midAccent, root.envelope.highAccent)
    readonly property vector4d b0: root.envelope.bands0
    readonly property vector4d b1: root.envelope.bands1
    readonly property vector4d b2: root.envelope.bands2
    readonly property vector4d b3: root.envelope.bands3
    property var paletteStrip: root.paletteTexture
    fragmentShader: "reactor.frag.qsb"
  }

  Canvas {
    id: canvas
    anchors.fill: parent
    visible: root.software && root.visible
    onVisibleChanged: if (visible) requestPaint()
    Connections {
      target: root
      function onTonesChanged() { if (canvas.visible) canvas.requestPaint() }
      function onLitTonesChanged() { if (canvas.visible) canvas.requestPaint() }
    }
    Connections {
      target: root.envelope
      enabled: canvas.visible
      function onPhaseChanged() { canvas.requestPaint() }
      function onPulseAgeChanged() { canvas.requestPaint() }
      function onHighAccentChanged() { canvas.requestPaint() }
      function onActiveChanged() { canvas.requestPaint() }
    }
    onPaint: {
      const ctx = getContext("2d")
      const h = Math.min(height, width / 3.2)
      if (!ctx || h < 1 || !root.tones.length) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      ctx.translate(width / 2, height / 2)
      ctx.scale(h, h)
      const tau = 2 * Math.PI
      const e = root.envelope
      const end = Math.min(3.9, width / (2 * h) - 0.035)
      const pitch = (end - 0.40) / 12
      const bands = [e.bands0, e.bands1, e.bands2, e.bands3]
      function band(t) {
        const i = Math.min(15, Math.floor(t * 16))
        const v = bands[Math.floor(i / 4)]
        return [v.x, v.y, v.z, v.w][i % 4]
      }
      function tone(t, lit) {
        const colors = lit ? root.litTones : root.tones
        return colors[Math.round(Math.max(0, Math.min(1, t)) * (colors.length - 1))]
      }
      function packet(u, age, strength) {
        const d = (u - 1.12 * age) / 0.12
        return Math.exp(-d * d) * strength * (1 - age)
      }
      function dot(x, y, r, tint) {
        ctx.fillStyle = tint
        ctx.beginPath()
        ctx.arc(x, y, r, 0, tau)
        ctx.fill()
      }
      for (const side of [-1, 1]) {
        function streamY(u) {
          return Math.sin(u * 9 - e.phase * 1.65 + side * 0.65) * Math.sin(u * Math.PI)
            * (0.014 + 0.11 * e.mid) * (1 - 0.80 * u)
        }
        for (let i = 0; i < 12; i++) {
          const u = (i + 0.5) / 12
          const x = side * (0.40 + (i + 0.5) * pitch)
          const t = 0.5 + 0.5 * x / end
          const energy = band(0.5 + side * 0.5 * u)
          const hit = Math.max(packet(u, e.pulseAge, e.pulseStrength), 0.72 * packet(u, e.oldPulseAge, e.oldPulseStrength))
          const twist = Math.sin(u * 5.7 - e.phase * 1.2 + side * 0.8)
          const y = twist * (0.020 + 0.095 * e.mid) * Math.sin(u * Math.PI)
          const extent = (0.16 + 0.15 * energy + 0.13 * hit) * (1 - 0.55 * u)
          const ink = tone(t, true)
          ctx.beginPath()
          ctx.moveTo(side * (0.40 + pitch * i), streamY(i / 12))
          ctx.lineTo(side * (0.40 + pitch * (i + 1)), streamY((i + 1) / 12))
          ctx.lineWidth = 0.040 + 0.065 * hit
          ctx.strokeStyle = tone(t, false)
          ctx.globalAlpha = (1 - u * 0.8) * (0.14 + 0.34 * e.bass + 0.50 * hit)
          ctx.stroke()
          ctx.lineWidth = 0.012 + 0.016 * hit
          ctx.strokeStyle = ink
          ctx.globalAlpha = Math.min(1, (1 - u * 0.8) * (0.19 + 0.53 * e.mid + hit))
          ctx.stroke()
          ctx.save()
          ctx.translate(x, y)
          ctx.transform(1, 0, side * pitch * twist * (0.08 + 0.09 * e.mid) / extent, 1, 0, 0)
          ctx.beginPath()
          ctx.ellipse(-pitch * 0.24, -extent, pitch * 0.48, extent * 2)
          ctx.globalAlpha = 0.22 + 0.36 * energy
          ctx.fillStyle = tone(t, false)
          ctx.fill()
          ctx.globalAlpha = Math.min(1, 0.48 + 0.35 * energy + hit)
          ctx.strokeStyle = ink
          ctx.lineWidth = Math.max(1.1 / h, 0.012 + 0.012 * hit)
          ctx.stroke()
          ctx.restore()
          if (e.highAccent > 0.02) {
            const flight = e.highAccent * (0.04 + 0.10 * ((i * 0.618) % 1))
            ctx.globalAlpha = Math.min(1, e.highAccent * 1.8)
            dot(x, y - extent - flight, 0.012, ink)
            dot(x, y + extent + flight, 0.012, ink)
          }
        }
      }
      const aperture = 0.072 + 0.087 * e.bass + 0.042 * e.flash
      const outer = 0.315 + 0.025 * e.bass
      const angle = (e.phase * 0.43 + 0.45 * e.midAccent) * tau / 7
      const step = tau / 7
      for (let i = 0; i < 7; i++) {
        const a = angle + i * step
        const twist = (0.85 + e.mid * 0.28) * step
        const t = 0.5 + 0.47 * Math.cos(a)
        ctx.beginPath()
        ctx.arc(0, 0, aperture, a, a + step)
        ctx.quadraticCurveTo(Math.cos(a + step) * 0.23, Math.sin(a + step) * 0.23,
          Math.cos(a + step - twist) * outer, Math.sin(a + step - twist) * outer)
        ctx.arc(0, 0, outer, a + step - twist, a - twist, true)
        ctx.quadraticCurveTo(Math.cos(a) * 0.23, Math.sin(a) * 0.23, Math.cos(a) * aperture, Math.sin(a) * aperture)
        ctx.closePath()
        ctx.globalAlpha = 0.8
        ctx.fillStyle = tone(t, false)
        ctx.fill()
        ctx.globalAlpha = 0.50 + 0.45 * e.mid
        ctx.strokeStyle = tone(t, true)
        ctx.lineWidth = 0.01
        ctx.stroke()
      }
      const lamp = ctx.createRadialGradient(0, 0, 0, 0, 0, aperture)
      lamp.addColorStop(0, tone(0.5, true))
      lamp.addColorStop(0.84, tone(0.5, false))
      lamp.addColorStop(1, tone(0.5, true))
      ctx.globalAlpha = 0.65 + 0.35 * e.bass
      dot(0, 0, aperture, lamp)
      for (let i = 0; i < 40; i++) {
        const a = tau * i / 40
        const t = 0.5 - 0.5 * Math.cos(a)
        const level = band(t)
        const thickness = 0.019 + 0.073 * level
        ctx.beginPath()
        ctx.arc(0, 0, outer + 0.012 + thickness / 2, a + 0.012, a + tau / 40 - 0.012)
        ctx.globalAlpha = 0.35 + level * 0.65
        ctx.lineWidth = thickness
        ctx.strokeStyle = tone(t, true)
        ctx.stroke()
      }
    }
  }
}
