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
    if (!(dt > 0) || !isFinite(dt)) return
    pending += Math.min(dt, 0.1)
    // A detached or software canvas stays at 30 Hz. The mesh can follow
    // the display clock without repainting or uploading a full-screen bitmap.
    const accelerated = Window.window && gpu.visible && gpu.status === ShaderEffect.Compiled
    // The GPU updates uniforms only. A 15 ms cutoff skipped alternate
    // frames on 90 Hz panels, making the flock lag behind the other effects.
    if (pending <= 0 || (!accelerated && pending < 1 / 30)) return
    const actual = accelerated ? pending : Math.floor(pending * 30) / 30
    pending -= actual
    const follow = 1 - Math.exp(-actual / (envelope.bass > bass ? 0.14 : 0.28))
    bass += (envelope.bass - bass) * follow
    // Bank as a group while the wings react to shorter treble accents.
    turn += (envelope.mid - turn) * (1 - Math.exp(-actual / 0.29))
    air += (envelope.high - air) * (1 - Math.exp(-actual / (envelope.high > air ? 0.095 : 0.18)))
    waveAge = envelope.pulseAge
    waveStrength = envelope.pulseStrength
    oldWaveAge = envelope.oldPulseAge
    oldWaveStrength = envelope.oldPulseStrength
    elapsed += actual
    travel += actual * (0.42 + 0.31 * bass)
    wingPhase += actual * (14.0 + 18.0 * air)
    if (fallback) canvas.requestPaint()
  }

  // Quantize density to avoid reallocating the flock on every resize event.
  readonly property int count: Math.max(400, Math.min(760, 40 * Math.round(width / 68)))
  readonly property var birds: fallback || !Window.window ? Flight.makeFlock(count) : []
  readonly property real wingspan: Math.max(4, Math.min(18, width * (height > width ? 0.0195 : 0.0135), height * 0.046))
  readonly property url atlas: Qt.resolvedUrl("starling-flight.png")
  // A bright album can still sit behind a dark sky. Tiny silhouettes need
  // contrast against the dimmed stage even when its first swatch is white.
  readonly property var ink: {
    const light = root.panoramic ? 0 : Api.luma(backdropColor)
    const colors = tones.length ? tones : litTones
    return Api.diffuseSamples(colors.map(c => Api.albumLight(c,
      light > .40 ? .15 + .12 * c.hslLightness : .65 + .21 * c.hslLightness)), .046)
  }
  onInkChanged: if (fallback) canvas.requestPaint()
  onBirdsChanged: if (fallback) canvas.requestPaint()

  property bool panoramic: false
  readonly property bool fallback: GraphicsInfo.api === GraphicsInfo.Software
    || GraphicsInfo.api === GraphicsInfo.Unknown || gpu.status === ShaderEffect.Error
    || wingImage.status === Image.Error
  readonly property real lightGain: calmLight
    ? Math.min(1, .81 + .22 * calmBalance + .11 * calmEnergy) : 1
  function tint(fraction) {
    return ink[Math.round(fraction * (ink.length - 1))] || "#cccccc"
  }
  Image {
    id: wingImage
    source: GraphicsInfo.api === GraphicsInfo.Software ? "" : root.atlas
    visible: false
    smooth: true
    mipmap: true
  }
  ShaderEffect {
    id: gpu
    objectName: "starlingMesh"
    anchors.fill: parent
    visible: !root.fallback && wingImage.status === Image.Ready && root.ink.length > 0
    opacity: root.lightGain
    mesh: GridMesh { resolution: Qt.size(3 * root.count - 1, 1) }
    readonly property vector4d viewport: Qt.vector4d(width, height, root.wingspan, root.count)
    readonly property vector4d clockData: Qt.vector4d(root.elapsed, root.travel, root.wingPhase, root.air)
    readonly property vector4d steering: Qt.vector4d(root.bass, root.turn, root.waveAge, root.waveStrength)
    readonly property vector4d trail: Qt.vector4d(root.oldWaveAge, root.oldWaveStrength,
      !root.panoramic && Api.luma(root.backdropColor) > .40 ? 1 : 0, root.panoramic ? 1 : 0)
    readonly property color tint0: root.tint(0)
    readonly property color tint1: root.tint(.125)
    readonly property color tint2: root.tint(.25)
    readonly property color tint3: root.tint(.375)
    readonly property color tint4: root.tint(.5)
    property var wingMap: wingImage
    vertexShader: "starling.vert.qsb"
    fragmentShader: "starling.frag.qsb"
  }

  Canvas {
    id: canvas
    objectName: "starlingCanvas"
    // Reduce Motion freezes spatial movement. Only the flock's light follows
    // the changing balance between high and low frequencies.
    visible: root.fallback
    opacity: root.lightGain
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
    function activate() {
      if (!visible) return
      if (isImageLoaded(root.atlas)) requestPaint()
      else loadImage(root.atlas)
    }
    Component.onCompleted: activate()
    onVisibleChanged: activate()
    onImageLoaded: requestPaint()
    onPaint: {
      if (!visible) return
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
