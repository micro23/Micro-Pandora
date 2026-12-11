pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api

Item {
  id: root

  property var levels: []
  property bool playing: false
  property bool active: false
  property bool motionEnabled: true

  property real bass: 0
  property real mid: 0
  property real high: 0
  property real energy: 0
  property real bassFloor: 0
  property real midFloor: 0
  property real highFloor: 0
  property real midAccent: 0
  property real highAccent: 0
  property real flash: 0
  property real pulseAge: 1
  property real pulseStrength: 0
  property real oldPulseAge: 1
  property real oldPulseStrength: 0
  property real beatCooldown: 0
  property real previousBass: 0
  property real phase: 0

  property vector4d lowerBands: Qt.vector4d(0, 0, 0, 0)
  property vector4d upperBands: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands0: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands1: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands2: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands3: Qt.vector4d(0, 0, 0, 0)

  readonly property bool live: active && playing && motionEnabled && levels.length >= 3
  readonly property bool settling: active && motionEnabled && !live
    && (bass > 0.005 || mid > 0.005 || high > 0.005 || flash > 0.01
        || midAccent > 0.01 || highAccent > 0.01 || pulseAge < 1 || oldPulseAge < 1)

  onMotionEnabledChanged: if (!motionEnabled) reset()

  function bandMean(first, last, peakWeight) {
    const count = levels.length
    const start = Math.max(0, first)
    const end = Math.min(count, last)
    if (end <= start) return 0
    let sum = 0
    let peak = 0
    for (let i = start; i < end; i++) {
      const v = levels[i] || 0
      sum += v
      if (v > peak) peak = v
    }
    const mean = sum / (end - start)
    return peakWeight > 0 ? mean * (1 - peakWeight) + peak * peakWeight : mean
  }

  function updateBands() {
    const b8 = Api.downsampleBands(levels, 8, 0.35)
    lowerBands = Qt.vector4d(b8[0], b8[1], b8[2], b8[3])
    upperBands = Qt.vector4d(b8[4], b8[5], b8[6], b8[7])

    const b16 = Api.downsampleBands(levels, 16, 0.35)
    bands0 = Qt.vector4d(b16[0], b16[1], b16[2], b16[3])
    bands1 = Qt.vector4d(b16[4], b16[5], b16[6], b16[7])
    bands2 = Qt.vector4d(b16[8], b16[9], b16[10], b16[11])
    bands3 = Qt.vector4d(b16[12], b16[13], b16[14], b16[15])
  }

  function reset() {
    bass = 0
    mid = 0
    high = 0
    energy = 0
    bassFloor = 0
    midFloor = 0
    highFloor = 0
    midAccent = 0
    highAccent = 0
    flash = 0
    pulseAge = 1
    pulseStrength = 0
    oldPulseAge = 1
    oldPulseStrength = 0
    beatCooldown = 0
    previousBass = 0
    phase = 0
    updateBands()
  }

  function advance(seconds) {
    const elapsed = Math.max(0.001, Math.min(0.04, seconds))
    const count = levels.length
    if (count < 3) return
    const a = Math.max(1, Math.floor(count * 0.17))
    const b = Math.max(a + 1, Math.floor(count * 0.57))
    const nextBass = Math.max(0, bandMean(0, a, 0.30) - 0.05)
    const nextMid = Math.min(1, Math.max(0, bandMean(a, b, 0.55) - 0.045) * 1.56)
    const nextHigh = Math.min(1, Math.max(0, bandMean(b, count, 0.70) - 0.048) * 1.86)

    const attack = Math.max(0, nextBass - bassFloor)
    const attackSpeed = (nextBass - previousBass) / elapsed
    previousBass = nextBass
    bassFloor += (nextBass - bassFloor) * (1 - Math.exp(-elapsed * 3.6))
    beatCooldown = Math.max(0, beatCooldown - elapsed)

    if (beatCooldown <= 0 && attack > 0.075 && attackSpeed > 0.35) {
      oldPulseAge = pulseAge
      oldPulseStrength = pulseStrength
      pulseAge = 0
      pulseStrength = Math.min(1, 0.25 + attack * 2.8)
      flash = Math.max(flash, pulseStrength)
      beatCooldown = 0.13
    }

    const midStrike = Math.max(0, (nextMid - midFloor - 0.032) * 2.8)
    const highStrike = Math.max(0, (nextHigh - highFloor - 0.032) * 3.4)
    midFloor += (nextMid - midFloor) * (1 - Math.exp(-elapsed * (nextMid > midFloor ? 12.0 : 6.5)))
    highFloor += (nextHigh - highFloor) * (1 - Math.exp(-elapsed * (nextHigh > highFloor ? 18.0 : 9.0)))

    const midDecay = Math.exp(-elapsed * 12.0)
    const highDecay = Math.exp(-elapsed * 16.0)
    midAccent = Math.min(1, Math.max(midStrike, midAccent * midDecay))
    highAccent = Math.min(1, Math.max(highStrike, highAccent * highDecay))
    if (midAccent < 0.004) midAccent = 0
    if (highAccent < 0.004) highAccent = 0

    bass = nextBass > bass
      ? bass + (nextBass - bass) * (1 - Math.exp(-elapsed * 36.0))
      : bass + (nextBass - bass) * (1 - Math.exp(-elapsed * 8.5))
    mid = mid + (nextMid - mid) * (1 - Math.exp(-elapsed * (nextMid > mid ? 32.0 : 12.0)))
    high = high + (nextHigh - high) * (1 - Math.exp(-elapsed * (nextHigh > high ? 42.0 : 18.0)))
    energy = Math.max(bass, (bass + mid + high) / 3)

    pulseAge = Math.min(1, pulseAge + elapsed * 1.65)
    oldPulseAge = Math.min(1, oldPulseAge + elapsed * 1.65)
    flash *= Math.exp(-elapsed * 6.5)
    phase = (phase + elapsed * (0.9 + energy * 2.1 + high * 1.15)) % (Math.PI * 200)
    updateBands()
  }

  onLevelsChanged: if (!motionEnabled) updateBands()

  FrameAnimation {
    running: root.live || root.settling
    onTriggered: {
      if (root.live) root.advance(frameTime)
      else {
        const elapsed = Math.min(0.05, frameTime)
        const decay = Math.exp(-elapsed * 10.0)
        root.bass *= decay
        root.mid *= decay
        root.high *= decay
        root.energy *= decay
        root.midAccent *= decay
        root.highAccent *= decay
        root.flash *= decay
        root.bassFloor *= decay
        root.midFloor *= decay
        root.highFloor *= decay
        root.beatCooldown = Math.max(0, root.beatCooldown - elapsed)
        root.pulseAge = Math.min(1, root.pulseAge + elapsed * 2.2)
        root.oldPulseAge = Math.min(1, root.oldPulseAge + elapsed * 2.2)
        if (root.bass < 0.005) root.bass = 0
        if (root.mid < 0.005) root.mid = 0
        if (root.high < 0.005) root.high = 0
        root.updateBands()
      }
    }
  }
}
