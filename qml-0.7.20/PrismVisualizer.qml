pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root
  objectName: "prismVisualizer"

  required property var levels
  required property var tones
  required property bool energized
  readonly property real spread: width * 0.86
  readonly property real floorY: height * 0.88

  function tone(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  function energy(band) {
    if (!energized || !levels.length) return 0
    const start = Math.floor(band * levels.length / 6)
    const end = Math.max(start + 1, Math.floor((band + 1) * levels.length / 6))
    let sum = 0
    let peak = 0
    for (let i = start; i < end; ++i) {
      const level = levels[i] || 0
      sum += level
      peak = Math.max(peak, level)
    }
    return Math.max(0, 0.62 * sum / (end - start) + 0.38 * peak - 0.04)
  }

  Rectangle {
    x: (root.width - width) / 2
    y: root.floorY
    width: root.spread
    height: 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.22; color: Commons.Util.alpha(root.tone(1), 0.45) }
      GradientStop { position: 0.50; color: Commons.Util.alpha(root.tone(2), 0.72) }
      GradientStop { position: 0.78; color: Commons.Util.alpha(root.tone(1), 0.45) }
      GradientStop { position: 1; color: "transparent" }
    }
  }

  Repeater {
    model: 11

    // Build the facets once. The spectrum only changes the transform and light.
    Shape {
      id: shard
      required property int index
      readonly property int band: Math.abs(index - 5)
      readonly property real energy: root.energy(band)
      readonly property color tint: root.tone([2, 0, 3, 1, 4, 0][band])
      readonly property color edge: Qt.lighter(tint, 1.34)
      readonly property real shardWidth: root.spread * (band === 0 ? 0.19 : 0.15)
      readonly property real shardHeight: root.floorY
        * (0.54 - band * 0.065 + energy * (0.46 - band * 0.028))

      width: 100
      height: 100
      x: root.width / 2 + (index - 5) * root.spread / 12 - 50
      y: root.floorY - 100
      z: 5 - band
      opacity: 0.59 + energy * 0.40
      preferredRendererType: Shape.CurveRenderer
      transform: Scale {
        origin.x: 50
        origin.y: 100
        xScale: (shard.index < 5 ? -1 : 1) * shard.shardWidth / 100
        yScale: shard.shardHeight / 100
      }
      rotation: (index - 5) * 4.5
      transformOrigin: Item.Bottom

      ShapePath {
        strokeWidth: -1
        fillGradient: LinearGradient {
          x1: 18; y1: 12; x2: 70; y2: 100
          GradientStop { position: 0.0; color: Commons.Util.alpha(shard.edge, 0.89) }
          GradientStop { position: 0.42; color: Commons.Util.alpha(shard.tint, 0.52) }
          GradientStop { position: 1.0; color: Commons.Util.alpha(shard.tint, 0.06) }
        }
        PathSvg { path: "M 31 81 L 35 34 L 54 6 L 49 45 L 50 97 Z" }
      }

      ShapePath {
        strokeWidth: -1
        fillGradient: LinearGradient {
          x1: 54; y1: 9; x2: 67; y2: 100
          GradientStop { position: 0.0; color: Commons.Util.alpha(shard.edge, 0.72) }
          GradientStop { position: 0.28; color: Commons.Util.alpha(shard.tint, 0.83) }
          GradientStop { position: 1.0; color: Commons.Util.alpha(shard.tint, 0.11) }
        }
        PathSvg { path: "M 54 6 L 81 27 L 72 77 L 50 97 L 49 45 Z" }
      }

      ShapePath {
        strokeWidth: 1.2
        strokeColor: Commons.Util.alpha(shard.edge, 0.65)
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathSvg { path: "M 31 81 L 35 34 L 54 6 L 81 27 L 72 77 L 50 97 Z M 54 6 L 49 45 L 50 97 M 35 34 L 49 45 L 81 27" }
      }
    }
  }
}
