pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "prismVisualizer"
  required property var tones
  required property AudioEnvelope envelope

  readonly property real size: Math.min(width * 0.23, height * 0.88)
  readonly property real cx: width * 0.5
  readonly property real apexY: (height - size * 0.83) / 2
  readonly property real baseY: apexY + size * 0.83
  readonly property real baseLeft: cx - size * 0.48
  readonly property real baseRight: cx + size * 0.48
  readonly property point entry: Qt.point(cx - size * 0.48 * 0.56, apexY + size * 0.83 * 0.56)
  readonly property color glass: tones.length ? tones[0] : Commons.Color.accent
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
    property real taper: 0.04
    property bool fadeIn: false
    x: start.x
    y: start.y - height / 2
    width: Math.hypot(end.x - start.x, end.y - start.y)
    height: 1.2 + 2.8 * strength
    transformOrigin: Item.Left
    rotation: Math.atan2(end.y - start.y, end.x - start.x) * 180 / Math.PI

    Rectangle {
      anchors.centerIn: parent
      width: beam.width
      height: parent.height * 3
      radius: height / 2
      opacity: 0.08 + beam.strength * 0.15
      gradient: Gradient {
        GradientStop { position: 0; color: "transparent" }
        GradientStop { position: 0.5; color: beam.tint }
        GradientStop { position: 1; color: "transparent" }
      }
    }
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      opacity: 0.35 + 0.65 * beam.strength
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Commons.Util.alpha(beam.tint, beam.fadeIn ? 0 : 1) }
        GradientStop { position: 0.18; color: Qt.lighter(beam.tint, 1.16) }
        GradientStop { position: 0.78; color: beam.tint }
        GradientStop { position: 1; color: Commons.Util.alpha(beam.tint, beam.taper) }
      }
    }
  }

  Beam {
    start: Qt.point(root.width * 0.045, root.height * 0.72)
    end: root.entry
    tint: "#eef2ff"
    strength: root.envelope.energy
    taper: 1
    fadeIn: true
  }

  Shape {
    anchors.fill: parent
    ShapePath {
      startX: root.cx; startY: root.apexY
      strokeColor: Qt.tint("#c2d9ee", Commons.Util.alpha(root.glass, 0.22))
      strokeWidth: 1.4
      fillGradient: LinearGradient {
        x1: root.baseLeft; y1: root.apexY; x2: root.baseRight; y2: root.baseY
        GradientStop { position: 0; color: Commons.Util.alpha(root.glass, 0.40) }
        GradientStop { position: 0.54; color: "#80202b3e" }
        GradientStop { position: 1; color: "#99608098" }
      }
      PathLine { x: root.baseRight; y: root.baseY }
      PathLine { x: root.baseLeft; y: root.baseY }
      PathLine { x: root.cx; y: root.apexY }
    }
    ShapePath {
      startX: root.cx; startY: root.apexY
      strokeWidth: 1
      strokeColor: "#aa92a8bf"
      fillGradient: LinearGradient {
        x1: root.cx; y1: root.apexY; x2: root.baseRight; y2: root.baseY
        GradientStop { position: 0; color: "#7147617d" }
        GradientStop { position: 0.47; color: "#532b4156" }
        GradientStop { position: 0.62; color: "#9795aec2" }
        GradientStop { position: 0.78; color: "#61475b71" }
        GradientStop { position: 1; color: "#50314761" }
      }
      PathLine { x: root.cx + root.size * 0.12; y: root.apexY + root.size * 0.035 }
      PathLine { x: root.baseRight + root.size * 0.12; y: root.baseY - root.size * 0.035 }
      PathLine { x: root.baseRight; y: root.baseY }
      PathLine { x: root.cx; y: root.apexY }
    }
    ShapePath {
      // A shallow bevel catches the light along the entrance face and the foot.
      strokeWidth: -1
      startX: root.cx; startY: root.apexY
      fillGradient: LinearGradient {
        x1: root.entry.x; y1: root.entry.y; x2: root.cx; y2: root.baseY
        GradientStop { position: 0; color: "#9bcedeef" }
        GradientStop { position: 0.52; color: "#375c6b80" }
        GradientStop { position: 1; color: "#58839aab" }
      }
      PathLine { x: root.baseLeft; y: root.baseY }
      PathLine { x: root.baseRight; y: root.baseY }
      PathLine { x: root.baseLeft + root.size * 0.045; y: root.baseY - root.size * 0.021 }
      PathLine { x: root.cx; y: root.apexY }
    }
  }

  Repeater {
    model: root.visible ? 8 : 0
    Item {
      id: ray
      required property int index
      anchors.fill: parent
      readonly property real fraction: index / 7
      readonly property real level: root.bands[index]
      readonly property color tint: Qt.tint(root.colors[index], Commons.Util.alpha(root.glass, 0.12))
      readonly property real facet: 0.56 + (0.5 - fraction) * 0.20
      readonly property point exitPoint: root.rightFace(facet)
      readonly property point upperEdge: root.rightFace(facet - 0.20 / 14)
      readonly property point lowerEdge: root.rightFace(facet + 0.20 / 14)
      readonly property real reach: 0.30 + 0.70 * level * (2 - level)
      readonly property point tip: Qt.point(exitPoint.x + (root.width * 0.96 - exitPoint.x) * reach,
        exitPoint.y + (root.height * (0.94 - 0.88 * fraction) - exitPoint.y) * reach)
      readonly property real tipHalf: (exitPoint.y - upperEdge.y) * (1 - reach) + root.height * 0.88 / 14 * reach

      // Each ribbon shares an edge with its neighbor where it leaves the glass.
      Shape {
        anchors.fill: parent
        opacity: 0.42 + 0.58 * ray.level
        ShapePath {
          strokeWidth: -1
          startX: root.entry.x; startY: root.entry.y
          fillColor: Commons.Util.alpha(ray.tint, 0.54)
          PathLine { x: ray.lowerEdge.x; y: ray.lowerEdge.y }
          PathLine { x: ray.upperEdge.x; y: ray.upperEdge.y }
          PathLine { x: root.entry.x; y: root.entry.y }
        }
        ShapePath {
          strokeWidth: -1
          startX: ray.upperEdge.x; startY: ray.upperEdge.y
          fillGradient: LinearGradient {
            x1: ray.exitPoint.x; x2: ray.tip.x; y1: ray.exitPoint.y; y2: ray.tip.y
            GradientStop { position: 0; color: Commons.Util.alpha(ray.tint, 0.65) }
            GradientStop { position: 0.62; color: Commons.Util.alpha(ray.tint, 0.40) }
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
        strength: ray.level
      }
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
