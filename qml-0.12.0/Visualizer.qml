pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Api.js" as Api

Item {
  id: root

  property bool playing: false
  property bool active: visible
  property bool nativeCapture: false
  property string streamName: ""
  property bool lyricsBelow: false
  clip: lyricsBelow
  property var barColors: [Commons.Color.accent]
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
  readonly property var linearTones: bandTones(false)
  // Persisted IDs stay stable independently of the picker order.
  readonly property var modeLabels: ["Spectrum", "Mirror", "Orbit", "Off", "Reactor", "Echo", "Nebula", "Prism"]
  readonly property var modeOrder: [0, 1, 2, 4, 5, 6, 7, 3]
  readonly property var modeNames: modeOrder.map(id => modeLabels[id])
  readonly property int modeSlot: modeOrder.indexOf(modeIndex)
  readonly property string modeName: modeLabels[modeIndex] || "Spectrum"
  readonly property bool visualizing: modeIndex !== 3
  readonly property string captureTarget: nativeCapture ? streamName : "output-monitor"
  readonly property bool shouldCapture: active && playing && visualizing && captureTarget !== ""
  property bool initialized: false
  property string monitor: ""
  property string captureError: ""
  property int captureFailures: 0

  property var levels: blankLevels()
  property var displayLevels: blankLevels()
  property var peakLevels: blankLevels()
  property bool settling: false
  readonly property bool animateLevels: shouldCapture && !Commons.Style.reduceMotion && visualizing
  readonly property bool trackPeaks: modeIndex <= 1
  readonly property var circularTones: bandTones(true)
  signal audioFrame(var bands)
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property real canvasScale: software ? Math.max(1, width / 1536, height / 864) : 1
  readonly property real stageEnergy: {
    if (!animateLevels) return 0
    if (modeIndex === 2) return orbit.lift
    var sum = 0
    var count = Math.min(10, displayLevels.length)
    for (var i = 0; i < count; i++) sum += displayLevels[i]
    return count ? Math.max(0, (sum / count - 0.06) / 0.94) : 0
  }

  readonly property string runner: Api.helperPath(Qt.resolvedUrl("../helpers/cava-run"))

  function nextModeId() {
    return modeOrder[(modeSlot + 1) % modeOrder.length]
  }

  function nextMode() {
    selectMode(nextModeId())
  }

  function selectMode(index) {
    if (index >= 0 && index < modeLabels.length) modeIndex = index
  }

  function bandTones(circular) {
    var colors = []
    for (var i = 0; i < barCount; i++)
      colors.push(playing ? gradientColor(i, circular) : dimColor)
    return colors
  }

  function refreshMonitor() {
    if (!shouldCapture || monitorProc.running) return
    monitorProc.target = captureTarget
    monitorProc.command = nativeCapture ? [runner, "--stream-monitor", streamName] : [runner, "--monitor"]
    monitorProc.running = true
  }

  function stopCapture() {
    if (!cavaProc.running) return
    cavaProc.stopping = true
    cavaProc.running = false
  }

  function startCapture() {
    if (!shouldCapture || !monitor || captureRetry.running || cavaProc.running || cavaProc.stopping) return
    cavaProc.currentMonitor = monitor
    cavaProc.command = nativeCapture ? [runner, "--stream-source"].concat(monitor.split(" "))
      : [runner, "--source", monitor]
    cavaProc.running = true
  }
  onCaptureTargetChanged: {
    if (!initialized) return
    captureRetry.stop()
    monitor = ""
    captureError = ""
    captureFailures = 0
    stopCapture()
    levels = blankLevels()
    refreshMonitor()
  }

  onShouldCaptureChanged: {
    if (!initialized) return
    if (shouldCapture) {
      captureError = ""
      captureFailures = 0
      refreshMonitor()
    } else {
      captureRetry.stop()
      monitor = ""
      stopCapture()
      levels = blankLevels()
    }
  }
  Component.onCompleted: {
    initialized = true
    refreshMonitor()
  }

  function blankLevels() {
    var out = []
    for (var i = 0; i < barCount; i++) out.push(0.06)
    return out
  }

  function parseFrame(line) {
    var parts = String(line || "").replace(/;+$/, "").trim().split(";")
    if (parts.length < barCount) return
    if (captureFailures) {
      captureFailures = 0
      captureError = ""
    }
    var next = []
    var changed = levels.length !== barCount
    for (var i = 0; i < root.barCount; i++) {
      var raw = Number(parts[i] || 0)
      if (!isFinite(raw)) raw = 0
      var level = Math.max(0.03, Math.pow(Api.clampUnit(raw / 100), 1.25))
      next.push(level)
      changed = changed || level !== levels[i]
    }
    if (changed) levels = next
    if ((modeIndex === 4 || modeIndex === 5) && shouldCapture) audioFrame(next)
  }

  function toColor(value) {
    return typeof value === "string" ? Qt.color(value) : value
  }

  function gradientColor(index, circular) {
    if (!barColors.length) return dimColor
    var position = circular ? index / Math.max(1, barCount) * barColors.length
      : index / Math.max(1, barCount - 1) * (barColors.length - 1)
    var start = toColor(barColors[Math.floor(position) % barColors.length])
    var end = toColor(barColors[Math.ceil(position) % barColors.length])
    var fraction = position % 1
    return Qt.rgba(
      start.r + (end.r - start.r) * fraction,
      start.g + (end.g - start.g) * fraction,
      start.b + (end.b - start.b) * fraction,
      1
    )
  }

  function settleLevels(seconds) {
    var elapsed = Math.max(0.001, Math.min(0.05, seconds))
    var attack = 1 - Math.exp(-elapsed / 0.034)
    var release = 1 - Math.exp(-elapsed / 0.13)
    var next = []
    var peaks = trackPeaks ? [] : null
    var moving = false
    for (var i = 0; i < barCount; i++) {
      var target = levels[i] || 0.03
      var previous = displayLevels[i] || 0.03
      var value = previous + (target - previous) * (target > previous ? attack : release)
      if (Math.abs(target - value) < 0.004) value = target
      next.push(value)
      moving = moving || value !== target
      if (peaks) {
        var peak = Math.max(value, target, (peakLevels[i] || value) - elapsed * 0.89)
        peaks.push(peak)
        moving = moving || peak > value + 0.004
      }
    }
    displayLevels = next
    if (peaks) peakLevels = peaks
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

  onModeIndexChanged: {
    displayLevels = levels
    if (trackPeaks) peakLevels = levels
  }

  onAnimateLevelsChanged: {
    if (!animateLevels) {
      settling = false
      displayLevels = levels
      peakLevels = levels
    }
  }

  FrameAnimation {
    running: root.animateLevels && root.settling
    onTriggered: root.settleLevels(frameTime)
  }

  AudioEnvelope {
    id: audioEnv
    levels: root.displayLevels
    playing: root.playing
    active: root.active && root.visualizing && root.modeIndex !== 2
    motionEnabled: !Commons.Style.reduceMotion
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
    onTriggered: root.startCapture()
  }

  Process {
    id: monitorProc
    property string target: ""
    stdout: StdioCollector { id: monitorOutput; waitForEnd: true }
    onExited: function(code) {
      if (!root.shouldCapture) return
      if (target !== root.captureTarget) {
        root.refreshMonitor()
        return
      }
      var next = code === 0 ? monitorOutput.text.trim() : ""
      if (root.nativeCapture) {
        if (!/^[A-Za-z0-9_.:-]+\.monitor [0-9]{1,10}$/.test(next)) next = ""
      } else if (!next) next = "auto"
      if (next !== root.monitor) {
        root.monitor = next
        captureRetry.stop()
        root.captureFailures = 0
        root.captureError = ""
        root.stopCapture()
      }
      root.startCapture()
    }
  }

  Process {
    id: cavaProc
    property bool stopping: false
    property string currentMonitor: ""
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) {
        if (root.shouldCapture && !cavaProc.stopping && cavaProc.currentMonitor === root.monitor) root.parseFrame(line)
      }
    }
    stderr: StdioCollector { id: cavaErrors; waitForEnd: true }
    onExited: function(code) {
      var interrupted = stopping
      stopping = false
      if (!root.shouldCapture) return
      if (interrupted || currentMonitor !== root.monitor) {
        Qt.callLater(root.startCapture)
        return
      }
      root.captureError = String(cavaErrors.text || "The visualizer stopped reading audio.").trim().slice(0, 180)
      root.captureFailures = Math.min(5, root.captureFailures + 1)
      captureRetry.interval = Math.min(15000, 1000 * Math.pow(2, root.captureFailures - 1))
      captureRetry.restart()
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
    visible: root.visualizing && !(root.shouldCapture && root.captureError)

    readonly property real centerHeight: root.centerHeight / root.canvasScale
    readonly property real protectedCenterX: root.protectedCenterX / root.canvasScale
    readonly property real protectedWidth: root.protectedWidth / root.canvasScale
    readonly property real targetCenterX: root.targetCenterX / root.canvasScale
    function heightLimit(x, bandWidth) {
      return root.heightLimit(x * root.canvasScale,
        bandWidth * root.canvasScale) / root.canvasScale
    }

    SpectrumField {
      anchors.fill: parent
      lyricsBelow: root.lyricsBelow
      levels: visible ? root.displayLevels : []
      peaks: visible ? root.peakLevels : []
      tones: root.linearTones
      palette: root.playing && root.barColors.length ? root.barColors : [root.dimColor]
      heightLimit: renderLayer.heightLimit
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: audioEnv.phase
      flash: audioEnv.flash
      waveAge: audioEnv.pulseAge
      beatStrength: audioEnv.pulseStrength
      bass: audioEnv.bass
      highLevel: audioEnv.high
      lyricPulse: audioEnv.lyricPulse
      lyricPresence: audioEnv.lyricPresence
      vocal: audioEnv.vocal
      low: root.linearTones[0] || root.dimColor
      mid: root.linearTones[Math.floor(root.linearTones.length / 2)] || root.dimColor
      high: root.linearTones[root.linearTones.length - 1] || root.dimColor
      playing: root.playing
      showPeaks: root.animateLevels
      opacity: root.modeIndex === 0 ? 1 : 0
      visible: root.modeIndex === 0 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
      }
    }

    MirrorRibbon {
      anchors.fill: parent
      lyricsBelow: root.lyricsBelow
      centerHeight: renderLayer.centerHeight
      heightLimit: renderLayer.heightLimit
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: audioEnv.phase
      flash: audioEnv.flash
      bass: audioEnv.bass
      mid: audioEnv.mid
      high: audioEnv.high
      midAccent: audioEnv.midAccent
      highAccent: audioEnv.highAccent
      waveAge: audioEnv.pulseAge
      beatStrength: audioEnv.pulseStrength
      lyricPulse: audioEnv.lyricPulse
      lyricPresence: audioEnv.lyricPresence
      vocal: audioEnv.vocal
      bands0: audioEnv.bands0
      bands1: audioEnv.bands1
      bands2: audioEnv.bands2
      bands3: audioEnv.bands3
      opacity: root.modeIndex === 1 ? 1 : 0
      visible: root.modeIndex === 1 || opacity > 0.01
      levels: visible ? root.displayLevels : []
      peakLevels: visible && root.animateLevels ? root.peakLevels : []
      tones: root.playing && root.barColors.length ? root.barColors : [root.dimColor]
      playing: root.playing

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic }
      }
    }

    OrbitBands {
      id: orbit
      objectName: "orbitVisualizer"
      originX: root.targetCenterX / root.canvasScale
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Math.max(renderLayer.centerHeight * 1.74,
        renderLayer.height * (root.lyricsBelow ? 0.36 : 0.42))
      opacity: root.modeIndex === 2 ? 1 : 0
      visible: root.modeIndex === 2 || opacity > 0.01
      levels: visible ? root.displayLevels : []
      tones: root.circularTones
      guideColor: root.playing ? root.gradientColor((root.barCount - 1) / 2) : root.dimColor
      playing: root.playing
      motionEnabled: root.active && !Commons.Style.reduceMotion && root.modeIndex === 2
      lyricWordIndex: root.lyricWordIndex
      lyricSinging: root.lyricSinging

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic }
      }
    }

    NebulaVisualizer {
      anchors.fill: parent
      tones: root.playing && root.barColors.length ? root.barColors : [root.dimColor]
      playing: root.playing
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: audioEnv.phase
      flash: audioEnv.flash
      bass: audioEnv.bass
      mid: audioEnv.mid
      high: audioEnv.high
      midAccent: audioEnv.midAccent
      highAccent: audioEnv.highAccent
      waveAge: audioEnv.pulseAge
      beatStrength: audioEnv.pulseStrength
      oldWaveAge: audioEnv.oldPulseAge
      oldBeatStrength: audioEnv.oldPulseStrength
      lowerBands: audioEnv.lowerBands
      upperBands: audioEnv.upperBands
      lyricPulse: audioEnv.lyricPulse
      lyricPresence: audioEnv.lyricPresence
      vocal: audioEnv.vocal
      opacity: root.modeIndex === 6 ? 1 : 0
      visible: root.modeIndex === 6 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
      }
    }

    PrismVisualizer {
      anchors.fill: parent
      tones: root.playing && root.barColors.length ? root.barColors : [root.dimColor]
      playing: root.playing
      centerHeight: renderLayer.centerHeight
      protectedCenterX: renderLayer.protectedCenterX
      protectedWidth: renderLayer.protectedWidth
      targetCenterX: renderLayer.targetCenterX
      phase: audioEnv.phase
      flash: audioEnv.flash
      bass: audioEnv.bass
      mid: audioEnv.mid
      high: audioEnv.high
      midAccent: audioEnv.midAccent
      highAccent: audioEnv.highAccent
      waveAge: audioEnv.pulseAge
      beatStrength: audioEnv.pulseStrength
      oldWaveAge: audioEnv.oldPulseAge
      oldBeatStrength: audioEnv.oldPulseStrength
      lowerBands: audioEnv.lowerBands
      upperBands: audioEnv.upperBands
      lyricPulse: audioEnv.lyricPulse
      lyricPresence: audioEnv.lyricPresence
      vocal: audioEnv.vocal
      opacity: root.modeIndex === 7 ? 1 : 0
      visible: root.modeIndex === 7 || opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Commons.Style.duration(240); easing.type: Easing.OutCubic }
      }
    }
  }

  // Center Reactor and Echo on the play button and fit them in the space on both sides.
  Item {
    id: scene
    objectName: "visualizerScene"
    x: root.targetCenterX - width / 2
    width: Math.max(0, 2 * Math.min(root.targetCenterX, root.width - root.targetCenterX))
    height: Math.min(root.height, root.centerHeight * (root.modeIndex === 4 ? 1.46 : 1.38), width * 0.34)
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.lyricsBelow ? Commons.Style.space(8) : Commons.Style.space(18)
    visible: renderLayer.visible && (root.modeIndex === 4 || root.modeIndex === 5)

    Loader {
      anchors.fill: parent
      active: scene.visible && root.modeIndex === 4
      sourceComponent: ReactorVisualizer {
        id: reactor
        tones: root.barColors
        running: root.shouldCapture && !Commons.Style.reduceMotion
        lyricPulse: audioEnv.lyricPulse
        lyricPresence: audioEnv.lyricPresence
        vocal: audioEnv.vocal

        Connections {
          target: root
          enabled: reactor.running
          function onAudioFrame(bands) { reactor.sample(bands) }
        }
      }
    }

    Loader {
      anchors.fill: parent
      active: scene.visible && root.modeIndex === 5
      sourceComponent: EchoVisualizer {
        id: echo
        tones: root.barColors
        running: root.shouldCapture && !Commons.Style.reduceMotion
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
          function onAudioFrame(bands) { echo.sample(bands) }
        }
      }
    }
  }

  Text {
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottomMargin: Commons.Style.space(20)
    width: Math.min(parent.width, Commons.Style.space(550))
    visible: root.shouldCapture && root.captureError !== ""
    textFormat: Text.PlainText
    text: root.captureError
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    color: root.dimColor
    font.family: Commons.Style.font.family
    font.pixelSize: Commons.Style.font.body
  }
}
