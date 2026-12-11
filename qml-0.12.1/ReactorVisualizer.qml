pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  objectName: "reactorVisualizer"

  required property var tones
  required property bool running
  property real bass: 0
  property real mid: 0
  property real high: 0
  property real floor: 0
  property real midFloor: 0
  property real highFloor: 0
  property real midAccent: 0
  property real highAccent: 0
  property real phase: 0
  property real pulseAge: 1
  property real pulseStrength: 0
  property vector4d lowerBands: Qt.vector4d(0, 0, 0, 0)
  property vector4d upperBands: Qt.vector4d(0, 0, 0, 0)
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property bool settling: running && (bass > 0.005 || mid > 0.005 || high > 0.005
    || midAccent > 0.005 || highAccent > 0.005 || pulseAge < 1)

  onRunningChanged: if (!running) {
    bass = 0
    mid = 0
    high = 0
    floor = 0
    midFloor = 0
    highFloor = 0
    midAccent = 0
    highAccent = 0
    pulseAge = 1
    pulseStrength = 0
    lowerBands = Qt.vector4d(0, 0, 0, 0)
    upperBands = Qt.vector4d(0, 0, 0, 0)
  }

  function tone(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  function band(levels, start, end, peakWeight) {
    let sum = 0
    let peak = 0
    for (let i = start; i < end; i++) {
      const value = levels[i]
      sum += value
      peak = Math.max(peak, value)
    }
    return sum / Math.max(1, end - start) * (1 - peakWeight) + peak * peakWeight
  }

  function sample(levels) {
    if (!running || levels.length < 3) return
    const a = Math.max(1, Math.floor(levels.length * 0.17))
    const b = Math.max(a + 1, Math.floor(levels.length * 0.57))
    const nextBass = Math.max(0, band(levels, 0, a, 0.30) - 0.06)
    const nextMid = Math.min(1, Math.max(0, band(levels, a, b, 0.56) - 0.05) * 1.48)
    const nextHigh = Math.min(1, Math.max(0, band(levels, b, levels.length, 0.72) - 0.052) * 1.82)
    const midStrike = Math.max(0, (nextMid - midFloor - 0.035) * 2.7)
    const highStrike = Math.max(0, (nextHigh - highFloor - 0.035) * 3.2)
    midFloor += (nextMid - midFloor) * (nextMid > midFloor ? 0.19 : 0.11)
    highFloor += (nextHigh - highFloor) * (nextHigh > highFloor ? 0.30 : 0.15)
    midAccent = Math.min(1, Math.max(midStrike, midAccent * 0.80 - 0.007))
    highAccent = Math.min(1, Math.max(highStrike, highAccent * 0.72 - 0.009))
    const attack = nextBass - floor
    if (attack > 0.14 && pulseAge > 0.29) {
      pulseAge = 0
      pulseStrength = Math.min(1, 2.9 * attack)
    }
    floor += (nextBass - floor) * 0.052
    bass = nextBass > bass ? nextBass : Math.max(nextBass, bass * 0.87 - 0.003)
    mid += (nextMid - mid) * (nextMid > mid ? 0.81 : 0.20)
    high += (nextHigh - high) * (nextHigh > high ? 0.91 : 0.32)
    if (mid < 0.004) mid = 0
    if (high < 0.004) high = 0
    pulseAge = Math.min(1, pulseAge + 0.024)
    if (bass + mid + high + midAccent + highAccent > 0.035 || pulseAge < 1)
      phase = (phase + 0.023 + mid * 0.090 + high * 0.055) % (Math.PI * 40)

    const b8 = Api.downsampleBands(levels, 8, 0.38)
    lowerBands = Qt.vector4d(b8[0], b8[1], b8[2], b8[3])
    upperBands = Qt.vector4d(b8[4], b8[5], b8[6], b8[7])
  }

  FrameAnimation {
    running: root.settling && !Commons.Style.reduceMotion
    onTriggered: {
      const elapsed = Math.min(0.04, frameTime)
      root.pulseAge = Math.min(1, root.pulseAge + elapsed * 1.4)
      root.phase = (root.phase + elapsed * (1.2 + root.mid * 4.5 + root.high * 2.8)) % (Math.PI * 40)
    }
  }

  ShaderEffect {
    objectName: "reactorShader"
    anchors.fill: parent
    visible: !root.software
    readonly property vector4d drive: Qt.vector4d(root.bass, root.mid, root.high, root.phase)
    readonly property vector2d accents: Qt.vector2d(root.midAccent, root.highAccent)
    readonly property vector2d pulse: Qt.vector2d(root.pulseAge, root.pulseStrength)
    readonly property color lowTone: root.tone(2)
    readonly property color highTone: root.tone(0)
    readonly property color coreTone: root.tone(1)
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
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
      yScale: root.height / 100 * (0.55 + root.bass * 0.23 + root.mid * 0.40)
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(0), 0.48 + root.mid * 0.48)
      fillColor: "transparent"
      PathSvg { path: "M 3 51 C 43 51 43 13 74 34 S 89 53 100 50 S 107 42 126 66 S 158 51 197 51" }
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(3), 0.30 + root.high * 0.44 + root.highAccent * 0.25)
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
