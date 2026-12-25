import QtQuick
import qs.Commons as Commons

Canvas {
  id: root

  required property color baseColor
  required property color primary
  required property color secondary
  property color rimLight: primary
  property color bounceLight: secondary
  property bool artworkVisible: false
  property bool immersive: false
  onImmersiveChanged: requestPaint()
  property real lighting: artworkVisible ? 0 : 1
  property real centerX: width / 2
  property real horizon: 0.80
  property int mode: 0
  property real cornerRadius: 0

  onBaseColorChanged: requestPaint()
  onPrimaryChanged: requestPaint()
  onSecondaryChanged: requestPaint()
  onRimLightChanged: if (mode === 2) requestPaint()
  onBounceLightChanged: requestPaint()
  onLightingChanged: requestPaint()
  onHorizonChanged: requestPaint()
  property real stageHeight: height
  onStageHeightChanged: if (immersive && mode < 2) requestPaint()
  onCenterXChanged: if (mode < 3) requestPaint()
  onModeChanged: requestPaint()
  onCornerRadiusChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  onVisibleChanged: if (visible) requestPaint()

  Behavior on lighting {
    enabled: root.mode !== 2 && !root.immersive
    NumberAnimation { duration: Commons.Style.duration(245); easing.type: Easing.OutCubic }
  }

  function light(ctx, x, y, radius, color, strength) {
    var glow = ctx.createRadialGradient(x, y, 0, x, y, radius)
    glow.addColorStop(0, Commons.Util.alpha(color, strength))
    glow.addColorStop(0.46, Commons.Util.alpha(color, strength * 0.46))
    glow.addColorStop(1, Commons.Util.alpha(color, 0))
    ctx.fillStyle = glow
    ctx.fillRect(x - radius, y - radius, radius * 2, radius * 2)
  }

  // Render once at rest. Only the real bars, globe and rings animate.
  // A fixed seed keeps the same sky through resizing and crossfades.
  function nightSky(ctx) {
    let seed = 947
    function sample() {
      seed = Math.imul(1664525, seed) + 1013904223 >>> 0
      return seed / 4294967296
    }
    function haze(x, y, rx, ry, angle, tint, opacity) {
      ctx.save()
      ctx.translate(x * width, y * height)
      ctx.rotate(angle)
      ctx.scale(rx * width, ry * height)
      const g = ctx.createRadialGradient(0, 0, 0, 0, 0, 1)
      g.addColorStop(0, Commons.Util.alpha(tint, opacity))
      g.addColorStop(.45, Commons.Util.alpha(tint, opacity * .51))
      g.addColorStop(1, Commons.Util.alpha(tint, 0))
      ctx.fillStyle = g
      ctx.fillRect(-1, -1, 2, 2)
      ctx.restore()
    }
    const cyan = Qt.tint(secondary, "#c333e5f3")
    const amber = Qt.tint(rimLight, "#9cffa580")
    const center = centerX / width
    const angle = Math.atan2(height * .54, width * .36)
    // A tilted dust lane behind the flock and a cooler pocket of gas
    // behind Saturn. This is a cached background, independent of the beat.
    if (immersive && (mode === 4 || mode === 2)) {
      const x0 = mode === 4 ? .72 : .13
      const y0 = mode === 4 ? .51 : .24
      const scale = mode === 4 ? 1 : .52
      const blue = Qt.tint(secondary, "#bc1879f8")
      haze(x0, y0, .56 * scale, .12 * scale, -.49, blue, .19)
      for (let i = 0; i < 65; i++) {
        const dx = (sample() + sample() - 1) * .5 * scale
        const dy = (sample() - .5) * .12 * scale
        const pressure = Math.max(0, 1 - Math.abs(dx) / (.52 * scale))
        haze(x0 + dx, y0 - .52 * dx * width / height + dy,
          (.044 + .08 * sample()) * scale, (.006 + sample() * .05) * scale,
          -.37 - .35 * sample(), i % 7 ? blue : cyan, .13 * pressure)
      }
      haze(x0, y0, .17 * scale, .038 * scale, -.49, cyan, .42)
      for (let j = 0; j < 480; ++j) {
        const dx = (sample() + sample() - 1) * .42 * scale
        const dy = (sample() + sample() - 1) * .12 * scale
        const x = x0 + dx
        const y = y0 - .52 * dx * width / height + dy
        const brilliance = Math.max(0, 1 - 2 * Math.abs(dx) - 6 * Math.abs(dy))
        ctx.fillStyle = Qt.rgba(.78,.91,1,brilliance * sample() * .78)
        ctx.fillRect(x * width, y * height, 1.25, 1.25)
        if (j % 6 === 0)
          haze(x, y, .016, .007, -.48, j % 12 ? cyan : "#ecf5ff", brilliance * .23)
      }
    }
    if (!immersive && mode === 2) {
      // Feather two narrow clouds up toward the outside edges.
      for (let side = 0; side < 2; ++side) {
        const tone = side ? amber : cyan
        const direction = side ? -1 : 1
        const edge = side ? 1 : 0
        haze(edge + direction * .10, .36, .36, .32, direction * angle, tone, .27)
        for (let i = 0; i < 24; ++i) {
          const t = i / 24
          const x = .025 + t * .31
          const y = .16 + .40 * (1 - Math.pow(1 - t, 2)) + (sample() - .5) * .05
          haze(edge + direction*x, y, .09 + .08 * sample(), .026 + .11 * (1-t),
            direction * angle * (1-t), tone, .13 * Math.sin(t * Math.PI))
        }
      }

      haze(center, horizon, .53, .19, 0, cyan, .20)
      haze(center, horizon, .39, .061, -.02, cyan, .35)
      // Reflected light falls off before it reaches the lyric baseline.
      haze(center, horizon + .07, .32, .095, 0, cyan, .10)
      for (let i = 0; i < 12; ++i) {
        const dx = (sample() - .5) * .85
        haze(center + dx, horizon - .06 * dx + .03 * (sample() - .5),
          .035 + sample() * .08, .008 + sample() * .02, -.05, i % 4 ? cyan : amber, .10)
      }
    }
    const count = Math.min(2900, Math.floor(width * height / (immersive ? 190 : 310)))
    for (let i = 0; i < count; ++i) {
      const x = sample()
      const y = sample()
      const dust = !immersive && i % 3 === 0
      const py = dust ? horizon + (y - .5) * .16 : y * .84
      const distance = Math.abs(x - center)
      const hot = sample()
      const alpha = (.22 + hot * hot * .72) * Math.min(1, distance * 5) * (immersive ? .68 : 1)
      const size = hot > .992 ? 1.75 : hot > .87 ? 1.2 : .84
      ctx.fillStyle = Commons.Util.alpha(hot > .85 ? "#ffffff" : cyan, alpha)
      ctx.fillRect(x * width, py * height, size, size)
      if (hot > .997 && distance > .12) {
        haze(x, py, 6 / width, 6 / height, 0, cyan, .36)
        ctx.fillStyle = Qt.rgba(1, 1, 1, alpha * .44)
        ctx.fillRect(x * width - 2, py * height + .5, 6, .7)
        ctx.fillRect(x * width + .5, py * height - 2, .7, 6)
      }
    }
  }

  onPaint: {
    var ctx = getContext("2d")
    if (!ctx || width <= 0 || height <= 0) return
    ctx.reset()
    ctx.clearRect(0, 0, width, height)
    var radius = Math.min(cornerRadius, width / 2, height / 2)
    if (radius > 0) {
      ctx.beginPath()
      ctx.moveTo(radius, 0)
      ctx.lineTo(width - radius, 0)
      ctx.quadraticCurveTo(width, 0, width, radius)
      ctx.lineTo(width, height - radius)
      ctx.quadraticCurveTo(width, height, width - radius, height)
      ctx.lineTo(radius, height)
      ctx.quadraticCurveTo(0, height, 0, height - radius)
      ctx.lineTo(0, radius)
      ctx.quadraticCurveTo(0, 0, radius, 0)
      ctx.closePath()
      ctx.clip()
    }

    var wash = ctx.createLinearGradient(0, 0, width * 0.42, height)
    var shade = baseColor.hslLightness > 0.55 ? 0.12 : 1
    wash.addColorStop(0, Qt.tint(baseColor, Qt.rgba(0, 0, 0, 0.48 * shade)))
    wash.addColorStop(0.52, Qt.tint(baseColor, Qt.rgba(0, 0, 0, 0.72 * shade)))
    wash.addColorStop(1, Qt.tint(baseColor, Qt.rgba(0, 0, 0, 0.85 * shade)))
    // Fade out the synthetic color field once there is a real cover
    // behind the stage. Edge lighting and the visualizer grid stay readable.
    ctx.globalAlpha = lighting * 0.83
    ctx.fillStyle = wash
    ctx.fillRect(0, 0, width, height)
    ctx.globalAlpha = 1

    light(ctx, width * 0.13, height * 0.24, width * 0.55, secondary, 0.16 * lighting)
    light(ctx, width * 0.87, height * 0.32, width * 0.57, primary, 0.20 * lighting)
    light(ctx, centerX, height * 0.89, width * 0.48, bounceLight,
      (mode === 2 ? 0.12 : 0.085) * lighting)

    if (shade === 1 && (mode === 2 || (immersive && (mode === 4 || mode === 6)))) nightSky(ctx)
    if (shade === 1 && immersive && (mode === 0 || mode === 1 || mode === 5)) {
      const line = mode === 0 ? .66 : mode === 1 ? .5 : .74
      ctx.save()
      ctx.translate(centerX, line * stageHeight)
      ctx.scale(1, .26)
      light(ctx, 0, 0, width * .46, Qt.tint(secondary, "#816ecfff"), .135)
      ctx.restore()
    }

    var edgeLight = ctx.createLinearGradient(0, 0, width, 0)
    edgeLight.addColorStop(0, Commons.Util.alpha(secondary, 0))
    edgeLight.addColorStop(0.23, Commons.Util.alpha(secondary, 0.32))
    edgeLight.addColorStop(0.5, Commons.Util.alpha(secondary, 0.09))
    edgeLight.addColorStop(0.76, Commons.Util.alpha(primary, 0.34))
    edgeLight.addColorStop(1, Commons.Util.alpha(primary, 0))
    ctx.fillStyle = edgeLight
    ctx.fillRect(radius, 0, Math.max(0, width - radius * 2), 1)

    if (mode >= 3 || (mode === 1 && immersive)) return

    var y = (immersive && mode < 2 ? stageHeight : height) * (mode === 2 ? horizon + .05 : immersive ? (mode === 0 ? .66 : .5) : horizon)
    var grid = ctx.createLinearGradient(0, y, 0, height)
    grid.addColorStop(0, Commons.Util.alpha(secondary, 0))
    grid.addColorStop(0.38, mode === 2 || immersive ? Qt.rgba(.32,.76,.95,immersive ? .115 : .19) : Commons.Util.alpha(secondary, 0.09))
    grid.addColorStop(1, mode === 2 || immersive ? Qt.rgba(.32,.84,.95,.02) : Commons.Util.alpha(primary, 0.15))
    ctx.strokeStyle = grid
    ctx.lineWidth = 1
    ctx.beginPath()
    for (var i = -8; i <= 8; i++) {
      ctx.moveTo(centerX + width * i * 0.026, y)
      ctx.lineTo(centerX + width * i * 0.119, height)
    }
    for (var line = 1; line <= 5; line++) {
      var at = Math.round(y + (height - y) * Math.pow(line / 5.4, 1.8)) + 0.5
      ctx.moveTo(0, at)
      ctx.lineTo(width, at)
    }
    ctx.stroke()
  }
}
