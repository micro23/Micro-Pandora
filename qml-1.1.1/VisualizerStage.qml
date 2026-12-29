pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: stage
  required property Item controller
  required property AudioEnvelope runningEnvelope
  required property AudioEnvelope quietEnvelope
  readonly property bool showingMirror: mirror.visible
  readonly property bool trackPeaks: spectrum.visible
  readonly property bool echoActive: echoLoader.selected && !!echoLoader.item && echoLoader.item.history.length > 0
  readonly property real sceneHeight: scene.anchors.bottomMargin + scene.height
    + (controller.displayMode === 5 ? scene.echoSkyPad : 0)
  readonly property real fanClearance: prism.fanClearance

  function samplePrism(next, changed) {
    if (prism.motionEnabled && (changed || !prism.previousBands.length)) prism.sample(next)
  }

  function advanceFlock(dt) {
    if (flockLoader.selected && flockLoader.item) flockLoader.item.advance(dt)
  }

  // Light the pigment before diffusion. A black background can occupy
  // most of a cover, leaving only a small region of colored lettering.
  readonly property var nebulaTones: {
    if (!nebula.visible) return []
    const lamps = Api.albumLamps(controller.swatches)
    const stops = controller.colorStops.map(stop => {
      const c = stop.color
      const pigment = c.hslLightness < .10 && Api.chroma(c) < .065 ? lamps.key : c
      return { at: stop.at, color: Api.albumLight(pigment, .42 + .26 * c.hslLightness) }
    })
    return Api.diffuseSamples(Api.gradientSamples(stops, controller.canvasSamples, "color"), .074)
  }
  readonly property var nebulaGlints: nebulaTones.map(c => Qt.tint(c, Qt.rgba(1, 1, 1, .35)))

  // Each row is a mirrored ramp. Convert each pigment to text only once,
  // then mirror the encoded pixels, retaining the center pixel on odd widths.
  function paletteUrl(rows) {
    const width = rows[0].length
    const pixels = []
    for (const row of rows) {
      if (row.length !== width) return ""
      const half = []
      for (let i = 0; i < Math.ceil(width / 2); ++i) {
        const c = row[i]
        half.push(Math.round(c.r * 255) + " " + Math.round(c.g * 255) + " " + Math.round(c.b * 255))
      }
      pixels.push(half.join("\n"), half.slice(0, Math.floor(width / 2)).reverse().join("\n"))
    }
    return "data:image/x-portable-pixmap," + encodeURIComponent(
      "P3\n" + width + " " + rows.length + "\n255\n" + pixels.join("\n") + "\n")
  }

  // Keep only this cover's encoded ramps. Revisiting an effect (including
  // Random rotation) must not resample thousands of colors on the UI thread.
  // A cover or background change replaces the entire memo in one binding.
  readonly property var ramps: ({colors: controller.colorStops, materials: controller.materialStops})

  // Three rows carry the same weighted positions for pigment, outline and glint.
  Image {
    id: strip
    objectName: "visualizerPaletteStrip"
    visible: false
    smooth: true
    cache: true
    source: {
      if (stage.controller.software || !(spectrum.visible || mirror.visible || echoLoader.active
            || (orbit.visible && !orbit.appleSurface)) || !stage.controller.colorStops.length) return ""
      const memo = stage.ramps
      if (!memo.standard) {
        const width = 1024
        memo.standard = stage.paletteUrl([Api.gradientSamples(memo.colors, width, "color"),
          Api.gradientSamples(memo.materials, width, "edge"),
          Api.gradientSamples(memo.materials, width, "shine")])
      }
      return memo.standard
    }
  }

  // Native Fire Stick's 512×4 palette layout, restricted to Orbit.
  Image {
    id: fireOrbitStrip
    visible: false
    cache: true
    smooth: true
    source: {
      if (!orbit.appleSurface || !orbit.visible || stage.controller.software || !stage.controller.colorStops.length)
        return ""
      const memo = stage.ramps
      if (memo.orbit) return memo.orbit
      const width = 512
      const tones = Api.gradientSamples(memo.colors, width, "color")
      const edge = tones.map(c => Qt.tint(c, Qt.rgba(1,1,1,.08)))
      const shine = tones.map(c => Qt.tint(c, Qt.rgba(1,1,1,.43)))
      const sky = Api.diffuseSamples(tones, .28)
      memo.orbit = stage.paletteUrl([tones, edge, shine, sky])
      return memo.orbit
    }
  }

  Image {
    id: diffuseStrip
    visible: false
    smooth: true
    cache: true
    source: {
      if (stage.controller.software || !nebula.visible || !stage.nebulaTones.length) return ""
      // Keep the same 3-row texture convention as the native shader.
      return stage.paletteUrl([stage.nebulaTones, stage.nebulaTones, stage.nebulaGlints])
    }
  }

  Item {
    id: renderLayer
    readonly property int fadeMs: stage.controller.motionAllowed ? Commons.Style.duration(300) : 0

    clip: true

    // Software Shape rendering scales down on 4K displays; GPU shaders run at native resolution.
    width: stage.controller.width / stage.controller.canvasScale
    height: stage.controller.height / stage.controller.canvasScale
    scale: stage.controller.canvasScale
    transformOrigin: Item.TopLeft
    visible: stage.controller.visualizing && stage.controller.active

    readonly property real centerHeight: stage.controller.centerHeight / stage.controller.canvasScale
    readonly property real protectedCenterX: stage.controller.protectedCenterX / stage.controller.canvasScale
    readonly property real protectedWidth: stage.controller.protectedWidth / stage.controller.canvasScale
    readonly property real targetCenterX: stage.controller.targetCenterX / stage.controller.canvasScale
    function heightLimit(x, bandWidth) {
      return stage.controller.heightLimit(x * stage.controller.canvasScale,
        bandWidth * stage.controller.canvasScale) / stage.controller.canvasScale
    }

    SpectrumField {
      id: spectrum
      readonly property AudioEnvelope drive: visible ? runningEnvelope : quietEnvelope
      glintTones: Api.gradientSamples(stage.controller.materialStops, bands, "shine")
      paletteTexture: strip
      anchors.fill: parent
      lyricsBelow: stage.controller.lyricsBelow
      levels: visible ? stage.controller.displayLevels : []
      peaks: visible ? stage.controller.peakLevels : []
      tones: Api.gradientSamples(stage.controller.materialStops, bands, "glass")
      litTones: Api.gradientSamples(stage.controller.materialStops, bands, "edge")
      heightLimit: renderLayer.heightLimit
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: drive.phase
      flash: drive.flash
      waveAge: drive.pulseAge
      beatStrength: drive.pulseStrength
      bass: drive.bass
      highLevel: drive.high
      lyricPulse: drive.lyricPulse
      lyricPresence: drive.lyricPresence
      vocal: drive.vocal
      mid: stage.controller.linearTones[Math.floor(stage.controller.linearTones.length / 2)] || stage.controller.dimColor
      playing: stage.controller.playing
      opacity: stage.controller.displayMode === 0 ? 1 : 0
      visible: stage.controller.displayMode === 0 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: renderLayer.fadeMs; easing.type: Easing.OutCubic }
      }
    }

    MirrorRibbon {
      id: mirror
      readonly property AudioEnvelope drive: visible ? runningEnvelope : quietEnvelope
      glintTones: stage.controller.canvasGlints
      paletteTexture: strip
      anchors.fill: parent
      lyricsBelow: stage.controller.lyricsBelow
      centerHeight: renderLayer.centerHeight
      heightLimit: renderLayer.heightLimit
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: drive.phase
      flash: drive.flash
      bass: drive.bass
      mid: drive.mid
      high: drive.high
      midAccent: drive.midAccent
      highAccent: drive.highAccent
      waveAge: drive.pulseAge
      beatStrength: drive.pulseStrength
      lyricPulse: drive.lyricPulse
      lyricPresence: drive.lyricPresence
      vocal: drive.vocal
      bands0: drive.bands0
      bands1: drive.bands1
      bands2: drive.bands2
      bands3: drive.bands3
      opacity: stage.controller.displayMode === 1 ? 1 : 0
      visible: stage.controller.displayMode === 1 || opacity > 0.01
      tones: Api.gradientSamples(stage.controller.materialStops, stage.controller.canvasSamples, "silk")
      litTones: stage.controller.canvasEdges
      playing: stage.controller.playing

      Behavior on opacity {
        NumberAnimation { duration: renderLayer.fadeMs; easing.type: Easing.OutCubic }
      }
    }

    OrbitBands {
      id: orbit
      paletteTexture: strip
      firePaletteTexture: fireOrbitStrip
      objectName: "orbitVisualizer"
      orbitLight: stage.controller.orbitGlow
      originX: stage.controller.targetCenterX / stage.controller.canvasScale
      moving: stage.controller.motionAllowed && stage.controller.displayMode === 2
      fullscreen: stage.controller.immersive || stage.controller.Window.window && stage.controller.Window.window.visibility === Window.FullScreen
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Math.min(renderLayer.height, renderLayer.centerHeight *
        (fullscreen ? (stage.controller.lyricsBelow ? 1.37 : 1.65) : 1.22))
      opacity: stage.controller.displayMode === 2 ? 1 : 0
      visible: stage.controller.displayMode === 2 || opacity > 0.01
      levels: visible ? stage.controller.displayLevels : []
      tones: stage.controller.canvasTones
      litTones: stage.controller.canvasEdges
      envelope: visible ? runningEnvelope : quietEnvelope

      Behavior on opacity {
        NumberAnimation { duration: renderLayer.fadeMs; easing.type: Easing.OutCubic }
      }
    }

    NebulaVisualizer {
      id: nebula
      readonly property AudioEnvelope drive: visible ? runningEnvelope : quietEnvelope
      paletteTexture: diffuseStrip
      anchors.fill: parent
      tones: stage.nebulaTones
      litTones: stage.nebulaGlints
      playing: stage.controller.playing
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: stage.controller.nebulaClock
      bass: drive.bass
      mid: drive.mid
      high: drive.high
      // The envelope holds the last attack amplitude for traveling waves.
      // Fade this pulse too, so a single kick cannot light the cloud forever.
      kick: Math.min(1, .91 * drive.flash + .32 * drive.pulseStrength * (1 - drive.pulseAge))
      voice: drive.vocal
      treble: drive.highAccent
      beatAge: drive.pulseAge
      immersive: stage.controller.immersive || stage.controller.Window.window && stage.controller.Window.window.visibility === Window.FullScreen
        && !stage.controller.lyricsBelow
      lowerBands: drive.lowerBands
      upperBands: drive.upperBands
      opacity: stage.controller.displayMode === 6 ? 1 : 0
      visible: stage.controller.displayMode === 6 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: renderLayer.fadeMs; easing.type: Easing.OutCubic }
      }
    }

    PrismVisualizer {
      id: prism
      immersive: stage.controller.immersive
      coverTones: Api.gradientSamples(stage.controller.materialStops, 8, "edge")
      fanClearance: Math.max(0, Math.min(height * 0.20,
        (renderLayer.height - height) / 2))
      anchors.bottomMargin: fanClearance
      motionEnabled: stage.controller.displayMode === 7 && stage.controller.animateLevels
      anchors.bottom: parent.bottom
      x: renderLayer.targetCenterX - width / 2
      width: Math.max(0, Math.min(2 * Math.min(renderLayer.targetCenterX,
        renderLayer.width - renderLayer.targetCenterX), height * 7))
      height: Math.min(renderLayer.height, renderLayer.centerHeight * 1.10)
      envelope: visible ? runningEnvelope : quietEnvelope
      opacity: stage.controller.displayMode === 7 ? 1 : 0
      visible: stage.controller.displayMode === 7 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: renderLayer.fadeMs; easing.type: Easing.OutCubic }
      }
    }
  }

  // Center Starling and Echo on the play button and fit them in the space on both sides.
  Item {
    id: scene
    objectName: "visualizerScene"
    // Give the live bars room to peak, keeping the compact track details readable.
    readonly property real echoSkyPad: Math.min(height * 0.72, Math.max(0, y),
      Math.max(height * 0.15, y - Commons.Style.space(168)))
    x: stage.controller.targetCenterX - width / 2
    width: Math.max(0, 2 * Math.min(stage.controller.targetCenterX, stage.controller.width - stage.controller.targetCenterX))
    height: stage.controller.immersive ? stage.controller.height : Math.min(stage.controller.height, stage.controller.centerHeight, width * 0.34)
    anchors.bottom: parent.bottom
    anchors.bottomMargin: stage.controller.immersive ? 0 : stage.controller.lyricsBelow ? Commons.Style.space(8) : Commons.Style.space(18)
    visible: renderLayer.visible

    EffectLoader {
      id: flockLoader
      objectName: "flockLoader"
      selected: stage.controller.displayMode === 4
      fadeMs: renderLayer.fadeMs
      sourceComponent: StarlingVisualizer {
        panoramic: stage.controller.immersive
        backdropColor: stage.controller.backdropColor
        tones: stage.controller.canvasTones
        litTones: stage.controller.canvasEdges
        envelope: runningEnvelope
      }
    }

    EffectLoader {
      id: echoLoader
      objectName: "echoLoader"
      selected: stage.controller.displayMode === 5
      fadeMs: renderLayer.fadeMs
      sourceComponent: EchoVisualizer {
        id: echo
        skyPad: scene.echoSkyPad
        pillarTones: Api.gradientSamples(stage.controller.materialStops, rearBands, "glass")
        pillarEdges: Api.gradientSamples(stage.controller.materialStops, rearBands, "shine")
        paletteTexture: strip
        tones: Api.gradientSamples(stage.controller.materialStops, stage.controller.canvasSamples, "terrain")
        crestTones: stage.controller.canvasGlints
        running: stage.controller.animateLevels
        phase: runningEnvelope.phase
        flash: runningEnvelope.flash
        waveAge: runningEnvelope.pulseAge
        beatStrength: runningEnvelope.pulseStrength
        highLevel: runningEnvelope.high
        lyricPulse: runningEnvelope.lyricPulse
        lyricPresence: runningEnvelope.lyricPresence
        vocal: runningEnvelope.vocal

        Connections {
          target: stage.controller
          enabled: echoLoader.selected && echo.running
          function onDisplayFrame(bands, elapsed) { echo.sample(bands, elapsed) }
        }
      }
    }
  }
}
