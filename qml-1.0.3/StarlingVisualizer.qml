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
  readonly property real underwingOpacity: 0.38 + 0.30 * Math.min(1, Api.luma(backdropColor) / 0.48)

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
    travel += actual * (0.080 + 0.040 * bass)
    wingPhase += actual * (6.8 + 8.2 * air)
    canvas.requestPaint()
  }

  readonly property var birds: Flight.makeFlock(Math.max(100, Math.min(350, Math.round(width / 3.7))))
  readonly property var bellyTones: Flight.bellyTones(tones, litTones)
  readonly property url atlas: Qt.resolvedUrl("starling-flight.png")
  property var flight: ({ foreground: [], middle: [] })
  onFlightChanged: { rim.requestPaint(); middle.requestPaint() }
  onBirdsChanged: canvas.requestPaint()
  onTonesChanged: canvas.requestPaint()
  onLitTonesChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    objectName: "starlingCanvas"
    readonly property real reduction: Math.max(1, root.width / 1440, root.height / 360)
    width: Math.ceil(root.width / reduction)
    height: Math.ceil(root.height / reduction)
    scale: reduction
    transformOrigin: Item.TopLeft
    antialiasing: true
    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || !width || !height) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (root.tones.length && root.litTones.length)
        root.flight = Flight.paint(ctx, width, height, root)
    }
  }

  Canvas {
    id: rim
    width: canvas.width
    height: canvas.height
    scale: canvas.reduction
    transformOrigin: Item.TopLeft
    antialiasing: true
    Component.onCompleted: loadImage(root.atlas)
    onImageLoaded: requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      if (!ctx || !width || !height || !isImageLoaded(root.atlas)) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!root.bellyTones.length) return
      // Rows four through seven store feather coverage separately from the
      // illustrated light in rows zero through three. The extra pigment on a
      // bright cover keeps the shaded side continuous down to the wing tips.
      for (const near of [false, true]) {
        const birds = near ? root.flight.foreground : root.flight.middle
        for (const bird of birds) {
          if (!bird || (!near && bird.size < 8)) continue
          const span = (near ? 2.75 : 3.22) * bird.size
          const ca = Math.cos(bird.angle), sa = Math.sin(bird.angle)
          const edge = Math.max(0.55, Math.min(1.55, 0.017 * span))
          ctx.setTransform(ca, sa, -sa, ca, bird.x * width, bird.y * height)
          ctx.globalAlpha = root.underwingOpacity * (near ? bird.fade : 0.76 * bird.light)
          ctx.drawImage(root.atlas, Math.round(bird.frame) * 96, (bird.pose + 4) * 96, 96, 96,
                        -span * (near ? 0.5 : 0.49), -span * (near ? 0.5 : 0.52) + edge, span, span)
        }
      }
      ctx.resetTransform()
      const pigment = ctx.createLinearGradient(0, 0, width, 0)
      for (let i = 0; i < root.bellyTones.length; i++)
        pigment.addColorStop(i / Math.max(1, root.bellyTones.length - 1), root.bellyTones[i])
      ctx.globalAlpha = 1
      ctx.globalCompositeOperation = "source-in"
      ctx.fillStyle = pigment
      ctx.fillRect(0, 0, width, height)
    }
  }

  Canvas {
    id: middle
    width: canvas.width
    height: canvas.height
    scale: canvas.reduction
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
      if (!root.litTones.length) return
      // Layer the source masks from far to near. Translucent wings allow
      // highlights behind them to survive in the densest part of a turn.
      for (const bird of root.flight.middle) {
        const span = 3.22 * bird.size
        const ca = Math.cos(bird.angle), sa = Math.sin(bird.angle)
        ctx.setTransform(ca, sa, -sa, ca, bird.x * width, bird.y * height)
        ctx.globalAlpha = bird.light
        ctx.drawImage(root.atlas, bird.frame * 96, bird.pose * 96, 96, 96,
                      -span * 0.49, -span * 0.52, span, span)
      }
      ctx.resetTransform()
      const pigment = ctx.createLinearGradient(0, 0, width, 0)
      for (let i = 0; i < root.litTones.length; i++)
        pigment.addColorStop(i / Math.max(1, root.litTones.length - 1), root.litTones[i])
      ctx.globalAlpha = 1
      ctx.globalCompositeOperation = "source-in"
      ctx.fillStyle = pigment
      ctx.fillRect(0, 0, width, height)
    }
  }

  Repeater {
    model: 5
    Canvas {
      id: portrait
      required property int index
      readonly property var bird: root.flight.foreground[index]
      width: 96
      height: 96
      x: bird ? root.width * bird.x - width / 2 : 0
      y: bird ? root.height * bird.y - height / 2 : 0
      scale: bird ? 2.75 * bird.size * canvas.reduction / width : 1
      rotation: bird ? bird.angle * 180 / Math.PI : 0
      opacity: bird ? bird.fade : 0
      visible: !!bird
      antialiasing: true
      smooth: true
      Component.onCompleted: loadImage(root.atlas)
      onImageLoaded: requestPaint()
      onBirdChanged: if (bird) requestPaint()
      onPaint: {
        const ctx = getContext("2d")
        if (!ctx || !bird || !isImageLoaded(root.atlas)) return
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        const frame = Math.floor(bird.frame), fraction = bird.frame - frame
        const row = bird.pose * height
        // Blend adjacent shoulder-warped masks, then tint their actual
        // feather and breast shading with the album shade at this position.
        ctx.globalAlpha = 1 - fraction
        ctx.drawImage(root.atlas, frame * width, row, width, height, 0, 0, width, height)
        if (fraction > 0) {
          ctx.globalCompositeOperation = "lighter"
          ctx.globalAlpha = fraction
          ctx.drawImage(root.atlas, Math.min(16, frame + 1) * width, row, width, height, 0, 0, width, height)
        }
        ctx.globalAlpha = 1
        ctx.globalCompositeOperation = "source-in"
        ctx.fillStyle = bird.ink
        ctx.fillRect(0, 0, width, height)
      }
    }
  }
}
