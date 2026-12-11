pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "prismVisualizer"

  required property var tones
  required property bool playing
  required property real centerHeight
  required property real protectedCenterX
  required property real protectedWidth
  required property real targetCenterX
  required property real phase
  required property real flash
  required property real bass
  required property real mid
  required property real high
  required property real midAccent
  required property real highAccent
  required property real waveAge
  required property real beatStrength
  required property real oldWaveAge
  required property real oldBeatStrength
  required property vector4d lowerBands
  required property vector4d upperBands
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  function toneAt(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  ShaderEffect {
    objectName: "prismShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.targetCenterX)
    readonly property vector4d motion: Qt.vector4d(root.phase, root.flash, root.bass, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.mid, root.high, root.midAccent, root.highAccent)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength, root.oldWaveAge, root.oldBeatStrength)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    readonly property color tone0: root.toneAt(0)
    readonly property color tone1: root.toneAt(1)
    readonly property color tone2: root.toneAt(2)
    readonly property color tone3: root.toneAt(3)
    readonly property color tone4: root.toneAt(4)
    fragmentShader: "prism.frag.qsb"
  }

  // Software fallback: geometric faceted diamonds
  Shape {
    visible: root.software
    width: root.width
    height: root.centerHeight * 1.1
    anchors.bottom: parent.bottom
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: 1.4
      strokeColor: Commons.Util.alpha(root.toneAt(0), root.playing ? 0.55 + root.mid * 0.4 : 0.22)
      fillColor: Commons.Util.alpha(root.toneAt(2), root.playing ? 0.14 + root.bass * 0.2 : 0.06)
      PathSvg {
        path: "M " + (root.targetCenterX - root.width * 0.30).toFixed(1) + " " + height.toFixed(1)
            + " L " + (root.targetCenterX - root.width * 0.14).toFixed(1) + " " + (height * 0.24).toFixed(1)
            + " L " + root.targetCenterX.toFixed(1) + " " + (height * 0.52).toFixed(1)
            + " L " + (root.targetCenterX + root.width * 0.14).toFixed(1) + " " + (height * 0.24).toFixed(1)
            + " L " + (root.targetCenterX + root.width * 0.30).toFixed(1) + " " + height.toFixed(1) + " Z"
      }
    }
  }
}
