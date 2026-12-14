pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  required property var paletteTexture

  required property var levels
  required property var peaks
  required property var litTones
  required property var tones
  required property var heightLimit
  required property real centerHeight
  required property color mid
  required property bool playing
  required property bool showPeaks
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
  readonly property int bands: Math.min(levels.length, tones.length)
  readonly property real floorY: height - (lyricsBelow ? 2 : Math.min(height * 0.18, Commons.Style.space(54)))
  readonly property real pitch: width / Math.max(1, bands)
  readonly property var b32: visible && !software ? Api.downsampleBands(levels, 32, 0.42) : []
  readonly property var p32: visible && !software ? Api.downsampleBands(peaks, 32, 0.72) : []

  function vec4At(arr, q) {
    const i = q * 4
    return Qt.vector4d(arr[i] || 0, arr[i + 1] || 0, arr[i + 2] || 0, arr[i + 3] || 0)
  }

  ShaderEffect {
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
      var average = (levels[Math.max(0, i - 1)] + 2 * levels[i] + levels[Math.min(bands - 1, i + 1)]) / 4
      points.push(floorY - Math.max(2, (headroom[i] || 0) * average * 0.88))
    }
    return points
  }

  Canvas {
    anchors.fill: parent
    visible: root.software && root.visible
    property var points: root.envelope
    property var colors: root.litTones
    onPointsChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!points.length) return
      const brush = Api.paletteBrush(ctx, colors, 0, width)
      const floor = root.floorY
      ctx.beginPath()
      ctx.moveTo(0, points[0])
      for (let i = 0; i < points.length; i++) {
        const next = points[Math.min(i + 1, points.length - 1)]
        ctx.quadraticCurveTo((i + 0.5) * root.pitch, points[i], (i + 1) * root.pitch, (points[i] + next) / 2)
      }
      ctx.strokeStyle = brush
      ctx.globalAlpha = root.playing ? 0.49 : 0.20
      ctx.stroke()
      ctx.lineTo(width, floor)
      ctx.lineTo(0, floor)
      ctx.closePath()
      ctx.fillStyle = brush
      ctx.globalAlpha = root.playing ? 0.13 : 0.07
      ctx.fill()
      ctx.globalAlpha = root.playing ? 0.51 : 0.20
      ctx.fillRect(0, floor + 1, width, 1)
    }
  }

  Repeater {
    model: root.software ? root.bands : 0

    Item {
      id: band
      required property int index
      readonly property color tone: root.tones[index] || root.mid
      readonly property color rim: root.litTones[index] || tone
      readonly property real level: root.levels[index] || 0.03
      readonly property real limit: root.headroom[index] || 0
      readonly property real stemHeight: Math.max(2, limit * level)
      readonly property real peakHeight: limit * (root.peaks[index] || level)

      x: (index + 0.5) * root.pitch - width / 2
      width: Math.max(1, root.pitch * (0.15 + level * 0.14))
      height: root.height
      opacity: Math.min(1, (index + 2) / 2.5, (root.bands + 1 - index) / 2.5)

      Rectangle {
        width: parent.width
        height: band.stemHeight
        y: root.floorY - height + 1
        opacity: root.playing ? 1 : 0.27
        gradient: Gradient {
          GradientStop { position: 0; color: band.rim }
          GradientStop { position: 0.44; color: Commons.Util.alpha(Qt.tint(band.tone, Commons.Util.alpha(band.rim, 0.50)), 0.85) }
          GradientStop { position: 1; color: Commons.Util.alpha(band.tone, 0.10) }
        }
      }

      Rectangle {
        width: parent.width
        height: Math.max(0, Math.min(root.height - root.floorY - 4, band.stemHeight * 0.12))
        y: root.floorY + 3
        opacity: 0.20 * Math.min(1, band.level * 1.65)
        gradient: Gradient {
          GradientStop { position: 0; color: band.rim }
          GradientStop { position: 1; color: Commons.Util.alpha(band.tone, 0) }
        }
      }

      Rectangle {
        width: parent.width
        height: Math.max(1, width * 0.35)
        y: Math.max(2, root.floorY - band.peakHeight)
        visible: root.showPeaks && band.peakHeight - band.stemHeight > 6 && band.level > 0.1
        color: Commons.Util.alpha(band.rim, 0.85)
      }
    }
  }

}
