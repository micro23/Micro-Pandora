.pragma library

// Keep all five hit targets inside the space left by the track and volume,
// with Play/Pause centered and equal controls on either side.
function fit(width, nominalPlay, nominalSecondary, nominalGap) {
  const available = Math.max(0, width)
  const play = Math.min(nominalPlay, available * 0.24)
  const gap = Math.min(nominalGap, available * 0.035)
  const secondary = Math.min(nominalSecondary, Math.max(0, (available - play - 4 * gap) / 4))
  return { play, gap, secondary }
}

function canRate(player) {
  return !!(player && player.connected && player.hasMedia && player.canRate)
}

function canSnooze(player) {
  return !!(player && player.connected && player.hasMedia && player.canSnooze
    && typeof player.snooze === "function")
}

function canSkip(player) {
  return !!(player && player.connected && player.hasMedia && player.canGoNext)
}
