pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  objectName: "prismVisualizer"
  required property AudioEnvelope envelope
  property var coverTones: []
  // The player reserves the same space above and below the fan.
  property real fanClearance: 0
  property bool immersive: false
  property bool motionEnabled: false
  property var previousBands: []
  onMotionEnabledChanged: if (!motionEnabled) previousBands = []

  readonly property real size: Math.min(width * (immersive ? (height > width ? 0.58 : 0.41) : 0.25), height * 0.94)
  readonly property real cx: width * 0.5
  readonly property real apexY: (height - size * 0.83) / 2
  readonly property real baseY: apexY + size * 0.83
  readonly property real baseLeft: cx - size * 0.48
  readonly property real baseRight: cx + size * 0.48
  readonly property real bevel: Math.max(1.4, size * 0.037)
  readonly property point entry: Qt.point(cx - size * 0.48 * 0.56, apexY + size * 0.83 * 0.56)
  // The optical center lies midway between the front facets, excluding the rear bevel.
  readonly property point split: Qt.point(cx, entry.y)
  readonly property var colors: ["#ff6253", "#ff9350", "#ffd66c", "#a5de89",
    "#55d8be", "#67c5ff", "#929bff", "#c193f1"]
  readonly property var bands: [envelope.lowerBands.x, envelope.lowerBands.y,
    envelope.lowerBands.z, envelope.lowerBands.w, envelope.upperBands.x,
    envelope.upperBands.y, envelope.upperBands.z, envelope.upperBands.w]

  // Subtract the loudest band so a solo can extend its own ray without
  // opening the whole fan. The other seven bands describe a fuller sound.
  readonly property real fanOpening: {
    const body = (bands.reduce((sum, v) => sum + v, 0) - Math.max(...bands)) / 7
    const transient = Math.max(envelope.flash, envelope.midAccent, envelope.highAccent)
    const t = Api.clampUnit((body - 0.18) * (1 + 0.65 * transient) / 0.38)
    return t * t * (3 - 2 * t)
  }

  // Detect attacks from capture frames before display smoothing. A sustained
  // pitch keeps its ray extended and does not continuously relaunch pulses.
  function sample(levels) {
    if (!motionEnabled || !visible) return
    const current = Api.downsampleBands(levels, 8, 0.65)
    for (let i = 0; i < current.length; i++) {
      const rise = current[i] - (previousBands[i] || 0)
      const ray = rays.itemAt(i)
      if (ray && rise > 0.045) ray.launch(Math.min(1, rise * 3.5))
    }
    previousBands = current
  }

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
    property real front: 1
    property real attack: 0
    x: start.x
    y: start.y - height / 2
    width: Math.hypot(end.x - start.x, end.y - start.y)
    height: fadeIn ? 0.90 + 1.5 * strength : 0.95 + 4.0 * strength
    transformOrigin: Item.Left
    rotation: Math.atan2(end.y - start.y, end.x - start.x) * 180 / Math.PI

    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
      || beamShader.status === ShaderEffect.Error

    ShaderEffect {
      id: beamShader
      anchors.centerIn: parent
      width: beam.width
      height: beam.height * 5
      visible: !beam.software
      readonly property color pigment: beam.tint
      readonly property real strength: beam.strength
      readonly property real endLight: beam.taper
      readonly property vector2d wave: Qt.vector2d(beam.front, beam.attack)
      readonly property real fadeIn: beam.fadeIn ? 1 : 0
      fragmentShader: "prism-beam.frag.qsb"
    }
    // The software scene graph uses the same along-ray falloff in three passes.
    Repeater {
      model: beam.software ? 2 : 0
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
      visible: beam.software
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
    Rectangle {
      visible: beam.software && beam.attack > 0 && beam.front < 1
      x: Math.max(0, (beam.width - width) * beam.front)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(beam.width, Math.max(2, beam.width * 0.17))
      height: beam.height * 1.45
      radius: height / 2
      opacity: beam.attack * Math.sin(Math.PI * beam.front)
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "transparent" }
        GradientStop { position: 0.65; color: Qt.lighter(beam.tint, 1.5) }
        GradientStop { position: 1; color: "transparent" }
      }
    }
  }

  Beam {
    start: Qt.point(root.width * 0.013, root.height * 0.72)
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

  Beam {
    objectName: "prismWhiteCore"
    start: root.entry
    end: root.split
    tint: "#f7f9ff"
    strength: 0.26 + root.envelope.energy * 0.38
    taper: 1
  }

  // A raking highlight catches the bottom bevel. Keep its footprint inside
  // the polished foot, even in a shallow player window.
  Rectangle {
    x: root.baseLeft + root.bevel
    y: root.baseY + Math.max(0.5, root.bevel * 0.10)
    width: root.baseRight - root.baseLeft - 2 * root.bevel
    height: Math.max(0.8, root.bevel * 0.27)
    radius: height / 2
    opacity: 0.5 + 0.25 * root.envelope.energy
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "#0096a7b4" }
      GradientStop { position: 0.32; color: "#a5c5d8e7" }
      GradientStop { position: 0.62; color: "#e5f1f4fb" }
      GradientStop { position: 1; color: "#0087949f" }
    }
  }

  Repeater {
    id: rays
    model: root.visible ? 8 : 0
    Item {
      id: ray
      required property int index
      anchors.fill: parent
      objectName: "prismRay" + index
      property real travel: 1
      property real impulse: 0
      function launch(velocity) {
        if (flight.running && travel < 0.19) return
        impulse = velocity
        flight.restart()
      }
      NumberAnimation {
        id: flight
        target: ray
        property: "travel"
        from: 0
        to: 1
        duration: 350 - 10 * ray.index
        easing.type: Easing.Linear
      }
      Connections {
        target: root
        function onMotionEnabledChanged() {
          if (root.motionEnabled) return
          flight.stop()
          ray.travel = 1
          ray.impulse = 0
        }
      }
      readonly property real fraction: index / 7
      readonly property real level: root.bands[index]
      readonly property color bandColor: {
        const spectrum = root.colors[index]
        const artwork = root.coverTones[index]
        if (!artwork) return spectrum
        // Keep rays distinct on monochrome covers. As the artwork gains
        // chroma, desktop returns to the full album palette.
        const mix = 0.29 + 0.71 * Api.clampUnit(Api.chroma(artwork) / 0.18)
        return Qt.tint(spectrum, Commons.Util.alpha(artwork, mix))
      }
      // Preserve a white input; only the refracted material takes cover pigment.
      readonly property color tint: bandColor
      // Only the warm half opens on bass; the cool half opens on treble.
      // Shared endpoints keep the eight wavelengths in order as the fan bends.
      readonly property real mouth: 0.055 + root.envelope.energy * 0.075
      readonly property real facet: 0.56 + (0.5 - fraction) * mouth
      readonly property point exitPoint: root.rightFace(facet)
      readonly property point upperEdge: root.rightFace(facet - mouth / 14)
      readonly property point lowerEdge: root.rightFace(facet + mouth / 14)
      readonly property real drive: Math.min(1, level * 1.28)
      readonly property real reach: 0.18 + 0.82 * drive
      readonly property real bassSpread: Math.min(1, root.envelope.bass * 1.30 + 0.26 * root.envelope.flash)
      readonly property real trebleSpread: Math.min(1, root.envelope.high * 1.30 + 0.24 * root.envelope.highAccent)
      readonly property bool warm: fraction < 0.5
      readonly property real fanRadius: Math.min(root.height * 0.48 + root.fanClearance,
        root.height * (0.14 + 0.32 * (warm ? bassSpread : trebleSpread) + 0.28 * root.fanOpening))
      readonly property real fanEndY: root.height * 0.5 + (1 - 2 * fraction) * fanRadius
      readonly property real visibleReach: reach + 0.32 * root.fanOpening * (1 - reach)
      // Reflect the internal ray across the normal of the exit facet. Its
      // weak second image lands on the foot separately for each wavelength.
      readonly property real footX: {
        const slope = (exitPoint.y - root.split.y) / (exitPoint.x - root.split.x || 1)
        const angle = 2 * Math.atan2(0.83, 0.48) - Math.atan(slope)
        return exitPoint.x + (root.baseY - exitPoint.y) / Math.tan(angle)
      }
      readonly property point tip: Qt.point(exitPoint.x + (root.width * 0.99 - exitPoint.x) * visibleReach,
        exitPoint.y + (fanEndY - exitPoint.y) * visibleReach)
      readonly property real tipHalf: (exitPoint.y - upperEdge.y) * (1 - visibleReach) + fanRadius / 7 * visibleReach

      // Each ribbon shares an edge with its neighbor where it leaves the glass.
      Shape {
        anchors.fill: parent
        opacity: 0.23 + 0.77 * ray.drive
        ShapePath {
          strokeWidth: -1
          startX: ray.upperEdge.x; startY: ray.upperEdge.y
          fillGradient: LinearGradient {
            x1: ray.exitPoint.x; y1: ray.exitPoint.y; x2: ray.footX; y2: root.baseY
            GradientStop { position: 0; color: Commons.Util.alpha(ray.tint, 0.09) }
            GradientStop { position: 0.57; color: Commons.Util.alpha(ray.tint, 0.025) }
            GradientStop { position: 1; color: Commons.Util.alpha(ray.tint, 0.12) }
          }
          PathLine { x: ray.footX - root.bevel * 0.5; y: root.baseY - root.bevel * 0.2 }
          PathLine { x: ray.footX + root.bevel * 0.5; y: root.baseY - root.bevel * 0.2 }
          PathLine { x: ray.lowerEdge.x; y: ray.lowerEdge.y }
          PathLine { x: ray.upperEdge.x; y: ray.upperEdge.y }
        }
        ShapePath {
          strokeWidth: -1
          startX: root.split.x; startY: root.split.y
          fillColor: Commons.Util.alpha(ray.tint, 0.66)
          PathLine { x: ray.lowerEdge.x; y: ray.lowerEdge.y }
          PathLine { x: ray.upperEdge.x; y: ray.upperEdge.y }
          PathLine { x: root.split.x; y: root.split.y }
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
        objectName: "prismInside" + ray.index
        start: root.split
        end: ray.exitPoint
        tint: ray.tint
        strength: ray.drive * 0.52
        taper: 1
      }
      Beam {
        objectName: "prismOutside" + ray.index
        start: ray.exitPoint
        end: ray.tip
        tint: ray.tint
        strength: 0.09 + 0.91 * ray.drive
        opacity: 0.24 + 0.76 * ray.drive
        front: ray.travel
        attack: ray.impulse
      }
    }
  }

  Shape {
    // Highlight the split above all eight bands. The plate already contains its bevel.
    id: glint
    x: root.split.x - width / 2
    y: root.split.y - height / 2
    width: Math.max(7, root.size * 0.115)
    height: width
    scale: 1 + 1.15 * root.envelope.flash
    opacity: 0.72 + 0.18 * root.envelope.flash + 0.10 * root.envelope.energy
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
