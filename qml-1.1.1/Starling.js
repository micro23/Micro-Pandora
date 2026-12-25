.pragma library

const tau = 2 * Math.PI

function makeFlock(count) {
  // Keep the same individuals on a resize. Each bird owns just its seed and
  // filtered heading. The whole flock shares a wingspan and one sprite sheet.
  let state = 37103
  function random() {
    state = (state * 1664525 + 1013904223) >>> 0
    return state / 4294967296
  }
  const birds = []
  for (let i = 0; i < count; ++i) {
    const phase = tau * ((i * 0.61803398875 + 0.025 * random()) % 1)
    const radius = Math.sqrt(random())
    birds.push({
      phase, radius, depth: 2 * random() - 1,
      feather: tau * random(), glide: tau * random(),
      x: 0, y: 0, vx: 0, vy: 0, last: -1
    })
  }
  return birds
}

function kickFront(x, age, strength) {
  const d = (Math.abs(x) - age * 1.09) / 0.29
  return strength * (1 - age) * Math.exp(-d * d)
}

// Ease the outer bank back toward the center before a loud beat can carry
// birds into the lyrics. Unlike clamping, this preserves their spacing.
function bankLimit(value) {
  const d = Math.abs(value - 0.5) - 0.33
  if (d <= 0) return value
  const edge = 0.33 + 0.14 * d / (0.14 + d)
  return value < 0.5 ? 0.5 - edge : 0.5 + edge
}

function paint(ctx, width, height, flock) {
  const birds = flock.birds, atlas = flock.atlas
  const t = flock.elapsed, bend = flock.turn, bass = flock.bass
  const travel = flock.travel, wing = flock.wingPhase, air = flock.air
  const waveAge = flock.waveAge, waveStrength = flock.waveStrength
  const oldAge = flock.oldWaveAge, oldStrength = flock.oldWaveStrength
  const size = flock.wingspan * width / flock.width, half = size * 0.5
  const lift = 0.115 + 0.082 * bend + 0.016 * Math.sin(0.71 * t)
  const sweep = 0.61 * t + 0.48 * Math.sin(0.86 * t)
  const bank = 0.84 * Math.cos(0.52 * t)
  const cb = Math.cos(bank), sb = Math.sin(bank)
  const span = 0.355 + 0.033 * bass + 0.024 * Math.cos(0.81 * t)
  const spread = 0.160 + 0.045 * bass
  const cx = 0.5 + 0.044 * Math.sin(0.73 * t)
  const cy = 0.5 + 0.047 * Math.cos(0.76 * t)
  const drift = 0.21 * Math.sin(0.41 * t)
  for (let i = 0; i < birds.length; ++i) {
    const b = birds[i]
    // Circulating neighbors share a flow field. Slightly different periods
    // let the outside of a bank overtake the core without an all-pairs search.
    const angle = b.phase + travel * (1 + 0.12 * b.depth) + drift * b.radius
    const u = b.radius * Math.cos(angle), v = b.radius * Math.sin(angle)
    const cross = v * cb + b.depth * sb
    const fold = u * (2.55 + 0.82 * bend) - sweep + 0.55 * cross
    const sinFold = Math.sin(fold), cosFold = Math.cos(fold)
    const pulse = Math.max(waveAge < 1 ? kickFront(u, waveAge, waveStrength) : 0,
                           oldAge < 1 ? 0.65 * kickFront(u, oldAge, oldStrength) : 0)
    const x = bankLimit(cx + span * u + 0.055 * cross * sinFold
            + 0.034 * Math.sin(2 * fold + 0.43 * t) + 0.016 * b.depth)
    const y = bankLimit(cy + lift * sinFold + cross * (spread + 0.047 * cosFold + 0.128 * pulse)
            + 0.042 * Math.cos(2 * fold + 0.36 * t) + 0.038 * b.depth
            + 0.012 * Math.sin(b.glide + 1.9 * t))

    // Follow the projected velocity, with enough inertia to bank smoothly
    // across a beat. A repaint while paused must not change the heading.
    if (t !== b.last) {
      if (b.last < 0) {
        b.vx = -0.006 * v
        b.vy = 0.003 * u - 0.009 * v * cosFold
      } else {
        b.vx += 0.26 * (x - b.x - b.vx)
        b.vy += 0.26 * (y - b.y - b.vy)
      }
      b.x = x
      b.y = y
      b.last = t
    }
    const dx = b.vx * width, dy = b.vy * height
    const mag = Math.sqrt(dx * dx + dy * dy) || 1
    const ca = dx / mag, sa = dy / mag, side = dx < 0 ? -1 : 1
    const flap = Math.sin(wing + b.feather + 0.8 * Math.sin(b.glide + 2.1 * t))
    const glide = Math.max(0, Math.cos(b.glide + 1.54 * t)) * (0.65 - 0.36 * air)
    const frame = Math.round(8 * (1 + flap * (1 - glide)))
    const pose = Math.round(1.5 + 1.45 * Math.sin(fold + 0.57 * b.depth))
    ctx.setTransform(ca, sa, -side * sa, side * ca, x * width, y * height)
    ctx.globalAlpha = Math.min(1, 0.76 + 0.16 * cosFold + 0.21 * pulse + 0.09 * air)
    // The lower atlas rows are solid outlines of the same European starling
    // as the feather masks. These hold up when rendered just a few pixels tall.
    ctx.drawImage(atlas, frame * 96, (pose + 4) * 96, 96, 96, -half, -half, size, size)
  }
  ctx.resetTransform()
}
