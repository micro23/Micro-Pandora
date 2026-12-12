pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root

  required property var levels
  required property var peaks
  required property var tones
  required property var heightLimit
  required property real centerHeight
  required property color low
  required property color mid
  required property color high
  required property bool playing
  required property bool showPeaks
  property bool lyricsBelow: false
  property var paletteTones: [low, mid, high]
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

  function paletteColor(slot) {
    if (!playing) return root.tones[0] || root.mid
    const arr = paletteTones && paletteTones.length ? paletteTones : [low, mid, high]
    return arr[slot % arr.length]
  }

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
    readonly property color tone0: root.paletteColor(0)
    readonly property color tone1: root.paletteColor(1)
    readonly property color tone2: root.paletteColor(2)
    readonly property color tone3: root.paletteColor(3)
    readonly property color tone4: root.paletteColor(4)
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

  function trace(first, last) {
    var samples = envelope
    var count = samples.length
    last = Math.min(last, count - 1)
    if (count < 2 || last < first) return ""
    var x = pitch * first
    var y = first > 0 ? (samples[first - 1] + samples[first]) / 2 : samples[0]
    var points = ["M", x, y.toFixed(1)]
    for (var i = first; i <= last; i++) {
      var nextY = i < count - 1 ? (samples[i] + samples[i + 1]) / 2 : samples[i]
      points.push("Q", (pitch * (i + 0.5)).toFixed(1), samples[i].toFixed(1),
        (pitch * (i + 1)).toFixed(1), nextY.toFixed(1))
    }
    return points.join(" ")
  }

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    visible: root.software && root.bands > 1

    ShapePath {
      strokeWidth: -1
      fillGradient: LinearGradient {
        x2: root.width
        GradientStop { position: 0; color: Commons.Util.alpha(root.low, 0) }
        GradientStop { position: 0.12; color: Commons.Util.alpha(root.low, root.playing ? 0.15 : 0.07) }
        GradientStop { position: 0.50; color: Commons.Util.alpha(root.mid, root.playing ? 0.11 : 0.06) }
        GradientStop { position: 0.88; color: Commons.Util.alpha(root.high, root.playing ? 0.15 : 0.07) }
        GradientStop { position: 1; color: Commons.Util.alpha(root.high, 0) }
      }
      PathSvg {
        path: {
          var top = root.trace(0, root.bands - 1)
          return top ? top + " L " + root.width + " " + root.floorY + " L 0 " + root.floorY + " Z" : ""
        }
      }
    }

    ShapePath {
      fillColor: "transparent"
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.low, root.playing ? 0.49 : 0.20)
      PathSvg { path: root.trace(0, Math.floor(root.bands * 0.33) - 1) }
    }

    ShapePath {
      fillColor: "transparent"
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.mid, root.playing ? 0.45 : 0.16)
      PathSvg { path: root.trace(Math.floor(root.bands * 0.33), Math.floor(root.bands * 0.67) - 1) }
    }

    ShapePath {
      fillColor: "transparent"
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.high, root.playing ? 0.49 : 0.20)
      PathSvg { path: root.trace(Math.floor(root.bands * 0.67), root.bands - 1) }
    }
  }

  Repeater {
    model: root.software ? root.bands : 0

    Item {
      id: band
      required property int index
      readonly property color tone: root.tones[index] || root.mid
      readonly property real level: root.levels[index] || 0.03
      readonly property real limit: root.headroom[index] || 0
      readonly property real stemHeight: Math.max(2, limit * level)
      readonly property real peakHeight: limit * (root.peaks[index] || level)

      x: (index + 0.5) * root.pitch - width / 2
      width: Math.max(1, root.pitch * (0.15 + level * 0.14))
      height: root.height
      opacity: Math.min(1, (index + 1) / 6, (root.bands - index) / 6)

      Rectangle {
        width: parent.width
        height: band.stemHeight
        y: root.floorY - height + 1
        opacity: root.playing ? 1 : 0.27
        gradient: Gradient {
          GradientStop { position: 0; color: Qt.lighter(band.tone, 1.18 + band.level * 0.19) }
          GradientStop { position: 0.44; color: Commons.Util.alpha(band.tone, 0.71) }
          GradientStop { position: 1; color: Commons.Util.alpha(band.tone, 0.10) }
        }
      }

      Rectangle {
        width: parent.width
        height: Math.max(0, Math.min(root.height - root.floorY - 4, band.stemHeight * 0.12))
        y: root.floorY + 3
        opacity: 0.20 * Math.min(1, band.level * 1.65)
        gradient: Gradient {
          GradientStop { position: 0; color: band.tone }
          GradientStop { position: 1; color: Commons.Util.alpha(band.tone, 0) }
        }
      }

      Rectangle {
        width: parent.width
        height: Math.max(1, width * 0.35)
        y: Math.max(2, root.floorY - band.peakHeight)
        visible: root.showPeaks && band.peakHeight - band.stemHeight > 6 && band.level > 0.1
        color: Commons.Util.alpha(Qt.lighter(band.tone, 1.34), 0.58)
      }
    }
  }

  Rectangle {
    visible: root.software
    width: parent.width
    height: 1
    y: Math.round(root.floorY) + 1
    opacity: root.playing ? 0.51 : 0.20
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: Commons.Util.alpha(root.low, 0) }
      GradientStop { position: 0.13; color: root.low }
      GradientStop { position: 0.50; color: root.mid }
      GradientStop { position: 0.87; color: root.high }
      GradientStop { position: 1; color: Commons.Util.alpha(root.high, 0) }
    }
  }
}
