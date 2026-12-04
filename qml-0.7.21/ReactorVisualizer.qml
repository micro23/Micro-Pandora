pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "reactorVisualizer"

  required property var tones
  required property bool running
  property real bass: 0
  property real mid: 0
  property real high: 0
  property real floor: 0
  property real phase: 0
  property real pulseAge: 1
  property real pulseStrength: 0
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  onRunningChanged: if (!running) {
    bass = 0
    mid = 0
    high = 0
    floor = 0
    pulseAge = 1
    pulseStrength = 0
  }

  function tone(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  function band(levels, start, end) {
    let sum = 0
    let peak = 0
    for (let i = start; i < end; i++) {
      const value = levels[i]
      sum += value
      peak = Math.max(peak, value)
    }
    return Math.max(0, 0.7 * sum / Math.max(1, end - start) + 0.3 * peak - 0.06)
  }

  function sample(levels) {
    if (!running || levels.length < 3) return
    const a = Math.max(1, Math.floor(levels.length * 0.17))
    const b = Math.max(a + 1, Math.floor(levels.length * 0.57))
    const nextBass = band(levels, 0, a)
    const nextMid = band(levels, a, b)
    const nextHigh = band(levels, b, levels.length)
    const attack = nextBass - floor
    if (attack > 0.14 && pulseAge > 0.29) {
      pulseAge = 0
      pulseStrength = Math.min(1, 2.9 * attack)
    }
    floor += (nextBass - floor) * 0.052
    bass = nextBass > bass ? nextBass : Math.max(nextBass, bass * 0.87 - 0.003)
    mid += (nextMid - mid) * 0.35
    high += (nextHigh - high) * 0.45
    if (mid < 0.004) mid = 0
    if (high < 0.004) high = 0
    pulseAge = Math.min(1, pulseAge + 0.024)
    if (bass + mid + high > 0.035 || pulseAge < 1)
      phase = (phase + 0.023 + mid * 0.075) % (Math.PI * 4)
  }

  ShaderEffect {
    objectName: "reactorShader"
    anchors.fill: parent
    visible: !root.software
    readonly property vector4d drive: Qt.vector4d(root.bass, root.mid, root.high, root.phase)
    readonly property vector2d pulse: Qt.vector2d(root.pulseAge, root.pulseStrength)
    readonly property color lowTone: root.tone(0)
    readonly property color highTone: root.tone(3)
    readonly property color coreTone: root.tone(2)
    fragmentShader: "reactor.frag.qsb"
  }

  // The software scene graph does not support ShaderEffect. Keep a small
  // reactive version visible for remote sessions and older drivers.
  Shape {
    visible: root.software
    width: 200
    height: 100
    x: (root.width - width) / 2
    y: (root.height - height) / 2
    transform: Scale {
      origin.x: 100
      origin.y: 50
      xScale: root.width / 200
      yScale: root.height / 100 * (0.66 + root.bass * 0.32)
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(0), 0.48 + root.mid * 0.48)
      fillColor: "transparent"
      PathSvg { path: "M 3 51 C 43 51 43 13 74 34 S 89 53 100 50 S 107 42 126 66 S 158 51 197 51" }
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(3), 0.48 + root.high * 0.48)
      fillColor: "transparent"
      PathSvg { path: "M 3 49 C 43 49 43 87 74 66 S 89 47 100 50 S 107 58 126 34 S 158 49 197 49" }
    }
    ShapePath {
      strokeWidth: 1
      strokeColor: Commons.Util.alpha(root.tone(2), 0.35 + root.bass * 0.60)
      fillColor: "transparent"
      PathSvg { path: "M 90 50 L 100 28 L 110 50 L 100 72 Z" }
    }
  }
}
