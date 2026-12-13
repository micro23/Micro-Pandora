pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "reactorVisualizer"

  required property var tones
  required property AudioEnvelope envelope
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  function tone(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  ShaderEffect {
    objectName: "reactorShader"
    anchors.fill: parent
    visible: !root.software
    readonly property vector4d drive: Qt.vector4d(root.envelope.bass, root.envelope.mid, root.envelope.high, root.envelope.phase)
    readonly property vector2d accents: Qt.vector2d(root.envelope.midAccent, root.envelope.highAccent)
    readonly property vector2d pulse: Qt.vector2d(root.envelope.pulseAge, root.envelope.pulseStrength)
    readonly property color lowTone: root.tone(2)
    readonly property color highTone: root.tone(0)
    readonly property color coreTone: root.tone(1)
    readonly property vector4d lowerBands: root.envelope.lowerBands
    readonly property vector4d upperBands: root.envelope.upperBands
    readonly property vector4d lyric: Qt.vector4d(root.envelope.lyricPulse, root.envelope.lyricPresence, root.envelope.vocal, 0)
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
      yScale: root.height / 100 * (0.55 + root.envelope.bass * 0.23 + root.envelope.mid * 0.40)
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(0), 0.48 + root.envelope.mid * 0.48)
      fillColor: "transparent"
      PathSvg { path: "M 3 51 C 43 51 43 13 74 34 S 89 53 100 50 S 107 42 126 66 S 158 51 197 51" }
    }
    ShapePath {
      strokeWidth: 1.2
      strokeColor: Commons.Util.alpha(root.tone(3), 0.30 + root.envelope.high * 0.44 + root.envelope.highAccent * 0.25)
      fillColor: "transparent"
      PathSvg { path: "M 3 49 C 43 49 43 87 74 66 S 89 47 100 50 S 107 58 126 34 S 158 49 197 49" }
    }
    ShapePath {
      strokeWidth: 1
      strokeColor: Commons.Util.alpha(root.tone(2), 0.35 + root.envelope.bass * 0.60)
      fillColor: "transparent"
      PathSvg { path: "M 90 50 L 100 28 L 110 50 L 100 72 Z" }
    }
  }
}
