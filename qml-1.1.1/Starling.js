.pragma library

const tau = 2 * Math.PI

function makeFlock(count) {
  // A repeatable flock avoids reshuffling the scene on pause or a window resize.
  let state = 37103
  function random() {
    state = (state * 1664525 + 1013904223) >>> 0
    return state / 4294967296
  }
  const birds = []
  for (let i = 0; i < count; i++) {
    // A few birds cross close to the viewer on staggered lanes. Their size
    // and feather detail give the small silhouettes in the flock a scale.
    const leader = i < 5
    const depth = leader ? 0.985 + 0.015 * random() : random()
    // A golden-angle sequence with a little jitter distributes the central
    // flight line. Its two turning banks still bunch under the audio drive.
    const lane = leader ? [0.042, 0.306, 0.387, 0.436, 0.664][i]
                        : (0.11 + i * 0.61803398875 + random() * 0.029) % 1
    birds.push({
      lane, depth, leader, slot: i, pose: leader ? [3, 1, 2, 0, 3][i] : i % 4,
      closest: leader && (i === 1 || i === 3),
      offset: random() + random() + random() - 1.5,
      roll: tau * random(),
      bank: random() < 0.5 ? -1 : 1,
      wing: tau * random(),
      span: leader ? 3.6 + 1.05 * random() : (0.59 + 1.40 * Math.pow(depth, 5)) * (0.78 + 0.43 * random())
    })
  }
  // Locate the foreground birds first for occlusion. The vector flock
  // behind them is still painted from the farthest to the nearest.
  birds.sort((a, b) => b.leader - a.leader || a.depth - b.depth)
  const detailedCount = Math.min(64, Math.round(count * 0.28))
  for (let i = birds.length - detailedCount; i < birds.length; i++) birds[i].detailed = true
  return birds
}

function kickFront(x, age, strength) {
  const d = (Math.abs(x - 0.5) - age * 0.58) / 0.13
  return strength * (1 - age) * Math.exp(-d*d)
}

function bellyTones(pigments, inks) {
  if (!pigments.length || !inks.length) return []
  // The shaded breast stays in the bird's own horizontal palette band. Its
  // opaque feather coverage separates it from the translucent illuminated wing.
  return pigments.map((pigment, i) => Qt.colorEqual(pigment, inks[i]) ? Qt.darker(pigment, 1.35) : pigment)
}

function paint(ctx, width, height, flock) {
  const colors = flock.tones, edges = flock.litTones
  const t = flock.elapsed, bend = flock.turn, bass = flock.bass
  const travel = flock.travel, wingPhase = flock.wingPhase
  const waveAge = flock.waveAge, waveStrength = flock.waveStrength
  const oldAge = flock.oldWaveAge, oldStrength = flock.oldWaveStrength
  const scale = Math.min(height * 0.049, width * 0.013, 13)
  // A tall stage gives the nearest wingbeats space to read. Recede the
  // distant silhouettes instead of drawing hundreds of overlapping wings.
  const depth = Math.max(0, Math.min(1, (height - 130) / 180))
  const bendReach = 0.078 + 0.080 * bend + 0.012 * Math.sin(t * 0.43)
  const reachRate = 0.00516 * Math.cos(t * 0.43)
  const turnHeight = 0.097 + 0.155 * bend
  const glideTime = t * 0.64
  const foreground = []
  const middle = []
  for (const bird of flock.birds) {
    if (!bird.leader && !bird.detailed && bird.depth < depth * 0.73) continue
    // A traveling compression bunches neighbors into shoals. Wrap in the
    // margin beyond the stage so individuals never pop into view.
    const speed = 0.76 + 0.23 * bird.depth
    const u = (bird.lane + travel * speed) % 1
    const du = speed * (0.080 + 0.040 * bass)
    const curl = 2 * tau * u - 0.16 * t + 0.50 + bird.offset * 0.26
    const curlRate = 2 * tau * du - 0.16
    const reach = bendReach * (bird.leader ? 0.56 : 1 - 0.59 * depth)
    const edge = Math.min(1, 10 * Math.min(u, 1 - u))
    const gate = edge * edge * (3 - 2 * edge)
    const gateRate = 60 * edge * (1 - edge) * (u < 0.5 ? du : -du)
    const flightX = -0.085 + 1.17 * (u + gate * reach * Math.sin(curl))
    const sweep = tau * u - t * 0.34 - 0.80
    const twist = Math.sin(sweep + 1.1)
    const spread = Math.max(waveAge < 1 ? kickFront(flightX, waveAge, waveStrength) : 0,
                            oldAge < 1 ? 0.65 * kickFront(flightX, oldAge, oldStrength) : 0)
    const rise = 0.132 * Math.sin(sweep) - turnHeight * Math.cos(curl)
    const separation = 0.050 * twist + 0.036 * bass + 0.21 * spread
    const gust = 0.022 * Math.sin(t * 0.90 + bird.roll)
    // The low gliding bird and the high banking bird cross on different
    // vertical paths, so their flight profiles remain clear in the center.
    const altitudeOffset = bird.leader ? (bird.slot === 1 ? 0.28 : (bird.slot === 3 ? -0.115 : 0)) : 0
    // Midrange opens the crossing between the two banks above the flock.
    const crossing = (u - 0.49) / 0.15
    const lift = bird.leader ? 0 : (0.045 + 0.075 * bend) * Math.exp(-crossing * crossing)
    const y = 0.51 + rise + bird.bank * separation + altitudeOffset - lift
              + bird.offset * (0.059 + 0.063 * Math.abs(twist) + 0.118 * depth) + gust
              + (bird.depth - 0.48) * 0.091 * Math.sin(curl + 0.65)
              + (bird.leader ? (bird.closest ? 0.12 : 0.074) * bird.bank
                 : 0.034 * Math.sin(bird.roll + t * 0.28) + bird.bank * 0.021)
    // Project the turn obliquely so birds on the rising and falling banks
    // pass beside each other. The near portraits hold their own flight line.
    const shear = bird.leader ? 0 : 0.26
    // Depth parallax keeps the turning banks from collapsing into
    // one silhouette without per-frame pairwise collision checks.
    const x = flightX + (0.5 - y) * shear
            + (bird.leader ? 0 : .067 * depth * gate * Math.sin(bird.roll + glideTime))
    if (x < 0 || x > 1 || y < -0.20 || y > 1.20) continue

    // Follow the velocity around each turn, including the short return flight
    // on its far side. A tangent to y(x) would point those birds backward.
    const dx = 1.17 * (du + gate * reach * Math.cos(curl) * curlRate
                       + (reach * gateRate + gate * reachRate * (bird.leader ? 0.56 : 1 - 0.59 * depth)) * Math.sin(curl))
    const dy = (0.132 * Math.cos(sweep) + bird.bank * 0.050 * Math.cos(sweep + 1.1))
               * (tau * du - 0.34) + turnHeight * Math.sin(curl) * curlRate + 2 * crossing * lift * du / 0.15
    const angle = Math.atan2(height * dy * (bird.leader ? 0.29 : 1), width * (dx - shear * dy)) + bird.bank * 0.65 * spread
    const flap = Math.sin(wingPhase + bird.wing + 0.48 * Math.sin(sweep + bird.roll))
    const bank = Math.sin(curl + bird.roll * 0.42 + bird.bank * 0.4)
    const depthScale = bird.closest ? (bird.slot === 3 ? 1.11 : 1.24) : (bird.leader && bird.slot === 2 ? 0.76 : 1)
    const zoom = bird.leader ? 1.14 + 0.12 * depth : bird.detailed ? 1.10 : 1
    const size = scale * (bird.leader ? 1 : 1 - depth * .14) * bird.span * (0.98 + 0.16 * bank) * depthScale * zoom
    const index = Math.round(Math.max(0, Math.min(1, x)) * (colors.length - 1))
    const fade = Math.min(1, Math.max(0, x * 21), Math.max(0, (1 - x) * 21))
    if (bird.leader) {
      // The atlas has four illustrated poses, each hinged around the
      // shoulder over seventeen frames. Intermittent glides favor extension.
      const glide = Math.min(1, Math.max(0, (0.47 - y) / 0.22, 1.8 * Math.cos(t * 0.70 + bird.roll) + 0.35))
      const frame = 16 * (0.5 + 0.5 * flap) * (1 - 0.73 * glide)
      foreground[bird.slot] = {x, y, size, angle, frame, fade, ink: edges[index], pose: bird.pose}
      continue
    }
    let clearance = 1
    for (const close of foreground) {
      if (!close) continue
      const dx = (x - close.x) * width / (1.55 * close.size + 0.60 * size)
      if (Math.abs(dx) >= 1) continue
      const dy = (y - close.y) * height / (1.16 * close.size + 0.55 * size)
      const distance = Math.min(1, dx * dx + dy * dy)
      clearance = Math.min(clearance, distance * distance * (3 - 2 * distance))
    }
    if (clearance < 0.01) continue
    const face = (0.48 + 0.44 * bird.depth) * fade * clearance
    if (bird.detailed) {
      // The next depth layer still exposes a breast, wrist and feather
      // groups. All of its portraits share one drawing surface and tint.
      const glide = Math.max(0, Math.cos(glideTime + bird.roll))
      const frame = Math.round(8 * (1 + flap) * (1 - 0.59 * glide))
      middle.push({x, y, size, ca: Math.cos(angle), sa: Math.sin(angle), frame, pose: bird.pose,
        light: fade * clearance * (0.88 + 0.12 * (0.5 + 0.5 * bank))})
      continue
    }
    const nearY = 0.81 * flap - 0.54 - 0.25 * bank
    const farY = 0.76 * flap + 0.43 + 0.23 * bank
    const tipX = -0.78 + 0.16 * flap
    const ca = size * Math.cos(angle), sa = size * Math.sin(angle)
    ctx.setTransform(ca, sa, -sa, ca, x * width, y * height)

    // The far wing, breast and near wing overlap in that order. Both tips
    // beat together vertically, passing the body's horizon in side view.
    ctx.beginPath()
    ctx.moveTo(0.21, 0.02)
    ctx.quadraticCurveTo(0.03, farY * 0.79, -0.92, farY)
    ctx.quadraticCurveTo(-0.46, farY * 0.48, -0.32, 0.04)
    ctx.closePath()
    ctx.globalAlpha = face * 0.66
    ctx.fillStyle = edges[index]
    ctx.fill()
    ctx.beginPath()
    ctx.moveTo(0.83, -0.05)
    ctx.lineTo(0.60, -0.10)
    ctx.quadraticCurveTo(0.50, -0.22, 0.31, -0.15)
    ctx.quadraticCurveTo(0.05, -0.21, -0.37, -0.065)
    ctx.lineTo(-0.94, -0.045)
    ctx.lineTo(-0.96, 0.12)
    ctx.lineTo(-0.37, 0.085)
    ctx.quadraticCurveTo(0.19, 0.29, 0.54, 0.075)
    ctx.closePath()
    ctx.globalAlpha = face
    ctx.fillStyle = colors[index]
    ctx.fill()
    ctx.strokeStyle = edges[index]
    ctx.lineWidth = Math.min(0.19, 0.80 / size)
    ctx.stroke()
    ctx.beginPath()
    ctx.moveTo(0.29, -0.07)
    ctx.quadraticCurveTo(0.12, nearY * 0.65 - 0.12, tipX, nearY)
    ctx.quadraticCurveTo(-0.40, nearY * 0.37 + 0.02, -0.27, 0.035)
    ctx.quadraticCurveTo(0.02, 0.13, 0.29, -0.07)
    ctx.closePath()
    ctx.fillStyle = edges[index]
    ctx.globalAlpha = face * (0.81 + 0.17 * bank)
    ctx.fill()
    if (bird.depth > 0.46) {
      // The pigment edge outlines the lit wing against a bright backdrop;
      // the contrasting wing surface remains legible over dark artwork.
      ctx.strokeStyle = colors[index]
      ctx.lineWidth = Math.min(0.22, 1.15 / size)
      ctx.stroke()
    }
  }
  ctx.resetTransform()
  return { foreground, middle }
}
