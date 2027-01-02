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
  // The skin reads displayLevels directly. Do not run the effect scene under it.
  property bool meterOnly: false
  property double meterFrameTime: 0
  onMeterOnlyChanged: meterFrameTime = 0
  readonly property bool sceneLoaded: !!stage.item
  property string streamName: ""
  property bool immersive: false
  property bool lyricsBelow: false
  clip: lyricsBelow
  property var swatches: [{color: String(Commons.Color.accent), weight: 1}]
  // Keep the glow tied to the cover even when UI colors come from a theme.
  property var orbitSwatches: swatches
  readonly property color orbitGlow: displayMode === 2 ? Api.orbitGlow(orbitSwatches) : "#999999"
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
  property real nebulaClock: 0
  FrameAnimation {
    running: root.displayMode === 6 && root.animateLevels
    onTriggered: root.nebulaClock += Math.min(frameTime, .064)
  }
  // Persisted IDs stay stable independently of the picker order.
  readonly property var modeLabels: ["Spectrum", "Mirror", "Orbit", "Off", "Starling", "Echo", "Nebula", "Prism", "Random"]
  readonly property int randomId: 8
  readonly property var effects: [0, 1, 2, 4, 5, 6, 7]
  property string favoriteEffects: ""
  property var diagnostics: null
  property real intensity: 1
  readonly property real responseGain: Math.min(2, Math.max(0.5, intensity))
  readonly property var randomPool: {
    const keys = favoriteEffects.split(",")
    const included = effects.filter(id => keys.includes(String(id)))
    return included.length ? included : effects
  }
  onRandomPoolChanged: {
    if (!initialized) return
    rotation.remaining = []
    if (!randomPool.includes(rotation.current)) advanceRandom()
  }
  onIntensityChanged: previousLine = ""
  readonly property var modeOrder: effects.concat([randomId, 3])
  readonly property var modeNames: modeOrder.map(id => modeLabels[id])
  readonly property int modeSlot: modeOrder.indexOf(modeIndex)
  readonly property string modeName: modeLabels[modeIndex] || "Spectrum"
  readonly property bool visualizing: modeIndex !== 3
  // Only the selection is persisted. Shuffle without replacement so each
  // effect plays once per cycle and a new cycle never repeats the last one.
  readonly property int resolvedMode: modeIndex === randomId ? rotation.current : modeIndex
  readonly property int displayMode: meterOnly ? 0 : resolvedMode
  property bool rotationVisible: active
  function advanceRandom() {
    if (modeIndex !== randomId) return
    const remaining = rotation.remaining.length ? rotation.remaining.slice() : randomPool.slice()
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
    running: root.modeIndex === root.randomId && root.randomPool.length > 1
    paused: running && !(root.rotationVisible && root.playing)
    loops: Animation.Infinite
    PauseAnimation { duration: 30000 }
    ScriptAction { script: root.advanceRandom() }
  }
  // Leave room below the track details for the flock and the rear row of Echo.
  readonly property real reservedHeight: displayMode === 4 || displayMode === 5
    ? (stage.item ? stage.item.sceneHeight : centerHeight)
    : displayMode === 7 ? centerHeight + (stage.item ? stage.item.fanClearance * canvasScale : 0)
    : centerHeight * (displayMode === 2 ? 1 : lyricsBelow ? 0.85 : 0.72)
  readonly property bool shouldCapture: active && playing && visualizing && streamName !== ""
  property bool initialized: false
  property string monitor: ""
  property int captureFailures: 0

  property var levels: blankLevels()
  property var displayLevels: blankLevels()
  property var peakLevels: blankLevels()
  // Only the capture and smoothing loops read these private maxima.
  // Keep their storage between ticks, unlike the published arrays.
  property var heldLevels: []
  readonly property real attackTime: [0.070, 0.085, 0.086, 0.075, 0.075, 0.058, 0.105, 0.14][displayMode] || 0.075
  readonly property real releaseTime: [0.23, 0.285, 0.275, 0.23, 0.23, 0.20, 0.345, 0.38][displayMode] || 0.23
  property string previousLine: ""
  property bool settling: false
  // The selected visualizer runs at full motion during active playback.
  // Audio-route startup affects reactive bars, not Orbit's mechanical roll.
  property string visualizerMotion: "full"
  readonly property bool motionAllowed: active && playing && visualizing
    && (visualizerMotion === "full" || (visualizerMotion === "system" && !Commons.Style.reduceMotion
      && Application.styleHints?.accessibility?.motionPreference !== 1))
  readonly property bool animateLevels: shouldCapture && motionAllowed
  readonly property bool trackPeaks: stage.item ? stage.item.trackPeaks : displayMode === 0
  signal displayFrame(var bands, real elapsed)
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property real canvasScale: Api.visualizerCanvasScale(software, width, height)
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
    const text = String(line || "")
    const count = Math.max(0, barCount)
    const current = levels
    let next = current
    let changed = current.length !== count
    // Silence and steady notes often repeat. Reuse the decoded bins but
    // keep feeding newly activated detectors below. onLevelsChanged
    // invalidates the cache when capture stops or the stream changes.
    if (changed || !text || text !== previousLine) {
      const parts = (text.endsWith(";") ? text.replace(/;+$/, "") : text).split(";")
      if (parts.length < count) return
      next = new Array(count)
      const last = Math.max(1, count - 1)
      for (let i = 0; i < count; ++i) {
        const raw = +parts[i]
        // showfreqs already compresses amplitude with a cube root. Keep
        // dynamics while making quieter upper harmonics legible.
        const tilt = (1.25 + 0.45 * i / last) * responseGain
        const unit = raw > 2 && raw < Infinity ? Math.min(1, (raw - 2) / 98) : 0
        const value = unit * tilt / (1 + (tilt - 1) * unit)
        next[i] = value
        changed = changed || value !== current[i]
      }
      if (changed) {
        levels = next
        if (animateLevels) {
          const held = heldLevels
          held.length = count
          for (let i = 0; i < count; ++i)
            held[i] = Math.max(next[i], held[i] || 0)
        }
      }
      previousLine = text
    }
    captureFailures = 0
    // A hidden scene may receive no animation ticks. Drive only the skin
    // meter from incoming samples and leave the full scene clock stopped.
    if (meterOnly) {
      const now = Date.now()
      if (animateLevels && settling)
        settleLevels(meterFrameTime > 0 && now > meterFrameTime ? (now-meterFrameTime)/1000 : 1/60)
      meterFrameTime = now
      return
    }
    // A repeated input cannot trigger a rising edge. Always prime a new
    // detector after activation even if the signal was already steady.
    if (stage.item && displayMode === 7) stage.item.samplePrism(next, changed)
    if (audioEnv.active && (changed || !audioEnv.previous.length)) audioEnv.sample(next)
    else if (shouldCapture && changed) audioEnv.updateBands(next)
  }

  function settleLevels(seconds) {
    const dt = Math.min(0.064, Math.max(0, seconds))
    // Short attacks preserve Echo's transient ridges. Mirror joins nearby
    // phrases and the slower light effects let the previous note dissipate.
    const attack = 1 - Math.exp(-dt / attackTime)
    const release = 1 - Math.exp(-dt / releaseTime)
    const holdDecay = Math.exp(-dt / 0.070)
    const count = Math.max(0, barCount)
    const source = levels, held = heldLevels, previousLevels = displayLevels
    const oldPeaks = trackPeaks ? peakLevels : null
    const peakAttack = oldPeaks ? 1 - Math.exp(-dt / 0.035) : 0
    const next = new Array(count), peaks = oldPeaks ? new Array(count) : null
    held.length = count
    let moving = false
    for (let i = 0; i < count; ++i) {
      const input = source[i] || 0
      const target = Math.max(input, held[i] || 0)
      const previous = previousLevels[i] || 0
      let value = previous + (target - previous) * (target > previous ? attack : release)
      const remaining = target * holdDecay
      held[i] = remaining > 0.001 ? remaining : 0
      if (held[i] <= input && Math.abs(value - input) < 0.001) value = input
      next[i] = value
      moving = moving || value !== input || held[i] > input
      if (oldPeaks) {
        const old = oldPeaks[i] || 0
        const peak = Math.max(value, target > old ? old + (target - old) * peakAttack : old - dt * (0.54 + 0.44 * old))
        peaks[i] = peak
        moving = moving || Math.abs(peak - value) > 0.001
      }
    }
    displayLevels = next
    if (oldPeaks) peakLevels = peaks
    settling = moving
  }

  onTrackPeaksChanged: if (trackPeaks) peakLevels = displayLevels

  onLevelsChanged: {
    previousLine = ""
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
    running: !root.meterOnly && root.animateLevels && (root.settling || audioEnv.moving
      || (stage.item && stage.item.echoActive))
    onTriggered: {
      if (root.diagnostics) root.diagnostics.frame(frameTime)
      const dt = Math.min(0.064, frameTime)
      const changed = root.settling
      if (changed) root.settleLevels(dt)
      audioEnv.present(root.displayLevels, dt, changed)
      if (stage.item && root.displayMode === 4) stage.item.advanceFlock(dt)
      if (root.displayMode === 5) root.displayFrame(root.displayLevels, dt)
    }
  }

  // Keep hidden effects detached from the per-frame audio bindings. During
  // a crossfade both visible effects continue to receive live values.
  AudioEnvelope { id: silence }
  AudioEnvelope {
    id: audioEnv
    active: !root.meterOnly && root.animateLevels
    fineEnabled: !!stage.item && stage.item.showingMirror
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

  // The station browser needs the mode names and controller, but no
  // shaders, palettes or software meters. Load on first presentation and
  // retain the scene so opening the drawer never resets an effect.
  Loader {
    id: stage
    anchors.fill: parent
    active: false
    sourceComponent: VisualizerStage {
      controller: root
      runningEnvelope: audioEnv
      quietEnvelope: silence
    }
    function ensureReady() {
      if (root.meterOnly) active = false
      else if (root.active && root.visible && root.visualizing) active = true
    }
    Component.onCompleted: Qt.callLater(ensureReady)
    Connections {
      target: root
      function onMeterOnlyChanged() { stage.ensureReady() }
      function onVisibleChanged() { if (root.initialized) stage.ensureReady() }
      function onActiveChanged() { if (root.initialized) stage.ensureReady() }
      function onVisualizingChanged() { if (root.initialized) stage.ensureReady() }
    }
  }
}
