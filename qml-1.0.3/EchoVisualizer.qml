pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  objectName: "echoVisualizer"

  required property var tones
  required property bool running
  property real phase: 0
  property real flash: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real highLevel: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property int bands: 10
  readonly property int depth: 7
  readonly property real sliceSeconds: 0.095
  readonly property real skyPad: height * 0.14
  property real progress: 0
  property var history: []
  property var rearLevels: []
  property var slicePeaks: []
  readonly property real bass: Math.max(rearLevels[0] || 0, rearLevels[1] || 0, rearLevels[2] || 0)
  readonly property color horizonTone: tone(Math.floor(bands / 2))

  onRunningChanged: {
    history = []
    rearLevels = []
    slicePeaks = []
    progress = 0
  }

  function sample(levels, elapsed) {
    if (!running || !levels.length) return
    rearLevels = Api.downsampleBands(levels, 16, 0.85)
    const live = Api.downsampleBands(levels, bands, 1)
    for (let i = 0; i < bands; ++i)
      slicePeaks[i] = Math.max(slicePeaks[i] || 0, live[i])
    const next = progress + elapsed / sliceSeconds
    if (next < 1) {
      progress = next
      return
    }
    progress = next - 1
    const slice = slicePeaks.map((peak, i) => peak * 0.72 + live[i] * 0.28)
    slicePeaks = []
    const audible = slice.some(value => value > 0.015)
    if (!audible && !history.length) return
    const rows = [audible ? slice : null].concat(history.slice(0, depth - 1))
    history = rows.some(row => row !== null) ? rows : []
  }

  function rearGroup(i) {
    return Qt.vector4d(rearLevels[i] || 0, rearLevels[i + 1] || 0,
      rearLevels[i + 2] || 0, rearLevels[i + 3] || 0)
  }

  function tone(band) {
    return tones.length ? tones[Math.min(tones.length - 1, Math.floor(band * tones.length / bands))]
      : Commons.Color.accent
  }

  function sliceHalf(sliceIdx, upperHalf) {
    const row = history[sliceIdx] || null
    const packed = Api.downsampleBands(row, 8, 0.3)
    const off = upperHalf ? 4 : 0
    return Qt.vector4d(packed[off], packed[off + 1], packed[off + 2], packed[off + 3])
  }

  ShaderEffect {
    objectName: "echoShader"
    anchors.fill: parent
    anchors.topMargin: -root.skyPad
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, root.height)
    readonly property real skyPad: root.skyPad
    readonly property vector4d motion: Qt.vector4d(root.progress, root.phase, root.bass, root.running ? 1 : 0)
    readonly property vector4d wave: Qt.vector4d(root.highLevel, root.flash, root.waveAge, root.beatStrength)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d rear0: root.rearGroup(0)
    readonly property vector4d rear1: root.rearGroup(4)
    readonly property vector4d rear2: root.rearGroup(8)
    readonly property vector4d rear3: root.rearGroup(12)
    readonly property vector4d s0a: root.sliceHalf(0, false)
    readonly property vector4d s0b: root.sliceHalf(0, true)
    readonly property vector4d s1a: root.sliceHalf(1, false)
    readonly property vector4d s1b: root.sliceHalf(1, true)
    readonly property vector4d s2a: root.sliceHalf(2, false)
    readonly property vector4d s2b: root.sliceHalf(2, true)
    readonly property vector4d s3a: root.sliceHalf(3, false)
    readonly property vector4d s3b: root.sliceHalf(3, true)
    readonly property vector4d s4a: root.sliceHalf(4, false)
    readonly property vector4d s4b: root.sliceHalf(4, true)
    readonly property vector4d s5a: root.sliceHalf(5, false)
    readonly property vector4d s5b: root.sliceHalf(5, true)
    readonly property vector4d s6a: root.sliceHalf(6, false)
    readonly property vector4d s6b: root.sliceHalf(6, true)
    readonly property color tone0: root.tone(0)
    readonly property color tone1: root.tone(2)
    readonly property color tone2: root.tone(5)
    readonly property color tone3: root.tone(7)
    readonly property color tone4: root.tone(9)
    fragmentShader: "echo.frag.qsb"
  }

  // Software fallback
  Shape {
    id: rails
    visible: root.software
    width: 100
    height: 100
    opacity: root.running ? 0.58 : 0.31
    preferredRendererType: Shape.CurveRenderer
    transform: Scale { xScale: root.width / 100; yScale: root.height / 100 }

    ShapePath {
      strokeWidth: 0.24
      strokeColor: Commons.Util.alpha(root.horizonTone, 0.37)
      fillColor: "transparent"
      PathSvg { path: "M 32 17 L 3 94 M 39 17 L 22 94 M 46 17 L 41 94 M 54 17 L 59 94 M 61 17 L 78 94 M 68 17 L 97 94" }
    }
  }

  Rectangle {
    visible: root.software
    x: root.width * 0.28
    y: root.height * 0.137
    width: root.width * 0.44
    height: Math.max(1, root.height * 0.018)
    color: "transparent"
    opacity: 0.38 + root.bass * 0.55
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.24; color: root.tone(0) }
      GradientStop { position: 0.50; color: Qt.lighter(root.horizonTone, 1.32) }
      GradientStop { position: 0.76; color: root.tone(root.bands - 1) }
      GradientStop { position: 1; color: "transparent" }
    }
  }

  Repeater {
    model: root.software ? 16 : 0

    Rectangle {
      required property int index
      readonly property real level: root.rearLevels[index] || 0
      x: root.width * (0.26 + (index + 0.5) * 0.48 / 16) - width / 2
      width: Math.max(2, root.width * 0.020)
      height: 1 + Math.max(0, root.height * 0.147 + root.skyPad - 3) * level * (2 - level)
      y: root.height * 0.147 - height
      color: Qt.lighter(root.tone(index * root.bands / 16), 1.42)
      opacity: 0.32 + 0.68 * level
      radius: Math.min(2, height / 3)
    }
  }

  Repeater {
    model: root.software ? root.depth : 0

    Item {
      id: trail
      required property int index
      readonly property var slice: root.history[index] || null
      readonly property real distance: (index + root.progress) / root.depth
      readonly property real perspective: distance * distance
      readonly property real pitch: width / root.bands
      width: root.width
      height: Math.max(2, root.height * 0.12)
      transform: Scale {
        origin.x: trail.width / 2
        origin.y: trail.height / 2
        xScale: 0.36 + 0.58 * trail.distance
        yScale: 0.46 + 0.54 * trail.distance
      }
      y: root.height * (0.22 + 0.68 * perspective) - height / 2
      opacity: Math.min(1, (1 - distance) * 6)

      Repeater {
        model: root.bands

        Rectangle {
          id: tile
          required property int index
          readonly property real signalLevel: trail.slice ? trail.slice[index] : 0
          readonly property color tint: root.tone(index)
          anchors.verticalCenter: parent.verticalCenter
          x: (index + 0.5) * trail.pitch - width / 2
          width: trail.pitch * 0.78
          height: trail.height * 0.86
          radius: Math.min(3, height / 4)
          transform: Scale {
            origin.x: tile.width / 2
            origin.y: tile.height / 2
            xScale: 0.36 + tile.signalLevel * 0.64
            yScale: 0.24 + tile.signalLevel * 0.76
          }
          opacity: 0.10 + signalLevel * 0.89
          gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(tile.tint, 1.48) }
            GradientStop { position: 0.32; color: tile.tint }
            GradientStop { position: 1; color: Commons.Util.alpha(tile.tint, 0.28) }
          }
        }
      }
    }
  }
}
