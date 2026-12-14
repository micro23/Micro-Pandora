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

  Image {
    id: clouds
    visible: false
    smooth: true
    mipmap: true
    source: root.visible && !root.software ? "orbit-clouds.png" : ""
  }

  Image {
    id: ringMaterial
    visible: false
    smooth: true
    mipmap: true
    source: root.visible && !root.software ? "orbit-dust.png" : ""
  }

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
    property var dustProfile: ringMaterial
    property var weatherMap: clouds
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
    readonly property url weatherUrl: Qt.resolvedUrl("orbit-clouds.png")
    readonly property url profileUrl: Qt.resolvedUrl("orbit-dust.png")
    property var densities: []
    function loadMaterials() {
      loadImage(weatherUrl)
      loadImage(profileUrl)
      requestPaint()
    }
    onVisibleChanged: if (visible) loadMaterials()
    Component.onCompleted: if (visible) loadMaterials()
    onImageLoaded: requestPaint()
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
      if (!densities.length && isImageLoaded(profileUrl) && width >= 48) {
        ctx.drawImage(profileUrl, 0, 0, 48, 1)
        const row = ctx.getImageData(0, 0, 48, 1).data
        densities = Array.from({length: 48}, (_, i) => row[i * 4 + 3] / 255)
      }
      ctx.clearRect(0, 0, width, height)
      const scale = Math.min(height, width / 3.8)
      const e = root.envelope
      const radius = scale * (0.34 + 0.078 * e.bass + 0.015 * e.flash)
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
        const flatten = 0.16 + 0.05 * e.mid
        const n = 48
        const points = []
        for (let i = 0; i <= n; ++i) {
          const a = (front ? 0 : Math.PI) + i * Math.PI / n
          const u = front ? i / n : 1 - i / n
          const level = root.levels[Math.round(u * (root.levels.length - 1))] || 0
          points.push({x: scale * Math.cos(a), y: scale * Math.sin(a) * flatten,
                       span: 0.64 + e.mid * 0.11 + level * 0.11})
        }
        const pigment = ctx.createLinearGradient(-1.43 * scale, 0, 1.43 * scale, 0)
        for (let i = 0; i < root.litTones.length; i++)
          pigment.addColorStop((i + 0.5) / root.litTones.length, root.litTones[i])
        function lane(inner, outer, opacity, fill = pigment) {
          ctx.beginPath()
          for (let i = 0; i <= n; i++) {
            const v = points[i]
            const r = 0.72 + v.span * outer
            if (!i) ctx.moveTo(r * v.x, r * v.y)
            else ctx.lineTo(r * v.x, r * v.y)
          }
          for (let i = n; i >= 0; i--) {
            const v = points[i]
            const r = 0.72 + v.span * inner
            ctx.lineTo(r * v.x, r * v.y)
          }
          ctx.closePath()
          ctx.fillStyle = fill
          ctx.globalAlpha = opacity * (front ? 1 : 0.82)
          ctx.fill()
        }
        for (let i = 0; i < disc.densities.length; i++) {
          const density = disc.densities[i]
          if (density < 0.025) continue
          // Convert the material's normalized outer radius to the lane basis.
          const q = 0.40 + 0.65 * i / disc.densities.length
          const left = (1.54 * q - 0.72) / 0.735
          const right = left + (1.54 / 0.735) * 0.65 / disc.densities.length
          lane(left, right, 1 - Math.exp(-density * 1.63))
        }
        const shadow = ctx.createLinearGradient(-scale * 0.35, 0, scale * 0.91, 0)
        shadow.addColorStop(0, "transparent")
        shadow.addColorStop(0.62, Qt.rgba(0, 0, 0, front ? 0.13 : 0.44))
        shadow.addColorStop(1, "transparent")
        lane(0, 1, 0.85, shadow)
        lane(-0.042, -0.028, 0.50)
        lane(1.097, 1.111, 0.36 + 0.25 * e.highAccent)
        if (e.pulseStrength > 0.01) {
          const phase = 0.88 * e.pulseAge
          lane(0.04 + phase, 0.08 + phase, e.pulseStrength * (1 - e.pulseAge) * 0.75)
        }
      }
      moonLayer(false)
      arcLayer(false)
      ctx.globalAlpha = 1
      const haze = ctx.createRadialGradient(0, 0, radius * 0.94, 0, 0, radius * 1.09)
      haze.addColorStop(0, tone(0.50, true))
      haze.addColorStop(1, "transparent")
      ctx.globalAlpha = 0.23
      ctx.fillStyle = haze
      ctx.fillRect(-radius * 1.09, -radius * 1.09, radius * 2.18, radius * 2.18)
      ctx.globalAlpha = 1
      const sphere = ctx.createRadialGradient(-radius * 0.46, -radius * 0.52, 0, 0, 0, radius)
      sphere.addColorStop(0, tone(0.55, true))
      sphere.addColorStop(0.58, tone(0.36, true))
      sphere.addColorStop(1, Qt.darker(tone(0.28), 1.35))
      ctx.fillStyle = sphere
      ctx.beginPath()
      ctx.arc(0, 0, radius, 0, Math.PI * 2)
      ctx.fill()
      ctx.save()
      ctx.clip()
      for (let i = -3; i <= 3; i++) {
        const y = radius * i * 0.37
        const bend = Math.sin(e.phase * 0.21 + i * 0.9) * radius * 0.22
        const color = tone(0.36 + 0.11 * Math.cos(i * 2.17), true)
        const belt = ctx.createLinearGradient(-radius, y, radius, y)
        belt.addColorStop(0, color)
        belt.addColorStop(0.58, tone(0.28 + 0.09 * Math.sin(i), true))
        belt.addColorStop(1, color)
        ctx.beginPath()
        ctx.moveTo(-radius * 1.1, y + radius * 0.28)
        ctx.bezierCurveTo(-radius * 0.46, y + bend, radius * 0.25, y - radius * 0.46 - bend,
                          radius * 1.12, y - radius * 0.22)
        ctx.strokeStyle = belt
        ctx.lineWidth = radius * (0.14 + e.mid * 0.06)
        ctx.globalAlpha = 0.35
        ctx.stroke()
        ctx.lineWidth = Math.max(0.8, radius * 0.025)
        ctx.globalAlpha = 0.20
        ctx.stroke()
      }
      if (isImageLoaded(weatherUrl)) {
        // Composite each wrapped map in one pass to keep adjacent longitudes
        // continuous when the software painter scales and tilts the globe.
        ctx.save()
        ctx.globalAlpha = 0.56
        ctx.transform(1, -0.095, 0, 1, 0, 0)
        const longitude = 0.451 + e.phase * 0.019
        const u = longitude - Math.floor(longitude)
        const mapWidth = radius / 0.214
        for (const repeat of [-1, 0, 1])
          ctx.drawImage(weatherUrl, (repeat - u) * mapWidth, -radius * 1.42, mapWidth, radius * 2.84)
        ctx.restore()
      }
      const night = ctx.createLinearGradient(-radius * 0.64, -radius * 0.42, radius * 0.76, radius * 0.45)
      night.addColorStop(0, "transparent")
      night.addColorStop(0.55, Qt.rgba(0, 0, 0, 0.12))
      night.addColorStop(1, Qt.rgba(0, 0, 0, 0.71))
      ctx.globalAlpha = 1
      ctx.fillStyle = night
      ctx.fillRect(-radius, -radius, 2 * radius, 2 * radius)
      ctx.restore()
      const rim = ctx.createLinearGradient(-radius, -radius * 0.68, radius * 0.35, radius * 0.28)
      rim.addColorStop(0, tone(0.50, true))
      rim.addColorStop(0.45, Qt.tint(tone(0.45, true), Qt.rgba(0, 0, 0, 0.12)))
      rim.addColorStop(0.66, "transparent")
      rim.addColorStop(1, "transparent")
      ctx.strokeStyle = rim
      ctx.lineWidth = Math.max(0.8, radius * 0.022)
      ctx.beginPath()
      ctx.arc(0, 0, radius - ctx.lineWidth / 2, 0, Math.PI * 2)
      ctx.stroke()
      arcLayer(true)
      moonLayer(true)
      ctx.restore()
    }
  }
}
