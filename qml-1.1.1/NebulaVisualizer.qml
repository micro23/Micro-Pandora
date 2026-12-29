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
  property real kick: 0
  property real voice: 0
  property real treble: 0
  property real beatAge: 1
  property bool immersive: protectedWidth <= 0
  required property vector4d lowerBands
  required property vector4d upperBands

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || driveShader.status === ShaderEffect.Error || paletteTexture?.status === Image.Error
    || dust.status === Image.Error || lattice.status === Image.Error || clouds.status === Image.Error

  Image {
    id: dust
    visible: false
    source: root.visible && GraphicsInfo.api !== GraphicsInfo.Software ? "nebula-dust.png" : ""
    smooth: true
  }

  Image {
    id: lattice
    visible: false
    source: root.visible && GraphicsInfo.api !== GraphicsInfo.Software ? "nebula-noise.png" : ""
    smooth: true
  }
  Image {
    id: clouds
    visible: false
    source: root.visible && GraphicsInfo.api !== GraphicsInfo.Software ? "nebula-cloud.png" : ""
    smooth: true
  }

  ShaderEffect {
    id: driveShader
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
    readonly property real immersive: root.immersive ? 1 : 0
    readonly property vector4d nebulaAttacks: Qt.vector4d(root.kick, root.voice, root.treble, root.beatAge)
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    property var paletteStrip: root.paletteTexture
    property var noiseMap: lattice
    property var dustMap: dust
    property var cloudMap: clouds
    fragmentShader: "nebula-cloud.frag.qsb"
  }

  // Software paints the same main crest, distant vapor layers and pinprick stars.
  Canvas {
    visible: root.software && root.visible && width > 0 && height > 0
    anchors.fill: parent
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) { loadImage(cloudUrl); requestPaint() }
    property vector3d drive: Qt.vector3d(root.bass, root.mid, root.high)
    property real phase: root.phase
    onPhaseChanged: if (visible) requestPaint()
    property bool playing: root.playing
    onPlayingChanged: if (visible) requestPaint()
    property var colors: root.litTones
    property var pigments: root.tones
    onPigmentsChanged: if (visible) requestPaint()
    readonly property url cloudUrl: Qt.resolvedUrl("nebula-cloud.png")
    property vector4d beatDrive: Qt.vector4d(root.kick, root.voice, root.treble, root.beatAge)
    property vector4d lowInput: root.lowerBands
    property vector4d highInput: root.upperBands
    property vector3d logicalGeometry: Qt.vector3d(root.protectedCenterX, root.protectedWidth, root.centerHeight)
    property bool immersive: root.immersive
    onImmersiveChanged: if (visible) requestPaint()
    onLogicalGeometryChanged: if (visible) requestPaint()
    onBeatDriveChanged: if (visible) requestPaint()
    onLowInputChanged: if (visible) requestPaint()
    onHighInputChanged: if (visible) requestPaint()
    Component.onCompleted: if (visible) loadImage(cloudUrl)
    onImageLoaded: requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!colors.length) return
      const low = playing ? unit(drive.x) : 0
      const mid = playing ? unit(drive.y) : 0
      const high = playing ? unit(drive.z) : 0
      const kick = playing ? unit(beatDrive.x) : 0
      const age = unit(beatDrive.w)
      const time = phase * 0.21
      const strength = playing ? 1 : 0.41
      const cH = Math.max(1, immersive ? height * 0.92 : Math.min(height * 0.76, logicalGeometry.z * 1.76))
      const body = 0.62 + 0.36 * low + 0.22 * mid
      function unit(x) { return Math.max(0, Math.min(1, x)) }
      function smooth(x) { const c = unit(x); return c * c * (3 - 2 * c) }
      const bands = [lowInput.x, lowInput.y, lowInput.z, lowInput.w,
                     highInput.x, highInput.y, highInput.z, highInput.w]
      function audioAt(u) {
        const f = Math.min(6.999, 7 * u), i = Math.floor(f), m = smooth(f - i)
        return playing ? unit(1.48 * (bands[i] * (1 - m) + bands[i + 1] * m)) : 0
      }
      const lip = ctx.createLinearGradient(0, 0, width, 0)
      const glint = kick > 0.05 ? ctx.createLinearGradient(0, 0, width, 0) : lip
      for (let i = 0; i < colors.length; i++) {
        const u = i / Math.max(1, colors.length - 1)
        const shine = colors[i]
        const ink = pigments[Math.min(i, pigments.length - 1)] || shine
        const gain = .65 / Math.max(.20, ink.r, ink.g, ink.b)
        const c = Qt.rgba(ink.r*gain + shine.r*.34,
                          ink.g*gain + shine.g*.34, ink.b*gain + shine.b*.34, 1)
        const edge = Math.min(1, 10 * u, 10 * (1 - u))
        const alpha = edge * edge * (3 - 2 * edge)
        lip.addColorStop(u, Qt.rgba(c.r, c.g, c.b, alpha))
        if (glint !== lip) glint.addColorStop(u, Qt.rgba(
          c.r + (1 - c.r) * 0.45, c.g + (1 - c.g) * 0.45, c.b + (1 - c.b) * 0.45, alpha))
      }
      function hash(n) {
        const raw = Math.sin(n * 127.1 + 31.7) * 43758.5453
        return raw - Math.floor(raw)
      }
      function noise(x) {
        const n = Math.floor(x), f = x - n, t = f * f * (3 - 2 * f)
        return hash(n) * (1 - t) + hash(n + 1) * t - 0.5
      }
      const steps = Math.max(72, Math.min(192, Math.ceil(width / 6)))
      const points = []
      for (let i = 0; i <= steps; i++) {
        const u = i / steps, px = width * u, x = u - 0.5
        const mask = logicalGeometry.y > 0 && !immersive ?
          1 - smooth((Math.abs(px - logicalGeometry.x) - logicalGeometry.y * 0.25) /
                      (logicalGeometry.y * 0.49 + 1)) : 0
        const span = Math.max(1, cH * (1 - mask) + logicalGeometry.z * 1.21 * mask)
        const note = audioAt(u)
        const offset = (Math.abs(x) - (0.04 + 0.49 * age)) / 0.118
        const pressure = kick * (1 - age) * Math.exp(-offset * offset)
        // In open space two independent currents meet near the center.
        // The compact route keeps the original geometry clear of metadata.
        const lift = immersive ? .48 + .29 * x + .14 * Math.sin(x*8 - time*.48)
                   + .055 * Math.cos(x*16 - time*.34) + .07*note + .05*pressure
                   : 0.345 + 0.09 * Math.sin(13.6 * x - time * 0.67)
                   + 0.051 * Math.cos(28 * x + time * 0.44)
                   + 0.019 * Math.sin(56 * x - time * 0.38)
                   + 0.145 * low + 0.235 * note + 0.122 * pressure
        const roll = noise(x * 12 + time * 0.19)
        const rag = noise(x * 32 - time * 0.22)
        const coil = noise(x * 71 + time * 0.09)
        const near = height - span * (lift - 0.10 * roll - 0.043 * rag - 0.012 * coil)
        const plume = Math.pow(0.52 + 0.48 * Math.sin(25 * x + time * 0.46 + roll * 2), 3.2)
        // Slow the distant current independently of the near crest. Reuse
        // the existing roll field so the extra depth costs no new noise pass.
        const far = immersive ? height - span * (.52 - x*.52 + .14*Math.sin(x*11 + time*.26 + .19*roll)
                    + .06*mid - .08*rag + .064*plume - .055*note)
                    : near - span * (0.092 + 0.129 * plume + 0.115 * mid + 0.065 * note + 0.056 * roll)
        const power = unit(0.80 * note + 0.55 * kick + 0.20 * low)
        points.push({x: px, near, span, power,
          center: Math.exp(-x * x / 0.0324), curl: near - span * (0.047 + 0.024 * rag),
          far, veil: 0.36 + 0.54 * plume + 0.10 * power,
          branch: far - span * (0.058 + 0.041 * rag + (immersive ? .074*Math.sin(18*x-time*.7) : 0)),
          below: near + span * (0.073 + 0.031 * coil + (immersive ? .085*Math.cos(13*x+time*.4) : 0))})
      }
      if (isImageLoaded(cloudUrl)) {
        // Shear overlapping columns of the same continuous density atlas with
        // the animated crest. Tint only the resulting alpha with the palette.
        for (let i = 0; i < steps; i += 2) {
          const j = Math.min(i + 2, steps), a = points[i], b = points[j]
          const dx = b.x - a.x
          const size = body * 1.22 * (a.span + b.span) / 2
          ctx.globalAlpha = strength * (0.50 + 0.24 * (a.power + b.power) / 2)
          ctx.setTransform(1, (b.near - a.near) / dx, 0, 1, a.x, a.near)
          ctx.drawImage(cloudUrl, 960 * i / steps, 0, 960 * (j - i) / steps, 512,
                        0, -size * 0.5, dx + 1.05, size)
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
      const puffs = Math.max(24, Math.min(80, Math.ceil(width / 12)))
      for (let j = 0; j < puffs; j++) {
        const u = (j + 0.5) / puffs
        const p = points[Math.round(u * steps)]
        const size = 0.065 + 0.15 * hash(j + 47)
        const r = Math.max(5, p.span * size * (0.86 + 0.28 * p.power))
        const depth = hash(j + 33)
        const cy = p.far * depth + p.near * (1 - depth) + (hash(j + 3) - 0.54) * p.span * 0.19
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
      function sheet(key, thickness, opacity, pigment = lip) {
        ctx.beginPath()
        for (let i = 0; i <= steps; i++) {
          const p = points[i], u = i / steps
          const taper = (0.42 + 0.29 * Math.sin(u * 18 + time) + 0.31 * noise(u * 17 + time * 0.09))
                      * (key === "near" ? 1 - 0.32 * p.center : (key === "curl" ? p.center : p.veil))
          const y = p[key] - p.span * thickness * taper * (0.84 + 0.30 * p.power)
          if (!i) ctx.moveTo(p.x, y)
          else ctx.lineTo(p.x, y)
        }
        for (let i = steps; i >= 0; i--) {
          const p = points[i], u = i / steps
          const taper = (0.35 + 0.28 * Math.sin(u * 9 - time) + 0.3 * noise(u * 23 + 4))
                      * (key === "near" ? 1 - 0.32 * p.center : (key === "curl" ? p.center : p.veil))
          ctx.lineTo(p.x, p[key] + p.span * thickness * taper * (0.84 + 0.30 * p.power))
        }
        ctx.closePath()
        ctx.fillStyle = pigment
        ctx.globalAlpha = strength * opacity
        ctx.fill()
      }
      sheet("branch", 0.066, 0.12)
      sheet("branch", 0.025, 0.15)
      sheet("far", 0.12, 0.15)
      sheet("far", 0.065, 0.15)
      sheet("far", 0.023, immersive ? .45 : .22)
      sheet("below", 0.067, 0.047)
      sheet("below", 0.027, 0.070)
      sheet("near", 0.117, 0.075)
      sheet("near", 0.062, 0.135)
      sheet("near", 0.034, 0.205)
      sheet("near", 0.013 + 0.003 * low, 0.43 + 0.28 * kick + 0.11 * low)
      sheet("curl", 0.012, 0.46)
      if (kick > 0.05) sheet("near", 0.004 + 0.002 * high, 0.54 * kick, glint)
      // Short strands gather in some folds and vanish in others. Each one
      // follows the bank between two local points and tapers at both ends.
      ctx.fillStyle = lip
      for (let j = 0; j < Math.min(100, steps / 2); j++) {
        const a = Math.floor(hash(j + 312) * (steps - 3))
        const b = Math.min(steps, a + 2 + Math.floor((0.012 + 0.063 * hash(j + 85)) * steps))
        const near = points[a], far = points[b]
        const key = j % 3 === 0 ? "near" : (j % 3 === 1 ? "far" : "branch")
        const drift = (hash(j + 129) - 0.55) * cH * 0.28
        const start = near[key] + drift, end = far[key] + drift * 0.4
        const bow = (hash(j + 61) - 0.62) * cH * 0.135
        const arc = points[(a + b) >> 1][key] + 0.8 * drift + bow
        const thick = cH * (0.0015 + 0.011 * hash(j + 19))
        ctx.globalAlpha = strength * (0.045 + 0.16 * hash(j + 17)) *
          (key === "near" ? 0.55 + 0.60 * near.power + 0.13 * unit(beatDrive.y) : near.veil)
        ctx.beginPath()
        ctx.moveTo(near.x, start)
        ctx.quadraticCurveTo((near.x + far.x) / 2, arc - thick, far.x, end)
        ctx.quadraticCurveTo((near.x + far.x) / 2, arc + thick, near.x, start)
        ctx.fill()
      }
      // Pinpoint stars sit behind the cloud, with stable positions and intensity.
      const count = immersive ? Math.max(24, Math.min(100, Math.ceil(width / 11))) : 0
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
        const ry = radius * (1.0 + 0.42 * high + 0.10 * unit(beatDrive.z))
        ctx.ellipse(width * u - radius, y - ry, 2 * radius, 2 * ry)
        ctx.fill()
      }
      // The software target has hard item bounds; remove a visible edge on
      // unusually loud peaks without taking their motion away.
      const edgeFade = ctx.createLinearGradient(0, 0, 0, height)
      edgeFade.addColorStop(0, "transparent")
      edgeFade.addColorStop(0.14, "white")
      edgeFade.addColorStop(0.92, "white")
      edgeFade.addColorStop(1, "transparent")
      ctx.globalAlpha = 1
      ctx.globalCompositeOperation = "destination-in"
      ctx.fillStyle = edgeFade
      ctx.fillRect(0, 0, width, height)
      ctx.globalCompositeOperation = "source-over"
    }
  }
}
