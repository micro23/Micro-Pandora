pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  required property var paletteTexture
  objectName: "echoVisualizer"

  required property var pillarTones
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
  readonly property int bands: 16
  readonly property int rearBands: 32
  readonly property real crownWidth: width * 0.78
  readonly property real horizonY: height * 0.29
  readonly property int depth: 7
  readonly property real sliceSeconds: 0.095
  property real skyPad: height * 0.26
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
    rearLevels = Api.downsampleBands(levels, rearBands, 0.85)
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

  function group(values, offset) {
    if (!values || !values.length) return Qt.vector4d(0, 0, 0, 0)
    return Qt.vector4d(values[offset], values[offset + 1], values[offset + 2], values[offset + 3])
  }

  function tone(band) {
    return tones.length ? tones[Math.min(tones.length - 1, Math.floor(band * tones.length / bands))]
      : Commons.Color.accent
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
    readonly property vector4d rear0: root.group(root.rearLevels, 0)
    readonly property vector4d rear1: root.group(root.rearLevels, 4)
    readonly property vector4d rear2: root.group(root.rearLevels, 8)
    readonly property vector4d rear3: root.group(root.rearLevels, 12)
    readonly property vector4d rear4: root.group(root.rearLevels, 16)
    readonly property vector4d rear5: root.group(root.rearLevels, 20)
    readonly property vector4d rear6: root.group(root.rearLevels, 24)
    readonly property vector4d rear7: root.group(root.rearLevels, 28)
    readonly property vector4d s0a: root.group(root.history[0], 0)
    readonly property vector4d s0b: root.group(root.history[0], 4)
    readonly property vector4d s0c: root.group(root.history[0], 8)
    readonly property vector4d s0d: root.group(root.history[0], 12)
    readonly property vector4d s1a: root.group(root.history[1], 0)
    readonly property vector4d s1b: root.group(root.history[1], 4)
    readonly property vector4d s1c: root.group(root.history[1], 8)
    readonly property vector4d s1d: root.group(root.history[1], 12)
    readonly property vector4d s2a: root.group(root.history[2], 0)
    readonly property vector4d s2b: root.group(root.history[2], 4)
    readonly property vector4d s2c: root.group(root.history[2], 8)
    readonly property vector4d s2d: root.group(root.history[2], 12)
    readonly property vector4d s3a: root.group(root.history[3], 0)
    readonly property vector4d s3b: root.group(root.history[3], 4)
    readonly property vector4d s3c: root.group(root.history[3], 8)
    readonly property vector4d s3d: root.group(root.history[3], 12)
    readonly property vector4d s4a: root.group(root.history[4], 0)
    readonly property vector4d s4b: root.group(root.history[4], 4)
    readonly property vector4d s4c: root.group(root.history[4], 8)
    readonly property vector4d s4d: root.group(root.history[4], 12)
    readonly property vector4d s5a: root.group(root.history[5], 0)
    readonly property vector4d s5b: root.group(root.history[5], 4)
    readonly property vector4d s5c: root.group(root.history[5], 8)
    readonly property vector4d s5d: root.group(root.history[5], 12)
    readonly property vector4d s6a: root.group(root.history[6], 0)
    readonly property vector4d s6b: root.group(root.history[6], 4)
    readonly property vector4d s6c: root.group(root.history[6], 8)
    readonly property vector4d s6d: root.group(root.history[6], 12)
    property var paletteStrip: root.paletteTexture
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
      PathSvg { path: "M 32 29 L 3 94 M 39 29 L 22 94 M 46 29 L 41 94 M 54 29 L 59 94 M 61 29 L 78 94 M 68 29 L 97 94" }
    }
  }

  Rectangle {
    visible: root.software
    x: (root.width - root.crownWidth) / 2
    y: root.horizonY - height / 2
    width: root.crownWidth
    height: Math.max(1, root.height * 0.018)
    color: "transparent"
    opacity: 0.38 + root.bass * 0.55
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.24; color: root.tone(0) }
      GradientStop { position: 0.50; color: root.horizonTone }
      GradientStop { position: 0.76; color: root.tone(root.bands - 1) }
      GradientStop { position: 1; color: "transparent" }
    }
  }

  Repeater {
    model: root.software ? root.rearBands : 0

    Rectangle {
      required property int index
      readonly property real level: root.rearLevels[index] || 0
      x: (root.width - root.crownWidth) / 2 + (index + 0.5) * root.crownWidth / root.rearBands - width / 2
      width: Math.max(2, root.crownWidth / root.rearBands * 0.60)
      height: 1 + Math.max(0, root.horizonY + root.skyPad - 3) * level * (2 - level)
      y: root.horizonY - height
      color: root.pillarTones[index]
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
      y: root.horizonY + root.height * (0.04 + 0.60 * perspective) - height / 2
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
            GradientStop { position: 0; color: tile.tint }
            GradientStop { position: 0.32; color: tile.tint }
            GradientStop { position: 1; color: Commons.Util.alpha(tile.tint, 0.28) }
          }
        }
      }
    }
  }
}
