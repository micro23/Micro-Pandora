import QtQuick
import qs.Commons as Commons

// Two low-cost, palette-driven canvases: a layered aurora and a radial pulse.
// Both use the same smoothed spectrum as the existing visualizers.
Canvas {
  id: root

  required property int mode // 0 = Aurora, 1 = Pulse
  required property var levels
  required property var colorsPalette
  required property bool playing
  required property bool motionEnabled
  property real phase: 0

  readonly property real energy: mean(0, levels.length)
  readonly property bool animating: visible && playing && motionEnabled

  function mean(first, last) {
    var total = 0
    for (var i = first; i < last; i++) total += levels[i] || 0
    return last > first ? total / (last - first) : 0
  }

  function tone(index) {
    return colorsPalette.length ? colorsPalette[index % colorsPalette.length] : "white"
  }

  onLevelsChanged: if (visible) requestPaint()
  onColorsPaletteChanged: if (visible) requestPaint()
  onPlayingChanged: if (visible) requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  onVisibleChanged: if (visible) requestPaint()

  FrameAnimation {
    running: root.animating
    onTriggered: {
      root.phase = (root.phase + Math.min(0.05, frameTime) * (0.65 + root.energy)) % (Math.PI * 2)
      root.requestPaint()
    }
  }

  onPaint: {
    var ctx = getContext("2d")
    if (!ctx || width < 1 || height < 1) return
    ctx.reset()
    ctx.clearRect(0, 0, width, height)
    var cx = width / 2
    var base = height - Math.min(height * 0.18, Commons.Style.space(52))
    var count = Math.min(48, Math.max(16, levels.length))
    var strength = playing ? Math.min(1, 0.32 + energy * 0.9) : 0.18

    if (mode === 0) {
      // Three restrained, flowing ribbons; no per-frame arrays or gradients.
      for (var layer = 0; layer < 3; layer++) {
        var amp = height * (0.075 + layer * 0.035 + energy * 0.11)
        var ybase = base - height * (0.12 + layer * 0.075)
        ctx.beginPath()
        for (var step = 0; step <= count; step++) {
          var x = width * step / count
          var band = Math.floor(step / count * Math.max(1, levels.length - 1))
          var audio = levels[band] || 0.04
          var swell = Math.sin(step / count * Math.PI * 2.2 + phase + layer * 1.4)
          var y = ybase - amp * (0.18 + audio * 0.74 + swell * (0.17 + energy * 0.18))
          if (step === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.strokeStyle = Commons.Util.alpha(tone(layer), strength * (0.72 - layer * 0.15))
        ctx.lineWidth = 2.4 - layer * 0.45
        ctx.shadowColor = Commons.Util.alpha(tone(layer), strength * 0.4)
        ctx.shadowBlur = 10 + energy * 9
        ctx.stroke()
        ctx.shadowBlur = 0
      }
    } else {
      var radius = Math.min(width * 0.32, height * 0.72)
      var bass = mean(0, Math.min(9, levels.length))
      for (var ring = 0; ring < 5; ring++) {
        var radiusNow = radius * (0.28 + ring * 0.155 + (animating ? phase / (Math.PI * 2) * 0.035 : 0))
        var alpha = strength * (0.46 - ring * 0.055) * (0.72 + bass * 0.45)
        ctx.beginPath()
        ctx.ellipse(cx, base - radius * 0.08, radiusNow, radiusNow * 0.34, 0, 0, Math.PI * 2)
        ctx.strokeStyle = Commons.Util.alpha(tone(ring), alpha)
        ctx.lineWidth = ring === 0 ? 2.2 : 1.25
        ctx.stroke()
      }
      var spokes = Math.min(48, levels.length)
      for (var spoke = 0; spoke < spokes; spoke++) {
        var angle = Math.PI * (0.08 + 0.84 * spoke / Math.max(1, spokes - 1))
        var level = levels[spoke] || 0.03
        var inner = radius * (0.28 + (spoke % 3) * 0.035)
        var outer = inner + radius * (0.08 + level * 0.2)
        var y0 = base - radius * 0.08
        ctx.beginPath()
        ctx.moveTo(cx + Math.cos(angle) * inner, y0 - Math.sin(angle) * inner * 0.34)
        ctx.lineTo(cx + Math.cos(angle) * outer, y0 - Math.sin(angle) * outer * 0.34)
        ctx.strokeStyle = Commons.Util.alpha(tone(Math.floor(spoke / Math.max(1, spokes) * colorsPalette.length)), strength * (0.4 + level * 0.5))
        ctx.lineWidth = 1 + level * 1.2
        ctx.stroke()
      }
    }

    var axis = ctx.createLinearGradient(0, 0, width, 0)
    axis.addColorStop(0, Commons.Util.alpha(tone(0), 0))
    axis.addColorStop(0.5, Commons.Util.alpha(tone(1), strength * 0.52))
    axis.addColorStop(1, Commons.Util.alpha(tone(2), 0))
    ctx.fillStyle = axis
    ctx.fillRect(0, Math.round(base), width, 1)
  }
}
