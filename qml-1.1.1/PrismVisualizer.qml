pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root
  objectName: "prismVisualizer"
  required property AudioEnvelope envelope
  property var coverTones: []
  // The player reserves the same space above and below the fan.
  property real fanClearance: 0
  property bool motionEnabled: false
  // A compact phone stage has less room for detail. Give the glass a larger
  // silhouette and leave more width for the visible spectrum after refraction.
  property bool immersive: false
  property bool phoneOptics: Qt.platform.os === "ios"
  property var previousBands: []
  onMotionEnabledChanged: if (!motionEnabled) previousBands = []

  readonly property real size: Math.min(width * (immersive ? (height > width ? 0.58 : 0.41) : phoneOptics ? 0.34 : 0.25),
    height * (immersive ? 0.87 : 0.94))
  // Center the glass itself on the player, not the combined asymmetric beam.
  readonly property real cx: width * 0.5
  readonly property real apexY: (height - size * 0.83) / 2
  readonly property real baseY: apexY + size * 0.83
  readonly property real baseLeft: cx - size * 0.48
  readonly property real baseRight: cx + size * 0.48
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

  // Use the first part of each flight for the physical kick. Leave the
  // rest of the flight to the light travelling through the spectrum.
  function attack(first, last) {
    if (!motionEnabled || rays.count !== 8) return 0
    let peak = 0
    for (let i = first; i <= last; ++i) {
      const ray = rays.itemAt(i)
      if (ray) peak = Math.max(peak, ray.pressure)
    }
    return peak
  }
  readonly property real lowHit: Math.max(attack(0,2), envelope.flash)
  readonly property real midHit: Math.max(attack(3,5), envelope.midAccent)
  readonly property real highHit: Math.max(attack(6,7), envelope.highAccent)
  readonly property real impact: Math.max(lowHit, .75 * midHit, .5 * highHit)

  // Reserve the outer quarter of the fan for attacks, even on a loud mix.
  // Both renderers use these same endpoints, in stage pixels.
  function radius(level, hit) {
    const limit = height * .355 + fanClearance * .72
    const body = .32 + .27 * Api.clampUnit(level) + .16 * fanOpening
    return limit * Math.min(1, body + .25 * hit)
  }
  readonly property real warmRadius: radius(envelope.bass, lowHit)
  readonly property real coolRadius: radius(envelope.high, highHit)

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

  // The optical path is also used by the software scene graph. Nothing
  // is tessellated or rasterized on the CPU on Metal, Vulkan or D3D.
  component Segment: Item {
    required property point start
    required property point end
  }
  Segment {
    id: whiteCore
    objectName: "prismWhiteCore"
    start: root.entry
    end: root.split
  }

  Repeater {
    id: rays
    model: root.visible ? 8 : 0
    Item {
      id: ray
      required property int index
      objectName: "prismRay" + index
      property real travel: 1
      property real impulse: 0
      readonly property real pressure: {
        const release = Math.max(0, 1 - travel / .85)
        return impulse * Math.min(1, travel * 12) * release * release * 1.22
      }
      function launch(velocity) {
        if (flight.running && (travel < .19 || (travel < .38 && velocity <= impulse))) return
        impulse = velocity
        flight.restart()
      }
      NumberAnimation {
        id: flight
        target: ray
        property: "travel"
        from: 0
        to: 1
        duration: 335 - 8 * ray.index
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
        // Keep the wavelengths ordered even when several bands draw the
        // same dark pigment from the cover. Retain its hue at the glass.
        const mix = .06 + .12 * Api.clampUnit(Api.chroma(artwork) / .32)
        const dye = Qt.tint(spectrum, Commons.Util.alpha(artwork, mix))
        const peak = Math.max(dye.r, dye.g, dye.b)
        const floor = .62 * Math.min(dye.r, dye.g, dye.b)
        const scale = .99 / Math.max(.01, peak - floor)
        return Qt.rgba((dye.r-floor)*scale, (dye.g-floor)*scale, (dye.b-floor)*scale, 1)
      }
      // Preserve a white input; only the refracted material takes cover pigment.
      readonly property color tint: bandColor
      // Only the warm half opens on bass; the cool half opens on treble.
      // Shared endpoints keep the eight wavelengths in order as the fan bends.
      readonly property real mouth: 0.083 + root.envelope.energy * 0.063 + .044 * root.midHit
      readonly property real facet: 0.56 + (0.5 - fraction) * mouth
      readonly property point exitPoint: root.rightFace(facet)
      readonly property real drive: Math.min(1, level * 1.28)
      readonly property real reach: root.phoneOptics ? 0.37 + 0.63 * drive : 0.18 + 0.82 * drive
      readonly property real bassSpread: root.warmRadius / Math.max(1, root.height)
      readonly property real trebleSpread: root.coolRadius / Math.max(1, root.height)
      readonly property bool warm: fraction < 0.5
      readonly property real fanRadius: warm ? root.warmRadius : root.coolRadius
      readonly property real fanEndY: root.height * .3825 + (1 - 2 * fraction) * fanRadius
      readonly property real visibleReach: reach + (0.60 + 0.21 * root.fanOpening) * (1 - reach)
      readonly property point tip: Qt.point(exitPoint.x + (root.width - exitPoint.x) * visibleReach,
        exitPoint.y + (fanEndY - exitPoint.y) * visibleReach)
      Segment {
        objectName: "prismInside" + ray.index
        start: whiteCore.end
        end: ray.exitPoint
      }
      Segment {
        objectName: "prismOutside" + ray.index
        start: ray.exitPoint
        end: ray.tip
      }
    }
  }

  // Keep each onset independent, including adjacent bands which arrive
  // between two display frames. Wait until all delegates are ready.
  function group(first, attack) {
    if (rays.count !== 8 || !rays.itemAt(7))
      return attack ? Qt.vector4d(0,0,0,0) : Qt.vector4d(1,1,1,1)
    const a = rays.itemAt(first), b = rays.itemAt(first+1)
    const c = rays.itemAt(first+2), d = rays.itemAt(first+3)
    return attack ? Qt.vector4d(a.impulse,b.impulse,c.impulse,d.impulse)
                  : Qt.vector4d(a.travel,b.travel,c.travel,d.travel)
  }

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || opticalField.status === ShaderEffect.Error

  ShaderEffect {
    id: opticalField
    objectName: "prismOptics"
    y: -root.fanClearance
    width: root.width
    height: root.height + root.fanClearance * 2
    visible: !root.software && root.size > 0
    readonly property vector4d optics: Qt.vector4d(root.width,root.height,root.size,root.fanClearance)
    readonly property vector4d music: Qt.vector4d(root.envelope.energy,root.lowHit,root.envelope.phase,root.impact)
    readonly property vector4d spread: Qt.vector4d(root.warmRadius,root.coolRadius,root.midHit,root.highHit)
    readonly property vector4d lowerBands: root.envelope.lowerBands
    readonly property vector4d upperBands: root.envelope.upperBands
    readonly property vector4d lowTravel: root.group(0,false)
    readonly property vector4d highTravel: root.group(4,false)
    readonly property vector4d lowAttack: root.group(0,true)
    readonly property vector4d highAttack: root.group(4,true)
    readonly property color pigment: root.coverTones[3] || "#97e2ff"
    fragmentShader: "prism-beam.frag.qsb"
  }

  // Headless and non-accelerated displays use the original glass plate
  // with a single painter for all wavelengths and their reflections.
  Loader {
    active: root.software && root.visible
    width: root.width
    height: root.height + root.fanClearance * 2
    y: -root.fanClearance
    sourceComponent: Item {
      Image {
        readonly property real plateScale: root.size * .96 / 528
        x: root.baseLeft - 6 * plateScale
        y: root.fanClearance + root.apexY - 5 * plateScale
        width: 604 * plateScale
        height: 479 * plateScale
        source: "prism-glass.png"
        smooth: true
      }
      Canvas {
        id: fallback
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
          target: root
          function onBandsChanged() { fallback.requestPaint() }
          function onCoverTonesChanged() { fallback.requestPaint() }
        }
        Connections {
          target: opticalField
          function onLowTravelChanged() { fallback.requestPaint() }
          function onHighTravelChanged() { fallback.requestPaint() }
        }
        onPaint: {
          if (rays.count !== 8 || root.size <= 0) return
          const ctx = getContext("2d")
          ctx.reset()
          ctx.translate(0,root.fanClearance)
          const a = whiteCore.start, b = whiteCore.end
          const start = Qt.point(0,a.y+root.height*.215)
          const unit = Math.max(.9,root.size*.005)
          function line(p,q,tint,thickness) {
            ctx.beginPath()
            ctx.moveTo(p.x,p.y)
            ctx.lineTo(q.x,q.y)
            ctx.lineWidth = thickness
            ctx.strokeStyle = tint
            ctx.stroke()
          }
          for (let i=3; i>=1; --i) {
            const color = Qt.rgba(.83,.94,1,i===1 ? .96 : .13)
            line(start,a,color,unit*i*i*(1+.85*root.impact))
            line(a,b,color,unit*i*i*(1+.85*root.impact))
          }
          ctx.globalCompositeOperation = "lighter"
          for (let i=0; i<8; ++i) {
            const ray = rays.itemAt(i)
            const e = ray.exitPoint, t = ray.tip
            const tint = ray.tint
            const w = ray.fanRadius * ray.visibleReach / 7
            const neck = root.size * .83 * ray.mouth / 14
            const light = ctx.createLinearGradient(e.x,e.y,t.x,t.y)
            light.addColorStop(0,Commons.Util.alpha(tint,.65))
            light.addColorStop(.54,Commons.Util.alpha(tint,.26+.29*ray.drive))
            light.addColorStop(1,Commons.Util.alpha(tint,0))
            line(b,e,Commons.Util.alpha(tint,.5),Math.max(unit,neck*1.6))
            for (let j=1; j<=4; ++j) {
              const spread = .43*j
              ctx.globalAlpha = .31
              ctx.beginPath()
              ctx.moveTo(b.x,b.y)
              ctx.lineTo(e.x,e.y-spread*neck)
              ctx.lineTo(t.x,t.y-spread*w)
              ctx.lineTo(t.x,t.y+spread*w)
              ctx.lineTo(e.x,e.y+spread*neck)
              ctx.closePath()
              ctx.fillStyle = light
              ctx.fill()
            }
            ctx.globalAlpha = .9
            line(e,t,light,unit*(1.5+ray.drive*2))
            if (ray.travel < 1 && ray.impulse > 0) {
              const x = e.x+(t.x-e.x)*ray.travel, y = e.y+(t.y-e.y)*ray.travel
              line(Qt.point(x,y),Qt.point(x+(t.x-e.x)*.09,y+(t.y-e.y)*.09),
                   Commons.Util.alpha(tint,.95*ray.impulse),unit*(2+4*ray.impulse))
            }
          }
          ctx.globalAlpha = 1
          const foot = root.baseY, depth = Math.min(root.size*.25,height-root.fanClearance-foot)
          const reflection = ctx.createLinearGradient(0,foot,0,foot+depth)
          reflection.addColorStop(0,Qt.rgba(.58,.87,1,.34+.47*root.lowHit))
          reflection.addColorStop(.28,Qt.rgba(.34,.71,1,.19))
          reflection.addColorStop(1,Qt.rgba(.18,.53,1,0))
          ctx.beginPath()
          ctx.moveTo(root.baseLeft,foot)
          ctx.lineTo(root.baseRight,foot)
          ctx.lineTo(root.baseRight-depth*.6,foot+depth)
          ctx.lineTo(root.baseLeft+depth*.6,foot+depth)
          ctx.fillStyle = reflection
          ctx.fill()
          for (const p of [a,b,root.rightFace(.56)]) {
            const radius = root.size*(.066+.042*root.impact)
            const g = ctx.createRadialGradient(p.x,p.y,0,p.x,p.y,radius)
            g.addColorStop(0,"#ffffff")
            g.addColorStop(.24,Qt.rgba(.55,.84,1,.54))
            g.addColorStop(1,Qt.rgba(.45,.67,1,0))
            ctx.fillStyle = g
            ctx.fillRect(p.x-radius,p.y-radius,radius*2,radius*2)
          }
        }
      }
    }
  }
}
