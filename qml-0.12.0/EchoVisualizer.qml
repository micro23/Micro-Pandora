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
  // Sample every fourth spectrum frame for the history.
  readonly property int framesPerSlice: 4
  property int framesToSlice: 0
  property real progress: 1
  property var history: []
  property var liveLevels: []
  property var slicePeaks: []
  readonly property real bass: Math.max(liveLevels[0] || 0, liveLevels[1] || 0)
  readonly property color horizonTone: tone(Math.floor(bands / 2))

  onRunningChanged: {
    advance.stop()
    history = []
    liveLevels = []
    slicePeaks = []
    progress = 1
    framesToSlice = 0
  }

  function sample(levels) {
    if (!running || !levels.length) return
    const live = []
    const peaks = slicePeaks
    let changed = false
    for (let band = 0; band < bands; ++band) {
      const from = Math.floor(band * levels.length / bands)
      const to = Math.max(from + 1, Math.floor((band + 1) * levels.length / bands))
      let peak = 0
      for (let i = from; i < to; ++i)
        peak = Math.max(peak, levels[i])
      const value = Math.max(0, (peak - 0.07) / 0.93)
      const previous = liveLevels[band] || 0
      const lit = Math.max(value, previous * 0.81 - 0.012)
      live.push(lit)
      peaks[band] = Math.max(peaks[band] || 0, value)
      changed = changed || lit !== previous
    }
    if (changed) liveLevels = live
    if (framesToSlice > 0) {
      framesToSlice--
      return
    }
    framesToSlice = framesPerSlice - 1
    const slice = peaks.map((peak, band) => peak * 0.72 + live[band] * 0.28)
    slicePeaks = []
    const audible = slice.some(value => value > 0.025)

    if (!audible && !history.length) return
    const next = [audible ? slice : null].concat(history.slice(0, depth - 1))
    if (next.some(row => row !== null)) {
      history = next
      advance.stop()
      progress = 0
      advance.start()
    } else {
      history = []
      advance.stop()
      progress = 1
    }
  }

  function tone(band) {
    return tones.length ? tones[Math.min(tones.length - 1, Math.floor(band * tones.length / bands))]
      : Commons.Color.accent
  }

  function sliceHalf(sliceIdx, upperHalf) {
    const row = sliceIdx < 0 ? liveLevels : (history[sliceIdx] || null)
    const packed = Api.downsampleBands(row, 8, 0.3)
    const off = upperHalf ? 4 : 0
    return Qt.vector4d(packed[off], packed[off + 1], packed[off + 2], packed[off + 3])
  }

  NumberAnimation {
    id: advance
    target: root
    property: "progress"
    from: 0
    to: 1
    duration: Commons.Style.duration(67)
    easing.type: Easing.Linear
  }

  ShaderEffect {
    objectName: "echoShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d motion: Qt.vector4d(root.progress, root.phase, root.bass, root.running ? 1 : 0)
    readonly property vector4d wave: Qt.vector4d(root.highLevel, root.flash, root.waveAge, root.beatStrength)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d live0: root.sliceHalf(-1, false)
    readonly property vector4d live1: root.sliceHalf(-1, true)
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
    model: root.software ? root.bands : 0

    Rectangle {
      required property int index
      readonly property real level: root.liveLevels[index] || 0
      x: root.width * (0.323 + (index + 0.5) * 0.354 / root.bands) - width / 2
      width: Math.max(2, root.width * 0.028)
      height: Math.max(1, root.height * (0.013 + level * 0.18))
      y: root.height * 0.147 - height
      color: Qt.lighter(root.tone(index), 1.42)
      opacity: 0.18 + 0.80 * level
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
