import QtQuick
import "Api.js" as Api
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
  // A hidden Canvas can still rasterize. On return, draw once with the
  // current palette, lighting and dimensions.
  function refresh() {
    if (visible) requestPaint()
  }
  onImmersiveChanged: refresh()
  property real lighting: artworkVisible ? 0 : 1
  property real centerX: width / 2
  property real horizon: 0.80
  property int mode: 0
  property color orbitGlow: primary
  onOrbitGlowChanged: if (mode === 2) refresh()
  property var swatches: []
  readonly property var lamps: visible && immersive && (mode === 4 || mode === 6)
    ? Api.albumLamps(swatches) : null
  onLampsChanged: refresh()
  property real cornerRadius: 0

  onBaseColorChanged: refresh()
  onPrimaryChanged: refresh()
  onSecondaryChanged: refresh()
  onRimLightChanged: if (mode === 2) refresh()
  onBounceLightChanged: refresh()
  onLightingChanged: refresh()
  onHorizonChanged: refresh()
  property real stageHeight: height
  onStageHeightChanged: if (immersive && (mode < 2 || mode === 5)) refresh()
  onCenterXChanged: if (mode < 3 || (immersive && mode === 5)) refresh()
  // Only decode the dusk panorama when Starling actually fills the player.
  // Paint it once in the clipped sky, extending behind the lyric inset.
  readonly property url sky: Qt.resolvedUrl("starling-light.png")
  readonly property bool showLake: visible && immersive && mode === 4 && !!sky.toString()
  function refreshLake() {
    if (showLake && !isImageLoaded(sky)) loadImage(sky)
    refresh()
  }
  onImageLoaded: refresh()
  onShowLakeChanged: refreshLake()
  Component.onCompleted: refreshLake()
  onModeChanged: refresh()
  onCornerRadiusChanged: refresh()
  onWidthChanged: refresh()
  onHeightChanged: refresh()
  onVisibleChanged: refresh()

  Behavior on lighting {
    enabled: root.visible && root.mode !== 2 && !root.immersive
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
    const glow = mode === 2 ? orbitGlow : lamps ? Api.albumLight(lamps.key, .71) : Qt.tint(secondary, "#c333e5f3")
    const accent = mode === 2 ? Qt.tint(glow, "#38ffffff") : Qt.tint(rimLight, "#9cffa580")
    const center = centerX / width
    const angle = Math.atan2(height * .54, width * .36)
    // Cache the dust lane and stars independently of the beat.
    if (immersive && mode === 2) {
      const x0 = .13
      const y0 = .24
      const scale = .58
      const gas = Qt.darker(glow, 1.38)
      haze(x0, y0, .56 * scale, .12 * scale, -.49, gas, .19)
      for (let i = 0; i < 65; i++) {
        const dx = (sample() + sample() - 1) * .5 * scale
        const dy = (sample() - .5) * .12 * scale
        const pressure = Math.max(0, 1 - Math.abs(dx) / (.52 * scale))
        haze(x0 + dx, y0 - .52 * dx * width / height + dy,
          (.044 + .08 * sample()) * scale, (.006 + sample() * .05) * scale,
          -.37 - .35 * sample(), i % 7 ? gas : glow, .13 * pressure)
      }
      haze(x0, y0, .17 * scale, .038 * scale, -.49, glow, .42)
      for (let j = 0; j < 480; ++j) {
        const dx = (sample() + sample() - 1) * .42 * scale
        const dy = (sample() + sample() - 1) * .12 * scale
        const x = x0 + dx
        const y = y0 - .52 * dx * width / height + dy
        const brilliance = Math.max(0, 1 - 2 * Math.abs(dx) - 6 * Math.abs(dy))
        ctx.fillStyle = Commons.Util.alpha(accent, brilliance * sample() * .78)
        ctx.fillRect(x * width, y * height, 1.25, 1.25)
        if (j % 6 === 0)
          haze(x, y, .016, .007, -.48, j % 12 ? glow : accent, brilliance * .23)
      }
    }
    if (!immersive && mode === 2) {
      // Feather two narrow clouds up toward the outside edges.
      for (let side = 0; side < 2; ++side) {
        const tone = side ? accent : glow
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

      haze(center, horizon, .53, .19, 0, glow, .20)
      haze(center, horizon, .39, .061, -.02, glow, .35)
      // Reflected light falls off before it reaches the lyric baseline.
      haze(center, horizon + .07, .32, .095, 0, glow, .10)
      for (let i = 0; i < 12; ++i) {
        const dx = (sample() - .5) * .85
        haze(center + dx, horizon - .06 * dx + .03 * (sample() - .5),
          .035 + sample() * .08, .008 + sample() * .02, -.05, i % 4 ? glow : accent, .10)
      }
    }
    const count = Math.min(3500, Math.floor(width * height / (immersive ? 147 : 310)))
    for (let i = 0; i < count; ++i) {
      const x = sample()
      const y = sample()
      const dust = !immersive && i % 3 === 0
      const py = dust ? horizon + (y - .5) * .16 : y * (immersive ? 1 : .84)
      const distance = Math.abs(x - center)
      const hot = sample()
      const alpha = (.22 + hot * hot * .72) * Math.min(1, distance * 5) * (immersive ? .87 : 1)
      const size = hot > .992 ? 2 : hot > .87 ? 1.28 : .94
      ctx.fillStyle = Commons.Util.alpha(hot > .85 ? "#ffffff" : glow, alpha)
      ctx.fillRect(x * width, py * height, size, size)
      if (hot > .993 && distance > .12) {
        haze(x, py, 9 / width, 9 / height, 0, glow, .33)
        ctx.fillStyle = Qt.rgba(1, 1, 1, alpha * .44)
        ctx.fillRect(x * width - 5, py * height + .5, 12, .8)
        ctx.fillRect(x * width + .5, py * height - 5, .8, 12)
      }
    }
  }

  onPaint: {
    if (!visible || width <= 0 || height <= 0) return
    var ctx = getContext("2d")
    if (!ctx) return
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

    if (showLake && lamps && isImageLoaded(sky)) {
      const w = Math.max(width, height * 1.2)
      // The mountains, sky and reflections share a cached light mask.
      // Color it once per cover, on both GPU and software Qt backends.
      const dusk = Api.albumLight(lamps.key, .50)
      const horizonTone = Api.albumLight(lamps.fill, .64)
      const sun = Api.albumLight(lamps.fill, .89)
      ctx.clearRect(0, 0, width, height)
      ctx.drawImage(sky, (width-w)*.5, 0, w, height)
      const tint = ctx.createLinearGradient(0, 0, 0, height)
      tint.addColorStop(0, dusk)
      tint.addColorStop(.67, Api.albumLight(lamps.key, .58))
      tint.addColorStop(.865, horizonTone)
      tint.addColorStop(1, dusk)
      ctx.globalCompositeOperation = "source-in"
      ctx.fillStyle = tint
      ctx.fillRect(0, 0, width, height)
      ctx.globalCompositeOperation = "destination-over"
      ctx.fillStyle = Api.albumLight(lamps.key, .024)
      ctx.fillRect(0, 0, width, height)
      ctx.globalCompositeOperation = "source-over"
      // Break the cloud bands into small wisps around shared wind
      // paths. This sky and the water highlights are cached, never animated.
      for (let i = 0; i < 72; ++i) {
        const lane = i % 4, t = (i*.617)%1
        ctx.save()
        ctx.translate(width*(t + .10*Math.sin(i*6.1)),
                      height*(.28 + lane*.169 - t*.38 + .091*Math.sin(i*3.7)))
        ctx.rotate(-.40+.112*Math.sin(i))
        ctx.scale(1,.14+.22*((i*.23)%1))
        light(ctx,0,0,width*(.035+.10*((i*.59)%1)),dusk,.021+.053*((i*.79)%1))
        ctx.restore()
      }
      for (let j = 0; j < 20; ++j) {
        ctx.save()
        ctx.translate(width*(.51+.06*Math.sin(j)),height*(.86+.09*((j*.41)%1)))
        ctx.scale(1,.032)
        light(ctx,0,0,width*(.035+.11*((j*.89)%1)),horizonTone,.17)
        ctx.restore()
      }
      ctx.save()
      ctx.translate(width*.51,height*.90)
      ctx.scale(.40,1)
      light(ctx,0,0,height*.061,sun,.38)
      ctx.restore()
      ctx.save()
      ctx.translate(width*.5,height*.865)
      ctx.scale(1,.061)
      light(ctx,0,0,width*.49,horizonTone,.24)
      ctx.restore()
      ctx.save()
      ctx.translate(width * .5, height * .865)
      ctx.scale(1, .20)
      light(ctx, 0, 0, width * .32, dusk, .34)
      light(ctx, 0, 0, width * .092, sun, .70)
      ctx.restore()
      ctx.save()
      ctx.translate(width * .48, height * .46)
      ctx.rotate(-.28)
      ctx.scale(1,.30)
      light(ctx, 0, 0, width * .51, dusk, .17)
      ctx.restore()
    } else if (shade === 1 && (mode === 2 || (immersive && (mode === 4 || mode === 6)))) nightSky(ctx)
    if (shade === 1 && immersive && (mode === 0 || mode === 1 || mode === 5)) {
      const line = mode === 0 ? .60 : mode === 1 ? .5 : .74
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

    if (mode >= 3 || immersive) return

    var y = (immersive && mode < 2 ? stageHeight : height) * (mode === 2 ? horizon + .05 : immersive ? (mode === 0 ? .60 : .5) : horizon)
    var grid = ctx.createLinearGradient(0, y, 0, height)
    grid.addColorStop(0, Commons.Util.alpha(secondary, 0))
    grid.addColorStop(0.38, mode === 2 ? Commons.Util.alpha(orbitGlow, .19) : Commons.Util.alpha(secondary, 0.09))
    grid.addColorStop(1, mode === 2 ? Commons.Util.alpha(orbitGlow, .02) : Commons.Util.alpha(primary, 0.15))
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
