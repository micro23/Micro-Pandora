pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  required property var paletteTexture
  objectName: "nebulaVisualizer"

  property var litTones: tones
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

  Image {
    id: dust
    visible: false
    source: root.visible && !root.software ? "nebula-dust.png" : ""
    smooth: true
  }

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
    property var dustMap: dust
    fragmentShader: "nebula.frag.qsb"
  }

  // Software paints the same main crest, distant vapor layers and pinprick stars.
  Canvas {
    visible: root.software && root.visible && width > 0 && height > 0
    anchors.fill: parent
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) { loadImage(dustUrl); requestPaint() }
    property vector3d drive: Qt.vector3d(root.bass, root.mid, root.high)
    property real phase: root.phase
    onPhaseChanged: if (visible) requestPaint()
    property bool playing: root.playing
    onPlayingChanged: if (visible) requestPaint()
    property var colors: root.litTones
    property var pigments: root.tones
    onPigmentsChanged: if (visible) requestPaint()
    readonly property url dustUrl: Qt.resolvedUrl("nebula-dust.png")
    Component.onCompleted: if (visible) loadImage(dustUrl)
    onImageLoaded: requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!colors.length) return
      const cH = Math.max(1, root.centerHeight)
      const time = phase * 0.15
      const strength = playing ? 1 : 0.30
      const lip = ctx.createLinearGradient(0, 0, width, 0)
      for (let i = 0; i < colors.length; i++) {
        const u = i / Math.max(1, colors.length - 1)
        const c = colors[i]
        const edge = Math.min(1, 10 * u, 10 * (1 - u))
        lip.addColorStop(u, Qt.rgba(c.r, c.g, c.b, edge * edge * (3 - 2 * edge)))
      }
      function hash(n) {
        const raw = Math.sin(n * 127.1 + 31.7) * 43758.5453
        return raw - Math.floor(raw)
      }
      function noise(x) {
        const n = Math.floor(x), f = x - n, t = f * f * (3 - 2 * f)
        return hash(n) * (1 - t) + hash(n + 1) * t - 0.5
      }
      const steps = Math.max(72, Math.min(224, Math.ceil(width / 5.5)))
      const points = []
      for (let i = 0; i <= steps; i++) {
        const px = width * i / steps
        const x = (px - root.targetCenterX) / (width * (0.83 + 0.24 * root.bass)) + 0.5
        const fold = 0.25 + 0.16 * root.mid - 0.062 * Math.cos((x - 0.5) * 11.7)
                   + 0.065 * Math.cos(time + 15.4 * x)
                   + 0.038 * Math.sin(28 * x - time * 0.65) + 0.023 * Math.sin(47 * x + time * 0.47)
        const billow = noise(x * 10 + time * 0.16) + 0.32 * noise(x * 23 - time * 0.23)
        const detail = noise(x * 45 + time * 0.10) + 0.24 * noise(x * 99 - time * 0.15)
        const blend = Math.min(1, Math.max(0, (Math.abs(x - 0.5) - 0.042) / 0.163))
        const center = 1 - blend * blend * (3 - 2 * blend)
        const trough = (x - 0.467 - 0.012 * Math.sin(time * 0.3)) / 0.079
        const spine = 0.195 + 0.16 * root.mid + 0.122 * (1 - Math.exp(-trough * trough))
                    + 0.018 * Math.sin((x - 0.51) * 62 - time * 0.29)
                    + 0.006 * Math.sin((x - 0.49) * 109 + time * 0.52)
        const near = height - cH * ((1 - 0.95 * center) * (fold + 0.21 * billow + 0.046 * detail)
                                   + 0.95 * center * spine)
        const left = (x - 0.28 - 0.018 * Math.sin(time * 0.29 + 1.2)) / 0.14
        const right = (x - 0.70 - 0.018 * Math.sin(time * 0.29 + 3.7)) / 0.13
        const lobes = Math.exp(-left * left) + Math.exp(-right * right)
        const veil = lobes * Math.max(0, 0.55 + 1.44 * noise(x * 15 - time * 0.08))
        const far = near - cH * (0.026 + 0.27 * lobes + 0.21 * noise(x * 11 + 6 + time * 0.14)
                                   + 0.070 * noise(x * 29 - time * 0.17) + 0.11 * billow)
        const curl = near - cH * (0.022 + 0.026 * Math.sin((x - 0.48) * 49 + time * 0.28))
        points.push({x: px, near, center, curl,
          far, veil, branch: far - cH * (0.035 + 0.084 * lobes + 0.10 * noise(x * 15 + time * 0.09)),
          below: near + cH * (0.075 + 0.12 * noise(x * 8 - time * 0.13))})
      }
      if (isImageLoaded(dustUrl)) {
        // Register each part of the monochrome dust study to the moving
        // bank. Local shear lets adjacent fragments meet along their edges.
        const span = cH * 0.62
        ctx.globalAlpha = strength * 0.81
        for (let i = 0; i < steps; i += 2) {
          const j = Math.min(i + 2, steps), a = points[i], b = points[j]
          const dx = b.x - a.x
          ctx.setTransform(1, (b.near - a.near) / dx, 0, 1, a.x, a.near)
          ctx.drawImage(dustUrl, 727 * i / steps, 0, 727 * (j - i) / steps, 140,
                        0, -0.65 * span, dx + 0.1, span)
        }
        ctx.resetTransform()
        ctx.globalAlpha = 1
        ctx.globalCompositeOperation = "source-in"
        ctx.fillStyle = lip
        ctx.fillRect(0, 0, width, height)
        ctx.globalCompositeOperation = "source-over"
      }
      // Overlapping smoke puffs provide a soft volume below the delicate
      // ridges. Their centers follow the cloud, so the haze and crest move
      // together even at a compact stage size.
      for (let j = 0; j < 133; j++) {
        const u = (j + 0.5) / 133
        const p = points[Math.round(u * steps)]
        const size = 0.065 + 0.15 * hash(j + 47)
        const r = Math.max(5, cH * size)
        const depth = hash(j + 33)
        const cy = p.far * depth + p.near * (1 - depth) + (hash(j + 3) - 0.54) * cH * 0.19
        const c = pigments[Math.min(pigments.length - 1, Math.floor(u * pigments.length))]
        const side = Math.min(1, 11 * u, 11 * (1 - u))
        const fog = ctx.createRadialGradient(p.x, cy, 0, p.x, cy, r)
        fog.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.23))
        fog.addColorStop(0.42, Qt.rgba(c.r, c.g, c.b, 0.12))
        fog.addColorStop(1, Qt.rgba(c.r, c.g, c.b, 0))
        ctx.globalAlpha = strength * side * (0.47 + 0.75 * p.veil) * (0.48 + 0.50 * hash(j + 203)) * (1 - 0.31 * p.center)
        ctx.fillStyle = fog
        ctx.fillRect(p.x - r, cy - r, 2 * r, 2 * r)
      }
      // Taper both sides of each sheet. The openings between these folds
      // preserve the dark lanes when the scene is drawn over bright artwork.
      function sheet(key, thickness, opacity) {
        ctx.beginPath()
        for (let i = 0; i <= steps; i++) {
          const p = points[i], u = i / steps
          const taper = (0.42 + 0.29 * Math.sin(u * 18 + time) + 0.31 * noise(u * 17 + time * 0.09))
                      * (key === "near" ? 1 - 0.32 * p.center : (key === "curl" ? p.center : p.veil))
          const y = p[key] - cH * thickness * taper
          if (!i) ctx.moveTo(p.x, y)
          else ctx.lineTo(p.x, y)
        }
        for (let i = steps; i >= 0; i--) {
          const p = points[i], u = i / steps
          const taper = (0.35 + 0.28 * Math.sin(u * 9 - time) + 0.3 * noise(u * 23 + 4))
                      * (key === "near" ? 1 - 0.32 * p.center : (key === "curl" ? p.center : p.veil))
          ctx.lineTo(p.x, p[key] + cH * thickness * taper)
        }
        ctx.closePath()
        ctx.fillStyle = lip
        ctx.globalAlpha = strength * opacity
        ctx.fill()
      }
      sheet("branch", 0.066, 0.12)
      sheet("branch", 0.025, 0.15)
      sheet("far", 0.12, 0.15)
      sheet("far", 0.065, 0.15)
      sheet("far", 0.023, 0.22)
      sheet("below", 0.067, 0.047)
      sheet("below", 0.027, 0.070)
      sheet("near", 0.117, 0.075)
      sheet("near", 0.062, 0.135)
      sheet("near", 0.034, 0.205)
      sheet("near", 0.015, 0.46)
      sheet("curl", 0.012, 0.30)
      // Short strands gather in some folds and vanish in others. Each one
      // follows the bank between two local points and tapers at both ends.
      ctx.fillStyle = lip
      for (let j = 0; j < 124; j++) {
        const a = Math.floor(hash(j + 312) * (steps - 3))
        const b = Math.min(steps, a + 2 + Math.floor((0.012 + 0.063 * hash(j + 85)) * steps))
        const near = points[a], far = points[b]
        const key = j % 3 === 0 ? "near" : (j % 3 === 1 ? "far" : "branch")
        const drift = (hash(j + 129) - 0.55) * cH * 0.28
        const start = near[key] + drift, end = far[key] + drift * 0.4
        const bow = (hash(j + 61) - 0.62) * cH * 0.135
        const arc = points[(a + b) >> 1][key] + 0.8 * drift + bow
        const thick = cH * (0.0015 + 0.011 * hash(j + 19))
        ctx.globalAlpha = strength * (0.045 + 0.16 * hash(j + 17)) * (key === "near" ? 1 : near.veil)
        ctx.beginPath()
        ctx.moveTo(near.x, start)
        ctx.quadraticCurveTo((near.x + far.x) / 2, arc - thick, far.x, end)
        ctx.quadraticCurveTo((near.x + far.x) / 2, arc + thick, near.x, start)
        ctx.fill()
      }
      // Pinpoint stars sit behind the cloud, with stable positions and intensity.
      const count = Math.max(24, Math.min(100, Math.ceil(width / 11)))
      for (let i = 0; i < count; i++) {
        const u = hash(i + 13), altitude = 0.10 + 0.91 * hash(i + 137)
        const point = points[Math.round(u * steps)]
        const y = height - cH * altitude
        const seed = hash(i + 257), radius = 0.48 + 0.70 * seed * seed
        const core = Math.exp(-Math.pow((u - 0.5) / 0.18, 2))
        if (seed < 0.22 + 0.41 * core) continue
        const clear = Math.min(1, Math.abs(point.near - y) / (0.17 * cH))
        const edge = Math.min(1, 12 * u, 12 * (1 - u))
        ctx.fillStyle = colors[Math.min(colors.length - 1, Math.floor(u * colors.length))]
        ctx.globalAlpha = strength * (0.26 + 0.49 * seed * seed) * (0.5 + 0.5 * clear) * edge * (1 - 0.7 * core)
        ctx.beginPath()
        const ry = radius * (1.0 + 0.42 * root.high)
        ctx.ellipse(width * u - radius, y - ry, 2 * radius, 2 * ry)
        ctx.fill()
      }
    }
  }
}
