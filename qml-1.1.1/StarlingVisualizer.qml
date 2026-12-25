pragma ComponentBehavior: Bound
import QtQuick
import "Starling.js" as Flight
import "Api.js" as Api

Item {
  id: root
  objectName: "starlingVisualizer"
  required property var tones
  required property var litTones
  required property AudioEnvelope envelope
  property color backdropColor: "transparent"
  property bool calmLight: false
  property real calmEnergy: 0
  property real calmBalance: 0

  // The display clock drives the flock only while the selected mode has audio.
  // Keep its last pose on pause, including across a resize or palette change.
  property real elapsed: 0
  property real travel: 0
  property real wingPhase: 0
  property real bass: 0
  property real turn: 0
  property real air: 0
  property real waveAge: 1
  property real waveStrength: 0
  property real oldWaveAge: 1
  property real oldWaveStrength: 0
  property real pending: 0

  function advance(dt) {
    pending += dt
    if (pending < 1 / 30) return
    const actual = Math.floor(pending * 30) / 30
    pending -= actual
    const follow = 1 - Math.exp(-actual / 0.20)
    bass += (envelope.bass - bass) * follow
    turn += (envelope.mid - turn) * follow
    air += (envelope.high - air) * follow
    waveAge = envelope.pulseAge
    waveStrength = envelope.pulseStrength
    oldWaveAge = envelope.oldPulseAge
    oldWaveStrength = envelope.oldPulseStrength
    elapsed += actual
    travel += actual * (0.42 + 0.31 * bass)
    wingPhase += actual * (14.0 + 18.0 * air)
    canvas.requestPaint()
  }

  // Quantize density to avoid reallocating the flock on every resize event.
  readonly property int count: Math.max(400, Math.min(760, 40 * Math.round(width / 68)))
  readonly property var birds: Flight.makeFlock(count)
  readonly property real wingspan: Math.max(4, Math.min(18, width * (height > width ? 0.0165 : 0.0135), height * 0.046))
  readonly property url atlas: Qt.resolvedUrl("starling-flight.png")
  // A bright album can still sit behind a dark sky. Tiny silhouettes need
  // contrast against the dimmed stage even when its first swatch is white.
  readonly property var ink: {
    const light = Api.luma(backdropColor)
    const floor = light > 0.40 ? light : 0.042
    const colors = tones.length ? tones : litTones
    return Api.diffuseSamples(colors.map(color => Api.stageInk(color, floor)), 0.055)
  }
  onInkChanged: canvas.requestPaint()
  onBirdsChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    objectName: "starlingCanvas"
    // Reduce Motion freezes spatial movement. Only the flock's light follows
    // the changing balance between high and low frequencies.
    opacity: root.calmLight ? Math.min(1, 0.81 + 0.22 * root.calmBalance + 0.11 * root.calmEnergy) : 1
    // A Retina backing store otherwise uploads several million transparent
    // pixels for a flock of tiny silhouettes on every wingbeat.
    readonly property real density: Math.min(2, Screen.devicePixelRatio)
    readonly property real reduction: Math.max(1, root.width * density / 2210, root.height * density / 1390)
    width: Math.ceil(root.width / reduction)
    height: Math.ceil(root.height / reduction)
    scale: reduction
    transformOrigin: Item.TopLeft
    antialiasing: true
    smooth: true
    Component.onCompleted: loadImage(root.atlas)
    onImageLoaded: requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || !width || !height || !isImageLoaded(root.atlas)) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!root.ink.length) return
      Flight.paint(ctx, width, height, root)
      const pigment = Api.paletteBrush(ctx, root.ink, 0, width)
      ctx.globalAlpha = 1
      ctx.globalCompositeOperation = "source-in"
      ctx.fillStyle = pigment
      ctx.fillRect(0, 0, width, height)
    }
  }
}
