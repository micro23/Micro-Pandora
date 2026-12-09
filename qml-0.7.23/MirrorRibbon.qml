pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

Item {
  id: root

  required property var levels
  required property var peakLevels
  required property var tones
  required property bool playing
  required property real centerHeight
  required property var heightLimit
  property bool lyricsBelow: false

  readonly property real axis: height - (lyricsBelow ? Math.min(14, height * 0.08) : centerHeight * 0.44)
  readonly property int segments: Math.min(24, Math.ceil(levels.length / 2))
  readonly property color leftTone: tones[0] || Commons.Color.accent
  readonly property color middleTone: tones[Math.floor(tones.length / 2)] || leftTone
  readonly property color rightTone: tones[tones.length - 1] || middleTone
  readonly property var limits: {
    const result = []
    for (let i = 0; i < segments; i++) {
      const x = (i + 1) * width / (segments + 1)
      result.push(playing ? Math.min(axis * 0.73, heightLimit(x, 0) * 0.66) : centerHeight * 0.22)
    }
    return result
  }
  readonly property var curves: {
    const main = []
    const peak = []
    for (let i = 0; i < segments; i++) {
      const from = Math.floor(i * levels.length / segments)
      const to = Math.floor((i + 1) * levels.length / segments)
      let average = 0
      let maximum = 0
      let crest = 0
      for (let bin = from; bin < to; bin++) {
        const level = levels[bin] || 0
        average += level
        maximum = Math.max(maximum, level)
        crest = Math.max(crest, peakLevels[bin] || level)
      }
      const energy = average / Math.max(1, to - from) * 0.48 + maximum * 0.52
      main.push(2 + energy * limits[i])
      if (peakLevels.length) peak.push(2 + (energy + crest) * 0.5 * limits[i])
    }
    return { main: root.path(main), peak: root.path(peak) }
  }

  function path(values) {
    if (!values.length) return ""
    const dx = width / (values.length + 1)
    let svg = "M 0 0"
    for (let i = 0; i < values.length; i++) {
      const x = (i + 1) * dx
      const next = values[i + 1] || 0
      svg += " Q " + x.toFixed(1) + " " + (-values[i]).toFixed(1)
          + " " + (x + dx * 0.5).toFixed(1) + " " + (-(values[i] + next) * 0.5).toFixed(1)
    }
    return svg + " L " + width + " 0"
  }

  component Ribbon: Shape {
    id: ribbon
    required property string command
    required property real heightScale
    required property real intensity
    required property bool fill
    property real lineWidth: 1.3
    width: root.width
    y: root.axis
    preferredRendererType: Shape.CurveRenderer
    visible: command !== ""
    transform: Scale { yScale: ribbon.heightScale }

    ShapePath {
      strokeColor: Commons.Util.alpha(root.middleTone, ribbon.intensity)
      strokeWidth: ribbon.lineWidth
      fillColor: "transparent"
      fillGradient: ribbon.fill ? ribbonPaint : null
      PathSvg { path: ribbon.command + (ribbon.fill && ribbon.command ? " Z" : "") }
    }
    LinearGradient {
      id: ribbonPaint
      x2: root.width
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: 0.20; color: Commons.Util.alpha(root.leftTone, ribbon.intensity * 0.28) }
      GradientStop { position: 0.50; color: Commons.Util.alpha(root.middleTone, ribbon.intensity * 0.19) }
      GradientStop { position: 0.80; color: Commons.Util.alpha(root.rightTone, ribbon.intensity * 0.28) }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }

  Ribbon { command: root.curves.main; heightScale: -0.33; intensity: 0.43; fill: true }
  Ribbon { command: root.curves.peak; heightScale: 1; intensity: 0.23; fill: false }
  Ribbon { command: root.curves.main; heightScale: 1; intensity: root.playing ? 0.86 : 0.33; fill: true; lineWidth: 2.25 }
  Ribbon { command: root.curves.main; heightScale: 0.71; intensity: 0.33; fill: false }
  Ribbon { command: root.curves.main; heightScale: 0.39; intensity: 0.22; fill: false }

  Rectangle {
    y: root.axis
    width: root.width
    height: 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.18; color: Commons.Util.alpha(root.leftTone, 0.53) }
      GradientStop { position: 0.50; color: Commons.Util.alpha(root.middleTone, 0.49) }
      GradientStop { position: 0.82; color: Commons.Util.alpha(root.rightTone, 0.53) }
      GradientStop { position: 1; color: "transparent" }
    }
  }
}
