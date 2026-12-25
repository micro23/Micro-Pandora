pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api

Item {
  id: root
  property bool active: false
  property int lyricWordIndex: -1
  property bool lyricSinging: false
  property real bass: 0
  property real mid: 0
  property real high: 0
  property real vocal: 0
  property real midAccent: 0
  property real highAccent: 0
  property real flash: 0
  property real phase: 0
  property real pulseAge: 1
  property real pulseStrength: 0
  property real oldPulseAge: 1
  property real oldPulseStrength: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property var previous: []
  property real kickLevel: 0
  property real kick: 0
  property real midAttack: 0
  property real highAttack: 0
  property real lyricAttack: 0
  readonly property bool moving: energy > 0 || pulseAge < 1 || oldPulseAge < 1
    || kick + midAttack + highAttack + lyricAttack + midAccent + highAccent + flash + lyricPulse > 0
    || lyricPresence !== (lyricSinging ? 1 : 0)
  readonly property real energy: 0.55 * Math.max(bass, mid, high) + 0.15 * (bass + mid + high)

  property vector4d lowerBands
  property vector4d upperBands
  // Only Mirror consumes the denser sixteen-band representation.
  property bool fineEnabled: true
  property vector4d bands0
  property vector4d bands1
  property vector4d bands2
  property vector4d bands3

  onActiveChanged: if (!active) reset()
  onLyricWordIndexChanged: if (active && lyricSinging && lyricWordIndex >= 0) lyricAttack = 1

  function reset() {
    previous = []
    kickLevel = kick = midAttack = highAttack = lyricAttack = 0
    bass = mid = high = vocal = 0
    midAccent = highAccent = flash = phase = 0
    pulseAge = oldPulseAge = 1
    pulseStrength = oldPulseStrength = lyricPulse = lyricPresence = 0
    updateBands([])
  }

  function updateBands(levels) {
    const coarse = Api.downsampleBands(levels, 8, 0.65)
    lowerBands = Qt.vector4d(coarse[0], coarse[1], coarse[2], coarse[3])
    upperBands = Qt.vector4d(coarse[4], coarse[5], coarse[6], coarse[7])
    if (fineEnabled || !levels.length) updateFine(levels)
  }

  function updateFine(levels) {
    const fine = Api.downsampleBands(levels, 16, 0.65)
    bands0 = Qt.vector4d(fine[0], fine[1], fine[2], fine[3])
    bands1 = Qt.vector4d(fine[4], fine[5], fine[6], fine[7])
    bands2 = Qt.vector4d(fine[8], fine[9], fine[10], fine[11])
    bands3 = Qt.vector4d(fine[12], fine[13], fine[14], fine[15])
  }

  // Detect note attacks at capture rate, including frames between two repaints.
  function sample(levels) {
    if (!active || levels.length < 4) return
    const lowEnd = Math.round(levels.length * 0.33)
    const midEnd = Math.round(levels.length * 0.75)
    let low = 0, body = 0, air = 0
    for (let i = 0; i < levels.length; ++i) {
      const rise = levels[i] - (previous[i] || 0)
      if (i < lowEnd) low = Math.max(low, rise)
      else if (i < midEnd) body = Math.max(body, rise)
      else air = Math.max(air, rise)
    }
    if (low > 0.04 + 0.06 * bass && pulseAge >= 0.16)
      kick = Math.max(kick, Math.min(1, low * 3.2))
    midAttack = Math.max(midAttack, Math.min(1, (body - 0.025) * 3.2))
    highAttack = Math.max(highAttack, Math.min(1, (air - 0.022) * 3.6))
    previous = levels
  }

  function approach(value, target, fraction) {
    const next = value + (target - value) * fraction
    return Math.abs(next - target) < 0.001 ? target : next
  }

  function present(levels, dt, changed) {
    if (!active) return
    if (changed) {
      updateBands(levels)
      bass = Math.max(lowerBands.x, lowerBands.y, lowerBands.z)
      mid = Math.max(lowerBands.w, upperBands.x, upperBands.y)
      high = Math.max(upperBands.z, upperBands.w)
      vocal = Math.max(lowerBands.w, upperBands.x, upperBands.y * 0.75)
    }
    if (kick > 0) {
      oldPulseAge = pulseAge
      oldPulseStrength = pulseStrength
      pulseAge = 0
      kickLevel = kick
      kick = 0
    }
    pulseAge = Math.min(1, pulseAge + dt * 1.5)
    oldPulseAge = Math.min(1, oldPulseAge + dt * 1.5)
    pulseStrength = kickLevel * Math.min(1, pulseAge / 0.11)
    const blend = 1 - Math.exp(-dt / 0.065)
    flash = approach(flash, pulseStrength * Math.max(0, 1 - pulseAge * 3), blend)
    midAccent = approach(midAccent, midAttack, blend)
    highAccent = approach(highAccent, highAttack, blend)
    lyricPulse = approach(lyricPulse, lyricAttack, blend)
    lyricPresence = approach(lyricPresence, lyricSinging ? 1 : 0, blend)
    const decay = 1 - Math.exp(-dt / 0.11)
    midAttack = approach(midAttack, 0, decay)
    highAttack = approach(highAttack, 0, decay)
    lyricAttack = approach(lyricAttack, 0, decay)
    phase += dt * (energy * 2.1 + high * 0.5)
  }
}
