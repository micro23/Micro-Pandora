pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons

Item {
  id: root

  required property var levels
  required property var tones
  required property color guideColor
  required property bool playing
  required property bool motionEnabled

  readonly property real fullCircle: 2 * Math.PI
  readonly property real bass: meanLevel(0, 9)
  readonly property real mids: meanLevel(9, Math.floor(levels.length * 0.68))
  readonly property real high: meanLevel(Math.floor(levels.length * 0.68), levels.length)
  readonly property real energy: Math.max(bass, meanLevel(0, levels.length))
  readonly property bool moving: visible && playing && motionEnabled && energy > 0.073
  readonly property bool settling: visible && motionEnabled && !moving && (lift > 0.01 || waveAge < 1 || oldWaveAge < 1 || flash > 0.02 || Math.abs(orbitTilt) > 0.003 || lyricGlow > 0.01 || lyricPresence > 0.01 || (playing && lyricSinging))

  property int lyricWordIndex: -1
  property bool lyricSinging: false
  property real lyricGlow: 0
  property real lyricPresence: 0
  property real phase: 0
  property real bassFloor: 0
  property real previousBass: 0
  property real beatCooldown: 0
  property real lift: 0
  property real liftVelocity: 0
  property real flash: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real oldWaveAge: 1
  property real oldBeatStrength: 0
  property real orbitTilt: 0

  property real originX: width / 2
  readonly property real originY: height * (0.55 - lift * 0.13)
  readonly property real span: 2 * Math.max(0, Math.min(originX, width - originX))
  readonly property real radiusX: Math.min(span * 0.30, height * 1.54) * (1 + lift * 0.14)
  readonly property real radiusY: height * (0.186 + lift * 0.078)

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
  readonly property real fieldWidth: Math.min(span, Math.min(span * 0.30, height * 1.54) * 3.55)
  readonly property vector4d lowerBands: bandGroup(0)
  readonly property vector4d upperBands: bandGroup(4)

  function bandGroup(start) {
    const bins = []
    for (let band = start; band < start + 4; band++) {
      const from = Math.floor(band * levels.length / 8)
      const to = Math.floor((band + 1) * levels.length / 8)
      bins.push(meanLevel(from, to))
    }
    return Qt.vector4d(bins[0], bins[1], bins[2], bins[3])
  }

  onMotionEnabledChanged: if (!motionEnabled) resetMotion()
  onPlayingChanged: if (!playing) {
    lyricGlow = 0
    lyricPresence = 0
  }
  onLyricWordIndexChanged: {
    if (playing && motionEnabled && lyricWordIndex >= 0) lyricGlow = 1
  }
  onMovingChanged: {
    if (!moving) {
      bassFloor = 0
      previousBass = 0
      liftVelocity = 0
    }
  }

  function meanLevel(first, last) {
    var total = 0
    var end = Math.min(last, levels.length)
    for (var i = first; i < end; i++) total += levels[i]
    return end > first ? total / (end - first) : 0
  }

  function resetMotion() {
    phase = 0
    bassFloor = 0
    previousBass = 0
    beatCooldown = 0
    lift = 0
    liftVelocity = 0
    flash = 0
    waveAge = 1
    beatStrength = 0
    oldWaveAge = 1
    oldBeatStrength = 0
    orbitTilt = 0
    lyricGlow = 0
    lyricPresence = 0
  }

  function advance(seconds) {
    var elapsed = Math.max(0.001, Math.min(0.036, seconds))
    const attack = Math.max(0, bass - bassFloor)
    const attackSpeed = (bass - previousBass) / elapsed
    previousBass = bass
    bassFloor += (bass - bassFloor) * (1 - Math.exp(-elapsed * 4.0))
    beatCooldown = Math.max(0, beatCooldown - elapsed)
    if (beatCooldown <= 0 && attack > 0.068 && attackSpeed > 0.38) {
      oldWaveAge = waveAge
      oldBeatStrength = beatStrength
      waveAge = 0
      beatStrength = Math.min(1, 0.22 + attack * 3.0)
      flash = Math.max(flash, beatStrength)
      beatCooldown = 0.125
    }
    waveAge = Math.min(1, waveAge + elapsed * 1.92)
    oldWaveAge = Math.min(1, oldWaveAge + elapsed * 1.92)
    flash *= Math.exp(-elapsed * 6.0)
    lyricGlow *= Math.exp(-elapsed * 4.5)
    const targetLyric = lyricSinging ? 1 : 0
    lyricPresence += (targetLyric - lyricPresence) * (1 - Math.exp(-elapsed * (targetLyric > lyricPresence ? 12.0 : 4.5)))

    phase = (phase + elapsed * (0.88 + energy * 2.0 + high * 1.1)) % (fullCircle * 100)
    orbitTilt = Math.sin(phase * 0.83) * Math.min(0.48, energy * 0.55)
    var oscillation = 0.14 * energy * (1 + Math.sin(phase * 3.3))
    var target = Math.min(1, bass * 0.43 + attack * 1.48 + oscillation)
    liftVelocity += (target - lift) * elapsed * 162
    liftVelocity *= Math.exp(-elapsed * 8.8)
    lift = Math.max(0, Math.min(1, lift + liftVelocity * elapsed))
  }

  FrameAnimation {
    running: root.moving || root.settling
    onTriggered: {
      if (root.moving) root.advance(frameTime)
      else {
        const elapsed = Math.min(0.05, frameTime)
        const decay = Math.exp(-elapsed * 23)
        root.beatCooldown = Math.max(0, root.beatCooldown - elapsed)
        root.lift *= decay
        root.flash *= decay
        root.waveAge = Math.min(1, root.waveAge + elapsed * 2.8)
      root.oldWaveAge = Math.min(1, root.oldWaveAge + elapsed * 2.8)
        root.orbitTilt *= decay
        root.lyricGlow *= Math.exp(-elapsed * 4.5)
        const targetLyric = root.playing && root.lyricSinging ? 1 : 0
        root.lyricPresence += (targetLyric - root.lyricPresence) * (1 - Math.exp(-elapsed * (targetLyric > root.lyricPresence ? 12.0 : 4.5)))
      }
    }
  }

  function point(angle, scale, offset) {
    var x = Math.cos(angle) * radiusX * scale
    var depth = Math.sin(angle)
    return [originX + x * 0.95, originY + depth * radiusY * scale + offset]
  }

  ShaderEffect {
    objectName: "orbitShader"
    x: root.originX - width / 2
    width: root.fieldWidth
    height: root.height
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector2d center: Qt.vector2d(0.5, root.originY / Math.max(1, height))
    readonly property vector2d radius: Qt.vector2d(root.radiusX * 0.95 / Math.max(1, width),
      root.radiusY / Math.max(1, height))
    readonly property vector4d motion: Qt.vector4d(root.phase, root.lift, root.flash, root.orbitTilt)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength, root.high, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.bass, root.mids, root.oldWaveAge, root.oldBeatStrength)
    readonly property vector4d lyric: Qt.vector4d(root.lyricGlow, root.lyricPresence, root.mids, 0)
    readonly property color guideTone: root.guideColor
    readonly property color edgeTone: root.tones[Math.floor(root.tones.length * 0.40)] || root.guideColor
    readonly property color tipTone: root.tones[0] || root.guideColor
    readonly property color highlightTone: root.tones[Math.floor(root.tones.length * 0.80)] || root.guideColor
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    fragmentShader: "orbit.frag.qsb"
  }

  Repeater {
    model: root.software ? 4 : 0
    Item {
      id: ring
      required property int index
      readonly property real spread: 0.61 + index * 0.16
      width: Math.max(1, root.radiusX * 1.9 * spread)
      height: Math.max(1, root.radiusY * 2 * spread)
      x: root.originX - width / 2
      y: root.originY - height / 2

      Rectangle {
        anchors.centerIn: parent
        width: ring.width
        height: width
        transform: Scale {
          origin.x: ring.width / 2
          origin.y: ring.width / 2
          yScale: ring.height / ring.width
        }
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Commons.Util.alpha(root.guideColor,
          0.32 + (ring.index === 2 ? root.lift * 0.57 : 0))
      }
    }
  }

  Rectangle {
    visible: root.software
    width: Math.max(3, root.radiusY * (0.20 + root.flash * 0.18))
    height: width
    radius: width / 2
    x: root.originX - width / 2
    y: root.originY - height / 2
    color: Qt.lighter(root.guideColor, 1.45)
    opacity: root.playing ? 0.90 : 0.34
  }

}
