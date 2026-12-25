pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root

  property bool playing: false
  property bool active: visible
  property string streamName: ""
  property bool immersive: false
  property bool lyricsBelow: false
  clip: lyricsBelow
  property var swatches: [{color: String(Commons.Color.accent), weight: 1}]
  property color dimColor: Commons.Color.muted
  property int barCount: 56
  property real centerHeight: height
  property real protectedWidth: 0
  property real protectedCenterX: width / 2
  // Content can be narrower than the player when its stations sidebar is open.
  // Keep visualizer geometry aligned with the transport control in the full window.
  property real targetCenterX: width / 2
  property int lyricWordIndex: -1
  property bool lyricSinging: false
  property int modeIndex: 0
  property color backdropColor: "#111111"
  readonly property var colorStops: Api.paletteStops(swatches, backdropColor)
  readonly property color coverLight: {
    if (!colorStops.length) return dimColor
    // Choose the lightest artwork glint that still reads on the backdrop.
    const backdrop = Api.luma(backdropColor)
    let best = colorStops[0].color
    let bestScore = -1
    for (const stop of colorStops) {
      const value = Api.luma(stop.color)
      const contrast = (Math.max(value, backdrop) + 0.05) / (Math.min(value, backdrop) + 0.05)
      const score = contrast >= 2.4 ? 3 + value : contrast
      if (score > bestScore) {
        bestScore = score
        best = stop.color
      }
    }
    return best
  }
  readonly property var linearTones: Api.gradientSamples(colorStops, barCount, "color")
  readonly property var litTones: Api.gradientSamples(materialStops, barCount, "edge")
  // The cover supplies the strength of a specular reflection. Keep its hue
  // in the local ink so a rare teal or orange never lights the entire stage.
  readonly property var materialStops: {
    const lamp = Math.max(coverLight.r, coverLight.g, coverLight.b)
    const background = Api.luma(backdropColor)
    const glint = background < 0.18 ? Qt.rgba(1, 1, 1, 0.18 + lamp * 0.19)
                                    : Qt.rgba(0, 0, 0, 0.42)
    return colorStops.map(stop => {
      const edge = Api.stageInk(stop.ink, background)
      const shine = Qt.tint(edge, glint)
      const glass = Qt.tint(stop.color, Qt.rgba(edge.r, edge.g, edge.b, 0.38))
      const silk = Qt.tint(stop.color, Qt.rgba(edge.r, edge.g, edge.b, 0.42))
      const terrain = Qt.tint(stop.color, Qt.rgba(edge.r, edge.g, edge.b, 0.52))
      return {at: stop.at, edge, shine, glass, silk, terrain}
    })
  }
  // A continuous canvas gradient has no relation to the number of audio bins.
  // Retain the midpoint and narrow color regions between discrete meters.
  readonly property int canvasSamples: 129
  readonly property var canvasTones: Api.gradientSamples(colorStops, canvasSamples, "color")
  readonly property var canvasEdges: Api.gradientSamples(materialStops, canvasSamples, "edge")
  readonly property var canvasGlints: Api.gradientSamples(materialStops, canvasSamples, "shine")
  // Diffuse gas blends neighboring pigments rather than reusing hard bar stops.
  readonly property var nebulaTones: nebula.visible ? Api.diffuseSamples(canvasTones, .16) : []
  readonly property var nebulaGlints: nebula.visible ? Api.diffuseSamples(canvasGlints, .16) : []
  property real nebulaClock: 0
  FrameAnimation {
    running: root.displayMode === 6 && root.animateLevels
    onTriggered: root.nebulaClock += Math.min(frameTime, .064)
  }
  // Persisted IDs stay stable independently of the picker order.
  readonly property var modeLabels: ["Spectrum", "Mirror", "Orbit", "Off", "Starling", "Echo", "Nebula", "Prism", "Random"]
  readonly property int randomId: 8
  readonly property var effects: [0, 1, 2, 4, 5, 6, 7]
  readonly property var modeOrder: effects.concat([randomId, 3])
  readonly property var modeNames: modeOrder.map(id => modeLabels[id])
  readonly property int modeSlot: modeOrder.indexOf(modeIndex)
  readonly property string modeName: modeLabels[modeIndex] || "Spectrum"
  readonly property bool visualizing: modeIndex !== 3
  // Only the selection is persisted. Shuffle without replacement so each
  // effect plays once per cycle and a new cycle never repeats the last one.
  readonly property int displayMode: modeIndex === randomId ? rotation.current : modeIndex
  property bool rotationVisible: active
  function advanceRandom() {
    if (modeIndex !== randomId) return
    const remaining = rotation.remaining.length ? rotation.remaining.slice() : effects.slice()
    let index = Math.floor(Math.random() * remaining.length)
    if (remaining[index] === rotation.current && remaining.length > 1)
      index = (index + 1 + Math.floor(Math.random() * (remaining.length - 1))) % remaining.length
    rotation.current = remaining.splice(index, 1)[0]
    rotation.remaining = remaining
  }
  onModeIndexChanged: {
    if (!initialized) return
    if (modeIndex === randomId) advanceRandom()
    else {
      rotation.remaining = []
      rotation.current = modeIndex
    }
  }
  SequentialAnimation {
    id: rotation
    property int current: 0
    property var remaining: []
    running: root.modeIndex === root.randomId
    paused: running && !(root.rotationVisible && root.playing)
    loops: Animation.Infinite
    PauseAnimation { duration: 30000 }
    ScriptAction { script: root.advanceRandom() }
  }
  // Leave room below the track details for the flock and the rear row of Echo.
  readonly property real reservedHeight: displayMode === 4 || displayMode === 5
    ? scene.anchors.bottomMargin + scene.height + (displayMode === 5 ? scene.echoSkyPad : 0)
    : displayMode === 7 ? centerHeight + prism.fanClearance * canvasScale
    : centerHeight * (displayMode === 2 ? 1 : lyricsBelow ? 0.85 : 0.72)
  readonly property bool shouldCapture: active && playing && visualizing && streamName !== ""
  property bool initialized: false
  property string monitor: ""
  property int captureFailures: 0

  property var levels: blankLevels()
  property var displayLevels: blankLevels()
  property var peakLevels: blankLevels()
  property var heldLevels: []
  property bool settling: false
  // The selected visualizer runs at full motion during active playback.
  // Audio-route startup affects reactive bars, not Orbit's mechanical roll.
  readonly property bool motionAllowed: active && playing && visualizing
  readonly property bool animateLevels: shouldCapture && motionAllowed
  readonly property bool trackPeaks: spectrum.visible
  signal displayFrame(var bands, real elapsed)
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property real canvasScale: 1
  readonly property real stageEnergy: animateLevels ? audioEnv.energy : 0

  readonly property string runner: Api.helperPath(Qt.resolvedUrl("../helpers/audio-monitor"))

  function nextModeId() {
    return modeOrder[(modeSlot + 1) % modeOrder.length]
  }

  function nextMode() {
    selectMode(nextModeId())
  }

  function selectMode(index) {
    if (index >= 0 && index < modeLabels.length) modeIndex = index
  }

  function refreshMonitor() {
    if (!shouldCapture || monitorProc.running) return
    monitorProc.target = streamName
    monitorProc.command = [runner, "--stream-monitor", streamName]
    monitorProc.running = true
  }

  function stopCapture() {
    if (!spectrumProcess.running) return
    spectrumProcess.stopping = true
    spectrumProcess.running = false
  }

  function stopMonitor() {
    if (!monitorProc.running) return
    monitorProc.stopping = true
    monitorProc.running = false
  }

  function restartMonitor() {
    monitor = ""
    if (monitorProc.running) stopMonitor()
    else Qt.callLater(refreshMonitor)
  }

  function startCapture() {
    if (!shouldCapture || !monitor || captureRetry.running || spectrumProcess.running || spectrumProcess.stopping) return
    spectrumProcess.currentMonitor = monitor
    spectrumProcess.command = [runner, "--stream-source"].concat(monitor.split(" "))
    spectrumProcess.running = true
  }
  onStreamNameChanged: {
    if (!initialized) return
    captureRetry.stop()
    nebulaClock = 0
    restartMonitor()
    captureFailures = 0
    stopCapture()
    heldLevels = []
    audioEnv.reset()
    levels = blankLevels()
    refreshMonitor()
  }

  onShouldCaptureChanged: {
    if (!initialized) return
    if (shouldCapture) {
      captureFailures = 0
      restartMonitor()
    } else {
      captureRetry.stop()
      stopMonitor()
      monitor = ""
      stopCapture()
      heldLevels = []
      audioEnv.reset()
      levels = blankLevels()
      displayLevels = levels
      peakLevels = levels
      settling = false
    }
  }
  Component.onCompleted: {
    initialized = true
    if (modeIndex === randomId) advanceRandom()
    else rotation.current = modeIndex
    refreshMonitor()
  }

  function blankLevels() {
    var out = []
    for (var i = 0; i < barCount; i++) out.push(0)
    return out
  }

  function parseFrame(line) {
    var parts = String(line || "").replace(/;+$/, "").trim().split(";")
    if (parts.length < barCount) return
    captureFailures = 0
    var next = []
    var changed = levels.length !== barCount
    for (var i = 0; i < root.barCount; i++) {
      var raw = Number(parts[i] || 0)
      if (!isFinite(raw)) raw = 0
      // showfreqs already compresses amplitude with a cube root. Keep
      // dynamics while making quieter upper harmonics legible.
      var tilt = 1.25 + 0.45 * i / Math.max(1, barCount - 1)
      var unit = Api.clampUnit((raw - 2) / 98)
      var level = unit * tilt / (1 + (tilt - 1) * unit)
      next.push(level)
      changed = changed || level !== levels[i]
    }
    if (changed) {
      levels = next
      if (animateLevels)
        heldLevels = next.map((value, i) => Math.max(value, heldLevels[i] || 0))
    }
    // A repeated input cannot trigger a rising edge. Always prime a new
    // detector after activation even if the signal was already steady.
    if (prism.motionEnabled && (changed || !prism.previousBands.length)) prism.sample(next)
    if (audioEnv.active && (changed || !audioEnv.previous.length)) audioEnv.sample(next)
    else if (shouldCapture && changed) audioEnv.updateBands(next)
  }

  function settleLevels(seconds) {
    const dt = Math.min(0.064, Math.max(0, seconds))
    const pitchHalo = displayMode === 2 || displayMode === 6
    const attack = 1 - Math.exp(-dt / (pitchHalo ? 0.086 : displayMode === 7 ? 0.16 : 0.075))
    const release = 1 - Math.exp(-dt / (pitchHalo ? 0.275 : displayMode === 7 ? 0.36 : 0.23))
    const holdDecay = Math.exp(-dt / 0.070)
    const peakAttack = 1 - Math.exp(-dt / 0.035)
    const source = levels, heldSource = heldLevels, previousLevels = displayLevels
    const oldPeaks = trackPeaks ? peakLevels : null
    const next = [], held = [], peaks = []
    let moving = false
    for (let i = 0; i < barCount; ++i) {
      const input = source[i] || 0
      const target = Math.max(input, heldSource[i] || 0)
      const previous = previousLevels[i] || 0
      let value = previous + (target - previous) * (target > previous ? attack : release)
      const remaining = target * holdDecay
      held.push(remaining > 0.001 ? remaining : 0)
      if (held[i] <= input && Math.abs(value - input) < 0.001) value = input
      next.push(value)
      moving = moving || value !== input || held[i] > input
      if (oldPeaks) {
        const old = oldPeaks[i] || 0
        const peak = Math.max(value, target > old ? old + (target - old) * peakAttack : old - dt * 0.78)
        peaks.push(peak)
        moving = moving || Math.abs(peak - value) > 0.001
      }
    }
    displayLevels = next
    heldLevels = held
    if (oldPeaks) peakLevels = peaks
    settling = moving
  }

  onTrackPeaksChanged: if (trackPeaks) peakLevels = displayLevels

  onLevelsChanged: {
    if (animateLevels) settling = true
    else {
      displayLevels = levels
      peakLevels = levels
    }
  }

  onAnimateLevelsChanged: {
    if (!animateLevels) {
      heldLevels = []
      settling = false
      displayLevels = levels
      peakLevels = levels
    }
  }

  FrameAnimation {
    running: root.animateLevels && (root.settling || audioEnv.moving
      || (echoLoader.item && echoLoader.item.history.length > 0))
    onTriggered: {
      const dt = Math.min(0.064, frameTime)
      const changed = root.settling
      if (changed) root.settleLevels(dt)
      audioEnv.present(root.displayLevels, dt, changed)
      if (flockLoader.item) flockLoader.item.advance(dt)
      if (root.displayMode === 5) root.displayFrame(root.displayLevels, dt)
    }
  }

  // Keep hidden effects detached from the per-frame audio bindings. During
  // a crossfade both visible effects continue to receive live values.
  AudioEnvelope { id: silence }
  AudioEnvelope {
    id: audioEnv
    active: root.animateLevels
    fineEnabled: mirror.visible
    // A paused switch to Mirror has no subsequent audio tick to seed it.
    onFineEnabledChanged: if (fineEnabled && root.initialized) updateFine(root.displayLevels)
    lyricWordIndex: root.lyricWordIndex
    lyricSinging: root.lyricSinging
  }

  function heightLimit(barCenter, barWidth) {
    var center = protectedCenterX
    var sideWidth = barCenter < center
      ? center - protectedWidth / 2
      : width - (center + protectedWidth / 2)
    if (sideWidth <= 0) return centerHeight

    var gap = Math.abs(barCenter - center) - (protectedWidth + barWidth) / 2
    var shoulder = Math.min(Commons.Style.space(96), sideWidth * 0.6)
    if (shoulder <= 0) return centerHeight
    var progress = Math.max(0, Math.min(1, gap / shoulder))
    var eased = progress * progress * (3 - 2 * progress)
    return centerHeight + (height - centerHeight) * eased
  }

  Timer {
    interval: 4000
    repeat: true
    running: root.shouldCapture
    onTriggered: root.refreshMonitor()
  }

  Timer {
    id: captureRetry
    // A new track can get a different stream index on the same output.
    onTriggered: root.refreshMonitor()
  }

  Process {
    id: monitorProc
    property string target: ""
    property bool stopping: false
    stdout: StdioCollector { id: monitorOutput; waitForEnd: true }
    onExited: function(code) {
      if (stopping) {
        stopping = false
        if (root.shouldCapture) Qt.callLater(root.refreshMonitor)
        return
      }
      if (!root.shouldCapture) return
      if (target !== root.streamName) {
        root.refreshMonitor()
        return
      }
      var next = code === 0 ? monitorOutput.text.trim() : ""
      if (!/^[A-Za-z0-9_.:-]+\.monitor [0-9]{1,10}$/.test(next)) next = ""
      if (next !== root.monitor) {
        root.heldLevels = []
        audioEnv.reset()
        root.levels = root.blankLevels()
        root.monitor = next
        captureRetry.stop()
        root.captureFailures = 0
        root.stopCapture()
      }
      root.startCapture()
    }
  }

  Process {
    id: spectrumProcess
    property bool stopping: false
    property string currentMonitor: ""
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) {
        if (root.shouldCapture && !spectrumProcess.stopping && spectrumProcess.currentMonitor === root.monitor) root.parseFrame(line)
      }
    }
    onExited: {
      var interrupted = stopping
      stopping = false
      if (!root.shouldCapture) return
      if (interrupted || currentMonitor !== root.monitor) {
        Qt.callLater(root.startCapture)
        return
      }
      root.heldLevels = []
      root.levels = root.blankLevels()
      audioEnv.reset()
      root.captureFailures = Math.min(5, root.captureFailures + 1)
      captureRetry.interval = Math.min(15000, 1000 * Math.pow(2, root.captureFailures - 1))
      captureRetry.restart()
    }
  }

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
  readonly property var ramps: ({colors: colorStops, materials: materialStops})

  // Three rows carry the same weighted positions for pigment, outline and glint.
  Image {
    id: strip
    objectName: "visualizerPaletteStrip"
    visible: false
    smooth: true
    cache: true
    source: {
      if (root.software || !(spectrum.visible || mirror.visible || echoLoader.active
            || (orbit.visible && !orbit.appleSurface)) || !root.colorStops.length) return ""
      const memo = root.ramps
      if (!memo.standard) {
        const width = 1024
        memo.standard = root.paletteUrl([Api.gradientSamples(memo.colors, width, "color"),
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
      if (!orbit.appleSurface || !orbit.visible || root.software || !root.colorStops.length)
        return ""
      const memo = root.ramps
      if (memo.orbit) return memo.orbit
      const width = 512
      const tones = Api.gradientSamples(memo.colors, width, "color")
      const edge = tones.map(c => Qt.tint(c, Qt.rgba(1,1,1,.08)))
      const shine = tones.map(c => Qt.tint(c, Qt.rgba(1,1,1,.43)))
      const sky = Api.diffuseSamples(tones, .28)
      memo.orbit = root.paletteUrl([tones, edge, shine, sky])
      return memo.orbit
    }
  }

  Image {
    id: diffuseStrip
    visible: false
    smooth: true
    cache: true
    source: {
      if (root.software || !nebula.visible || !root.nebulaTones.length) return ""
      // Keep the same 3-row texture convention as the native shader.
      return root.paletteUrl([root.nebulaTones, root.nebulaTones, root.nebulaGlints])
    }
  }

  Item {
    id: renderLayer

    clip: true

    // Software Shape rendering scales down on 4K displays; GPU shaders run at native resolution.
    width: root.width / root.canvasScale
    height: root.height / root.canvasScale
    scale: root.canvasScale
    transformOrigin: Item.TopLeft
    visible: root.visualizing

    readonly property real centerHeight: root.centerHeight / root.canvasScale
    readonly property real protectedCenterX: root.protectedCenterX / root.canvasScale
    readonly property real protectedWidth: root.protectedWidth / root.canvasScale
    readonly property real targetCenterX: root.targetCenterX / root.canvasScale
    function heightLimit(x, bandWidth) {
      return root.heightLimit(x * root.canvasScale,
        bandWidth * root.canvasScale) / root.canvasScale
    }

    SpectrumField {
      id: spectrum
      readonly property AudioEnvelope drive: visible ? audioEnv : silence
      glintTones: Api.gradientSamples(root.materialStops, bands, "shine")
      paletteTexture: strip
      anchors.fill: parent
      lyricsBelow: root.lyricsBelow
      levels: visible ? root.displayLevels : []
      peaks: visible ? root.peakLevels : []
      tones: Api.gradientSamples(root.materialStops, bands, "glass")
      litTones: Api.gradientSamples(root.materialStops, bands, "edge")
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
      mid: root.linearTones[Math.floor(root.linearTones.length / 2)] || root.dimColor
      playing: root.playing
      opacity: root.displayMode === 0 ? 1 : 0
      visible: root.displayMode === 0 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
      }
    }

    MirrorRibbon {
      id: mirror
      readonly property AudioEnvelope drive: visible ? audioEnv : silence
      glintTones: root.canvasGlints
      paletteTexture: strip
      anchors.fill: parent
      lyricsBelow: root.lyricsBelow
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
      opacity: root.displayMode === 1 ? 1 : 0
      visible: root.displayMode === 1 || opacity > 0.01
      tones: Api.gradientSamples(root.materialStops, root.canvasSamples, "silk")
      litTones: root.canvasEdges
      playing: root.playing

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic }
      }
    }

    OrbitBands {
      id: orbit
      paletteTexture: strip
      firePaletteTexture: fireOrbitStrip
      objectName: "orbitVisualizer"
      originX: root.targetCenterX / root.canvasScale
      moving: root.motionAllowed && root.displayMode === 2
      fullscreen: root.immersive || root.Window.window && root.Window.window.visibility === Window.FullScreen
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Math.min(renderLayer.height, renderLayer.centerHeight *
        (fullscreen ? (root.lyricsBelow ? 1.37 : 1.65) : 1.22))
      opacity: root.displayMode === 2 ? 1 : 0
      visible: root.displayMode === 2 || opacity > 0.01
      levels: visible ? root.displayLevels : []
      tones: root.canvasTones
      litTones: root.canvasEdges
      envelope: visible ? audioEnv : silence

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic }
      }
    }

    NebulaVisualizer {
      id: nebula
      readonly property AudioEnvelope drive: visible ? audioEnv : silence
      paletteTexture: diffuseStrip
      anchors.fill: parent
      tones: root.nebulaTones
      litTones: root.nebulaGlints
      playing: root.playing
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: root.nebulaClock
      bass: drive.bass
      mid: drive.mid
      high: drive.high
      // The envelope holds the last attack amplitude for traveling waves.
      // Fade this pulse too, so a single kick cannot light the cloud forever.
      kick: Math.min(1, .91 * drive.flash + .32 * drive.pulseStrength * (1 - drive.pulseAge))
      voice: drive.vocal
      treble: drive.highAccent
      beatAge: drive.pulseAge
      immersive: root.immersive || root.Window.window && root.Window.window.visibility === Window.FullScreen
        && !root.lyricsBelow
      lowerBands: drive.lowerBands
      upperBands: drive.upperBands
      opacity: root.displayMode === 6 ? 1 : 0
      visible: root.displayMode === 6 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
      }
    }

    PrismVisualizer {
      id: prism
      immersive: root.immersive
      coverTones: Api.gradientSamples(root.materialStops, 8, "edge")
      fanClearance: Math.max(0, Math.min(height * 0.20,
        (renderLayer.height - height) / 2))
      anchors.bottomMargin: fanClearance
      motionEnabled: root.displayMode === 7 && root.animateLevels
      anchors.bottom: parent.bottom
      x: renderLayer.targetCenterX - width / 2
      width: Math.max(0, Math.min(2 * Math.min(renderLayer.targetCenterX,
        renderLayer.width - renderLayer.targetCenterX), height * 7))
      height: Math.min(renderLayer.height, renderLayer.centerHeight * 1.10)
      envelope: visible ? audioEnv : silence
      opacity: root.displayMode === 7 ? 1 : 0
      visible: root.displayMode === 7 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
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
    x: root.targetCenterX - width / 2
    width: Math.max(0, 2 * Math.min(root.targetCenterX, root.width - root.targetCenterX))
    height: root.immersive ? root.height : Math.min(root.height, root.centerHeight, width * 0.34)
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.immersive ? 0 : root.lyricsBelow ? Commons.Style.space(8) : Commons.Style.space(18)
    visible: renderLayer.visible && (root.displayMode === 4 || root.displayMode === 5)

    Loader {
      id: flockLoader
      anchors.fill: parent
      active: scene.visible && root.displayMode === 4
      sourceComponent: StarlingVisualizer {
        backdropColor: root.backdropColor
        tones: root.canvasTones
        litTones: root.canvasEdges
        envelope: audioEnv
      }
    }

    Loader {
      id: echoLoader
      anchors.fill: parent
      active: scene.visible && root.displayMode === 5
      sourceComponent: EchoVisualizer {
        id: echo
        skyPad: scene.echoSkyPad
        pillarTones: Api.gradientSamples(root.materialStops, rearBands, "glass")
        pillarEdges: Api.gradientSamples(root.materialStops, rearBands, "shine")
        paletteTexture: strip
        tones: Api.gradientSamples(root.materialStops, root.canvasSamples, "terrain")
        crestTones: root.canvasGlints
        running: root.animateLevels
        phase: audioEnv.phase
        flash: audioEnv.flash
        waveAge: audioEnv.pulseAge
        beatStrength: audioEnv.pulseStrength
        highLevel: audioEnv.high
        lyricPulse: audioEnv.lyricPulse
        lyricPresence: audioEnv.lyricPresence
        vocal: audioEnv.vocal

        Connections {
          target: root
          enabled: echo.running
          function onDisplayFrame(bands, elapsed) { echo.sample(bands, elapsed) }
        }
      }
    }
  }
}
