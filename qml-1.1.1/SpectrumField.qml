pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  property var glintTones: litTones
  required property var paletteTexture

  required property var levels
  required property var peaks
  required property var litTones
  required property var tones
  required property var heightLimit
  required property real centerHeight
  required property color mid
  required property bool playing
  property bool lyricsBelow: false
  property real protectedCenterX: width / 2
  property real protectedWidth: 0
  property real targetCenterX: width / 2
  property real phase: 0
  property real flash: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real bass: 0
  property real highLevel: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || driveShader.status === ShaderEffect.Error || paletteTexture?.status === Image.Error
    || glassTexture.status === Image.Error
  readonly property int bands: b32.length
  readonly property real floorY: centerHeight >= height - 0.5 ? height * 0.60 : height - (lyricsBelow ? Math.min(height * 0.07, Commons.Style.space(20)) : Math.min(height * 0.18, Commons.Style.space(54)))
  readonly property real pitch: width / Math.max(1, bands)
  // The software falloff matches the level curve in spectrum.frag.
  function downsample(values, weight) {
    const result = Api.downsampleBands(values, 32, weight)
    return software ? result.map(v => v * (1.24 - 0.24 * v)) : result
  }
  readonly property var b32: visible ? downsample(levels, 0.42) : []
  readonly property var p32: visible ? downsample(peaks, 0.72) : []

  function vec4At(arr, q) {
    const i = q * 4
    return Qt.vector4d(arr[i] || 0, arr[i + 1] || 0, arr[i + 2] || 0, arr[i + 3] || 0)
  }

  Image {
    id: glassTexture
    source: root.visible && GraphicsInfo.api !== GraphicsInfo.Software ? "meter-glass.png" : ""
    visible: false
    smooth: true
  }

  ShaderEffect {
    id: driveShader
    objectName: "spectrumShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.floorY)
    readonly property vector4d motion: Qt.vector4d(root.targetCenterX, root.phase,
      root.flash, root.playing ? 1 : 0)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength,
      root.bass, root.highLevel)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence,
      root.vocal, 0)
    readonly property vector4d b0: root.vec4At(root.b32, 0)
    readonly property vector4d b1: root.vec4At(root.b32, 1)
    readonly property vector4d b2: root.vec4At(root.b32, 2)
    readonly property vector4d b3: root.vec4At(root.b32, 3)
    readonly property vector4d b4: root.vec4At(root.b32, 4)
    readonly property vector4d b5: root.vec4At(root.b32, 5)
    readonly property vector4d b6: root.vec4At(root.b32, 6)
    readonly property vector4d b7: root.vec4At(root.b32, 7)
    readonly property vector4d p0: root.vec4At(root.p32, 0)
    readonly property vector4d p1: root.vec4At(root.p32, 1)
    readonly property vector4d p2: root.vec4At(root.p32, 2)
    readonly property vector4d p3: root.vec4At(root.p32, 3)
    readonly property vector4d p4: root.vec4At(root.p32, 4)
    readonly property vector4d p5: root.vec4At(root.p32, 5)
    readonly property vector4d p6: root.vec4At(root.p32, 6)
    readonly property vector4d p7: root.vec4At(root.p32, 7)
    property var glassMap: glassTexture
    property var paletteStrip: root.paletteTexture
    fragmentShader: "spectrum.frag.qsb"
  }

  // Software scene-graph fallback for headless/remote rendering
  readonly property var headroom: {
    if (!software || !visible) return []
    var limits = []
    for (var i = 0; i < bands; i++) {
      var x = (i + 0.5) * pitch
      limits.push(playing ? Math.max(0, Math.min(floorY - 9, heightLimit(x, pitch) * 0.83))
        : centerHeight * 0.23)
    }
    return limits
  }
  readonly property var envelope: {
    if (!software || !visible) return []
    var points = []
    for (var i = 0; i < bands; i++) {
      var average = (b32[Math.max(0, i - 1)] + 2 * b32[i] + b32[Math.min(bands - 1, i + 1)]) / 4
      points.push(floorY - Math.max(2, (headroom[i] || 0) * average * 0.88))
    }
    return points
  }

  Canvas {
    anchors.fill: parent
    visible: root.software && root.visible
    property var points: root.envelope
    property var colors: root.litTones
    property var peaks: root.p32
    onPeaksChanged: if (visible && root.playing) requestPaint()
    onPointsChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!points.length || width <= 0 || height <= 0) return
      const brush = Api.paletteBrush(ctx, colors, 0, width)
      const floor = root.floorY
      ctx.beginPath()
      ctx.moveTo(0, points[0])
      for (let i = 0; i < points.length; i++) {
        const next = points[Math.min(i + 1, points.length - 1)]
        ctx.quadraticCurveTo((i + 0.5) * root.pitch, points[i], (i + 1) * root.pitch, (points[i] + next) / 2)
      }
      ctx.strokeStyle = brush
      ctx.globalAlpha = root.playing ? 0.10 : 0.03
      ctx.stroke()
      ctx.lineTo(width, floor)
      ctx.lineTo(0, floor)
      ctx.closePath()
      ctx.fillStyle = brush
      ctx.globalAlpha = root.playing ? 0.06 : 0.02
      ctx.fill()
      ctx.globalAlpha = root.playing ? 0.10 : 0.03
      ctx.fillRect(0, floor - 2, width, 6)
      ctx.globalAlpha = root.playing ? 0.80 : 0.20
      ctx.fillRect(0, floor + 1, width, 1.5)
      if (!root.playing) return

      // Reuse the envelope pass for light on the floor and on each live
      // peak. Only active bins need a glint or a widening reflection.
      const levels = root.b32, limits = root.headroom
      const pitch = root.pitch, glints = root.glintTones
      const extent = height - floor
      for (let i = 0; i < levels.length; ++i) {
        const level = levels[i]
        if (level < 0.035 || !limits[i]) continue
        const x = (i + 0.5) * pitch
        const tone = colors[i] || root.mid
        const h = Math.min(extent, 8 + limits[i] * level * 0.80)
        if (h > 5) {
          const light = ctx.createLinearGradient(0, floor, 0, floor + h)
          light.addColorStop(0, Commons.Util.alpha(tone, 0.68))
          light.addColorStop(0.38, Commons.Util.alpha(tone, 0.21))
          light.addColorStop(1, Commons.Util.alpha(tone, 0))
          ctx.fillStyle = light
          ctx.globalAlpha = 0.56 + 0.39 * level
          ctx.beginPath()
          ctx.moveTo(x - pitch * 0.25, floor)
          ctx.lineTo(x + pitch * 0.25, floor)
          ctx.lineTo(x + pitch * 0.47, floor + h)
          ctx.lineTo(x - pitch * 0.47, floor + h)
          ctx.closePath()
          ctx.fill()
        }
        const tip = x - pitch * 0.05
        const y = Math.max(2, floor - limits[i] * Math.max(level, peaks[i] || 0))
        const radius = Math.min(18, pitch * 0.57)
        const flare = ctx.createRadialGradient(tip, y, 0, tip, y, radius)
        flare.addColorStop(0, glints[i] || tone)
        flare.addColorStop(0.33, Commons.Util.alpha(tone, 0.30))
        flare.addColorStop(1, Commons.Util.alpha(tone, 0))
        ctx.globalAlpha = 0.67 + 0.33 * level
        ctx.fillStyle = flare
        ctx.fillRect(tip - radius, y - radius, radius * 2, radius * 2)
        ctx.fillRect(tip - radius, y, radius * 2, 1.25)
      }
    }
  }

  Repeater {
    model: root.software ? root.bands : 0

    Item {
      id: band
      required property int index
      readonly property color tone: root.tones[index] || root.mid
      readonly property color rim: root.litTones[index] || tone
      readonly property color glint: root.glintTones[index] || rim
      readonly property real level: root.b32[index] || 0
      readonly property real limit: root.headroom[index] || 0
      readonly property real stemHeight: Math.max(2, limit * level)
      readonly property real peakHeight: limit * (root.p32[index] || level)

      x: (index + 0.5) * root.pitch - width / 2
      width: Math.max(1, root.pitch * (0.47 + level * 0.25))
      height: root.height
      opacity: Math.min(1, (index + 2) / 2.5, (root.bands + 1 - index) / 2.5)

      MeterGlass {
        width: parent.width
        height: band.stemHeight
        y: root.floorY - height
        opacity: root.playing ? 1 : 0.30
        mirrored: band.index >= root.bands / 2
        beveled: true
        pigment: band.tone
        glint: band.glint
      }

      MeterGlass {
        width: parent.width
        height: Math.max(0, Math.min(root.height - root.floorY - 1, band.stemHeight * 0.66))
        y: root.floorY + 1
        mirrored: band.index >= root.bands / 2
        reflected: true
        pigment: band.tone
        glint: band.glint
        opacity: (0.71 + band.level * 0.28) * (root.playing ? 1 : 0.30)
      }

      Rectangle {
        width: parent.width
        height: Math.max(1.4, Math.min(2.4, width * 0.26))
        y: Math.max(2, root.floorY - Math.max(band.peakHeight, band.stemHeight))
        visible: root.playing && band.level > 0.045
        radius: height / 2
        color: band.glint
        Rectangle {
          anchors.centerIn: parent
          width: Math.min(parent.width, 2 * parent.height)
          height: width
          radius: width / 2
          color: Qt.tint(band.glint, "#abffffff")
        }
      }
    }
  }

}
