pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  required property AudioEnvelope envelope
  required property var levels
  required property var tones
  property real originX: width / 2
  readonly property real span: 2 * Math.max(0, Math.min(originX, width - originX))
  readonly property real fieldWidth: Math.min(span, height * 4.7)
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  function tone(t) { return tones[Math.floor(t * (tones.length - 1))] || "#82bacc" }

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
    readonly property vector4d b0: root.envelope.bands0
    readonly property vector4d b1: root.envelope.bands1
    readonly property vector4d b2: root.envelope.bands2
    readonly property vector4d b3: root.envelope.bands3
    readonly property color planet: root.tone(0.02)
    readonly property color belt: root.tone(0.37)
    readonly property color ice: root.tone(0.72)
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
      function onTonesChanged() { if (disc.visible) disc.requestPaint() }
    }
    Connections {
      target: root.envelope
      function onPhaseChanged() { if (disc.visible) disc.requestPaint() }
    }
    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || width < 1 || height < 1) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const scale = Math.min(height, width / 3.8)
      const e = root.envelope
      const radius = scale * (0.22 + 0.10 * e.bass + 0.025 * e.flash)
      ctx.translate(width / 2, height * 0.51)
      ctx.rotate(-0.105)
      function arcLayer(front) {
        const n = Math.max(1, root.levels.length)
        for (let i = 0; i < n; ++i) {
          const angle = (front ? 0 : Math.PI) + (i + 0.5) * Math.PI / n
          const u = front ? i : n - i - 1
          const v = root.levels[u] || 0
          const reach = scale * (1.12 + e.mid * 0.14 + 0.47 * v)
          const flatten = 0.16 + e.mid * 0.05
          ctx.strokeStyle = root.tone(u / n)
          ctx.lineWidth = Math.max(1.3, scale * 0.017)
          ctx.globalAlpha = (front ? 0.60 : 0.34) + 0.35 * v
          ctx.beginPath()
          ctx.moveTo(Math.cos(angle) * scale * 0.83, Math.sin(angle) * scale * 0.83 * flatten)
          ctx.lineTo(Math.cos(angle) * reach, Math.sin(angle) * reach * flatten)
          ctx.stroke()
          ctx.fillStyle = Qt.lighter(root.tone(u / n), 1.4)
          ctx.beginPath()
          ctx.arc(Math.cos(angle) * reach, Math.sin(angle) * reach * flatten,
            Math.max(0.8, scale * (0.007 + 0.016 * v + e.highAccent * 0.005)), 0, Math.PI * 2)
          ctx.fill()
        }
      }
      arcLayer(false)
      ctx.globalAlpha = 1
      const sphere = ctx.createRadialGradient(-radius * 0.46, -radius * 0.52, 0, 0, 0, radius)
      sphere.addColorStop(0, Qt.lighter(root.tone(0.02), 1.65))
      sphere.addColorStop(0.55, root.tone(0.02))
      sphere.addColorStop(1, Qt.darker(root.tone(0.37), 3))
      ctx.fillStyle = sphere
      ctx.beginPath()
      ctx.arc(0, 0, radius, 0, Math.PI * 2)
      ctx.fill()
      arcLayer(true)
    }
  }
}
