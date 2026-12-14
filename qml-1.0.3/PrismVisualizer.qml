pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "prismVisualizer"
  required property AudioEnvelope envelope

  readonly property real size: Math.min(width * 0.25, height * 0.94)
  readonly property real cx: width * 0.5
  readonly property real apexY: (height - size * 0.83) / 2
  readonly property real baseY: apexY + size * 0.83
  readonly property real baseLeft: cx - size * 0.48
  readonly property real baseRight: cx + size * 0.48
  readonly property real bevel: Math.max(1.4, size * 0.037)
  readonly property point entry: Qt.point(cx - size * 0.48 * 0.56, apexY + size * 0.83 * 0.56)
  readonly property var colors: ["#ff6253", "#ff9350", "#ffd66c", "#a5de89",
    "#55d8be", "#67c5ff", "#929bff", "#c193f1"]
  readonly property var bands: [envelope.lowerBands.x, envelope.lowerBands.y,
    envelope.lowerBands.z, envelope.lowerBands.w, envelope.upperBands.x,
    envelope.upperBands.y, envelope.upperBands.z, envelope.upperBands.w]

  function rightFace(depth) {
    return Qt.point(cx + size * 0.48 * depth, apexY + size * 0.83 * depth)
  }

  component Beam: Item {
    id: beam
    required property point start
    required property point end
    required property color tint
    required property real strength
    property real taper: 0
    property bool fadeIn: false
    x: start.x
    y: start.y - height / 2
    width: Math.hypot(end.x - start.x, end.y - start.y)
    height: 1.40 + 2.9 * strength
    transformOrigin: Item.Left
    rotation: Math.atan2(end.y - start.y, end.x - start.x) * 180 / Math.PI

    ShaderEffect {
      anchors.centerIn: parent
      width: beam.width
      height: beam.height * 5
      visible: GraphicsInfo.api !== GraphicsInfo.Software
      readonly property color pigment: beam.tint
      readonly property real strength: beam.strength
      readonly property real endLight: beam.taper
      readonly property real fadeIn: beam.fadeIn ? 1 : 0
      fragmentShader: "prism-beam.frag.qsb"
    }
    // The software scene graph uses the same along-ray falloff in three passes.
    Repeater {
      model: GraphicsInfo.api === GraphicsInfo.Software ? 2 : 0
      Rectangle {
        required property int index
        anchors.centerIn: parent
        width: beam.width
        height: beam.height * (index === 0 ? 3.8 : 1.9)
        radius: height / 2
        opacity: (index === 0 ? 0.07 : 0.16) + beam.strength * 0.07
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0; color: Commons.Util.alpha(beam.tint, beam.fadeIn ? 0 : 0.9) }
          GradientStop { position: 0.25; color: beam.tint }
          GradientStop { position: 0.70; color: Commons.Util.alpha(beam.tint, 0.65) }
          GradientStop { position: 1; color: Commons.Util.alpha(beam.tint, beam.taper) }
        }
      }
    }
    Rectangle {
      visible: GraphicsInfo.api === GraphicsInfo.Software
      anchors.fill: parent
      radius: height / 2
      opacity: 0.59 + 0.41 * beam.strength
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Commons.Util.alpha(beam.tint, beam.fadeIn ? 0 : 1) }
        GradientStop { position: 0.18; color: Qt.lighter(beam.tint, 1.16) }
        GradientStop { position: 0.64; color: beam.tint }
        GradientStop { position: 1; color: Commons.Util.alpha(beam.tint, beam.taper) }
      }
    }
  }

  Beam {
    start: Qt.point(root.width * 0.045, root.height * 0.72)
    end: root.entry
    tint: "#f7f9ff"
    strength: root.envelope.energy
    taper: 1
    fadeIn: true
  }

  // The glass plate stores only the cut faces. Entry, refraction, dispersion
  // and the moving tips are rendered independently from the audio bands.
  Image {
    // The 604 × 479 reference plate spans 528 units across its front foot.
    readonly property real plateScale: root.size * 0.96 / 528
    x: root.baseLeft - 6 * plateScale
    y: root.apexY - 5 * plateScale
    width: 604 * plateScale
    height: 479 * plateScale
    source: root.visible ? "prism-glass.png" : ""
    smooth: true
    mipmap: true
  }

  Repeater {
    model: root.visible ? 8 : 0
    Item {
      id: ray
      required property int index
      anchors.fill: parent
      readonly property real fraction: index / 7
      readonly property real level: root.bands[index]
      readonly property color bandColor: root.colors[index]
      readonly property color tint: Qt.hsla(bandColor.hslHue, 0.96, index === 4 || index === 5 ? 0.69 : 0.62, 1)
      readonly property real facet: 0.56 + (0.5 - fraction) * 0.20
      readonly property point exitPoint: root.rightFace(facet)
      readonly property point upperEdge: root.rightFace(facet - 0.20 / 14)
      readonly property point lowerEdge: root.rightFace(facet + 0.20 / 14)
      readonly property real reach: 0.68 + 0.32 * level * (2 - level)
      readonly property point tip: Qt.point(exitPoint.x + (root.width * 0.99 - exitPoint.x) * reach,
        exitPoint.y + (root.height * (0.94 - 0.88 * fraction) - exitPoint.y) * reach)
      readonly property real tipHalf: (exitPoint.y - upperEdge.y) * (1 - reach) + root.height * 0.88 / 14 * reach

      // Each ribbon shares an edge with its neighbor where it leaves the glass.
      Shape {
        anchors.fill: parent
        opacity: 0.50 + 0.50 * ray.level
        ShapePath {
          strokeWidth: -1
          startX: root.entry.x; startY: root.entry.y
          fillColor: Commons.Util.alpha(ray.tint, 0.66)
          PathLine { x: ray.lowerEdge.x; y: ray.lowerEdge.y }
          PathLine { x: ray.upperEdge.x; y: ray.upperEdge.y }
          PathLine { x: root.entry.x; y: root.entry.y }
        }
        ShapePath {
          strokeWidth: -1
          startX: ray.upperEdge.x; startY: ray.upperEdge.y
          fillGradient: LinearGradient {
            x1: ray.exitPoint.x; x2: ray.tip.x; y1: ray.exitPoint.y; y2: ray.tip.y
            GradientStop { position: 0; color: Commons.Util.alpha(ray.tint, 0.32) }
            GradientStop { position: 0.62; color: Commons.Util.alpha(ray.tint, 0.16) }
            GradientStop { position: 1; color: Commons.Util.alpha(ray.tint, 0) }
          }
          PathLine { x: ray.tip.x; y: ray.tip.y - ray.tipHalf }
          PathLine { x: ray.tip.x; y: ray.tip.y + ray.tipHalf }
          PathLine { x: ray.lowerEdge.x; y: ray.lowerEdge.y }
          PathLine { x: ray.upperEdge.x; y: ray.upperEdge.y }
        }
      }

      Beam {
        start: root.entry
        end: ray.exitPoint
        tint: ray.tint
        strength: ray.level * 0.52
        taper: 1
      }
      Beam {
        start: ray.exitPoint
        end: ray.tip
        tint: ray.tint
        strength: 0.50 + 0.50 * ray.level
      }
    }
  }

  Shape {
    anchors.fill: parent
    // The front facet reflects a sliver of the beam across the colored fan.
    ShapePath {
      strokeWidth: Math.max(0.75, root.bevel * 0.20)
      strokeColor: "#acbfcddd"
      fillColor: "transparent"
      startX: root.cx; startY: root.apexY
      PathLine { x: root.baseRight; y: root.baseY }
    }

  }

  Shape {
    // A kick lights the point where white light enters the glass.
    id: glint
    x: root.entry.x - width / 2
    y: root.entry.y - height / 2
    width: root.size * 0.14
    height: width
    scale: 1 + 1.15 * root.envelope.flash
    opacity: 0.32 + 0.58 * root.envelope.flash + 0.10 * root.envelope.energy
    ShapePath {
      strokeWidth: -1
      startX: 0; startY: 0
      fillGradient: RadialGradient {
        centerX: glint.width / 2; centerY: glint.height / 2
        focalX: centerX; focalY: centerY; centerRadius: glint.width / 2
        GradientStop { position: 0; color: "#ffffff" }
        GradientStop { position: 0.13; color: "#e4eff7ff" }
        GradientStop { position: 0.35; color: "#618dc7ed" }
        GradientStop { position: 1; color: "#008dc7ed" }
      }
      PathLine { x: glint.width; y: 0 }
      PathLine { x: glint.width; y: glint.height }
      PathLine { x: 0; y: glint.height }
      PathLine { x: 0; y: 0 }
    }
  }
}
