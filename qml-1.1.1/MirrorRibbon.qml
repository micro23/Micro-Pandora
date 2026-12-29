pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons

Item {
  id: root
  property var litTones: tones
  property var glintTones: litTones
  required property var paletteTexture

  required property var tones
  required property bool playing
  required property real centerHeight
  required property var heightLimit
  property bool lyricsBelow: false
  property real protectedCenterX: width / 2
  property real protectedWidth: 0
  property real targetCenterX: width / 2
  property real phase: 0
  property real flash: 0
  property real bass: 0
  property real mid: 0
  property real high: 0
  property real midAccent: 0
  property real highAccent: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0
  property vector4d bands0: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands1: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands2: Qt.vector4d(0, 0, 0, 0)
  property vector4d bands3: Qt.vector4d(0, 0, 0, 0)

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || driveShader.status === ShaderEffect.Error || paletteTexture?.status === Image.Error
  readonly property bool panoramic: centerHeight >= height - 0.5
  readonly property real axis: panoramic ? height * 0.5 : height - Math.min(height * 0.50, centerHeight * (lyricsBelow ? 0.48 : 0.50))
  readonly property real vocalDrive: Math.min(1, vocal * 0.65 + lyricPulse * 0.72 + lyricPresence * 0.28)
  readonly property real target: Math.min(0.9, Math.max(0.1, targetCenterX / Math.max(1, width)))
  readonly property real voiceCenter: target + (playing ? 0.074 * (mid - bass) + 0.055 * Math.sin(phase * 0.61) * vocalDrive : 0)
  ShaderEffect {
    id: driveShader
    objectName: "mirrorShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.axis)
    readonly property vector4d motion: Qt.vector4d(root.targetCenterX, root.phase,
      root.flash, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.bass, root.mid, root.high, root.midAccent)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength, root.highAccent, 0)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, root.panoramic ? 1 : 0)
    readonly property vector4d b0: root.bands0
    readonly property vector4d b1: root.bands1
    readonly property vector4d b2: root.bands2
    readonly property vector4d b3: root.bands3
    property var paletteStrip: root.paletteTexture
    fragmentShader: "mirror.frag.qsb"
  }

  // The software path uses the same sixteen bands and three independently
  // driven ribbons. Each point stores both edges and the main crest weight.
  function buildFolds() {
    if (!software || !visible || width <= 0) return []
    const groups = [bands0, bands1, bands2, bands3]
    const values = []
    for (const v of groups) values.push(v.x, v.y, v.z, v.w)
    function bandAt(u) {
      const pos = Math.min(14.9999, Math.max(0, u * 15))
      const i = Math.floor(pos), t = pos - i
      const prev = values[Math.max(i - 1, 0)], left = values[i]
      const right = values[i + 1], next = values[Math.min(15, i + 2)]
      const a = 0.5 * (-prev + 3 * left - 3 * right + next)
      const b = 0.5 * (2 * prev - 5 * left + 4 * right - next)
      return Math.min(1, Math.max(0, ((a * t + b) * t + 0.5 * (right - prev)) * t + left))
    }
    const ribbons = [[], [], []]
    const count = Math.max(40, Math.min(288, Math.ceil(width / 6)))
    const drive = vocalDrive
    const drift = .026 * Math.sin(phase * .71)
    const breath = .016 * Math.cos(phase * .92)
    const energy = Math.min(1, .54 * bass + .34 * mid + .23 * high + .11 * drive)
    const strength = playing ? .76 + .20 * energy + .09 * flash : .15
    function fold(t, center, radius) {
      const v = Math.min(1, Math.abs(t - center) / radius)
      return 1 - v * v * (3 - 2 * v)
    }
    function soften(value) {
      const excess = Math.max(0, value - .8)
      return value - excess * excess / (excess + .20)
    }
    const profile = []
    // Forward and reflected sampling use the same lattice.
    for (let j = 0; j <= count; ++j) profile.push(bandAt(j / count))
    for (let j = 0; j <= count; ++j) {
      const u = j / count, x = width * u
      const t = u - .42 * (target - .5) * 4 * u * (1 - u)
      const limit = Math.max(1, Math.min(axis, height - axis, heightLimit(x, 0) * .68) - 4)
      const env = playing ? profile[j] : 0, reverse = playing ? profile[count - j] : 0
      const a = fold(t, .183 + drift, .144 + .020 * bass)
      const b = fold(t, .403 - breath, .088 + .019 * mid)
      const c = fold(t, .556 - drift + .018 * drive, .137)
      const d = fold(t, .855 + breath, .119 + .022 * high)
      const crest = a * (.82 + .17 * bass) + b * (.45 + .26 * mid)
                  + c * (.71 + .24 * drive) + d * (.84 + .15 * high)
      const cross = .63 * fold(t, .315 + breath, .116) + .85 * fold(t, .469 + drift, .15)
                  + .66 * fold(t, .669 - breath, .139) + .81 * fold(t, .742 - .6 * drift, .096)
      const sweep = .5 + .5 * Math.cos(t * 31 - phase * 1.48 + 2.5 * env)
      const taper = 1 - fold(Math.min(u, 1 - u), 0, .11)
      const main = limit * soften(taper * (crest * strength + (.22 * env + .12 * reverse) * (.37 + .63 * crest)))
      const voice = limit * soften(taper * (cross * strength * (.58 + .22 * drive) + .22 * reverse))
      const treble = limit * soften(taper * ((.08 + .58 * sweep) * strength + .24 * env + (playing ? .14 * high : 0)))
      const knot = c
      const crease = 0.5 + 0.5 * Math.sin(u * 14 - phase * 0.78)
      const twist = 0.5 + 0.5 * Math.cos(u * 20 + phase * 0.65)
      ribbons[0].push([x, treble, Math.min(treble * 0.80, 1 + limit * (0.025 + 0.085 * crease))])
      ribbons[1].push([x, voice, Math.min(voice * 0.88, 2 + limit * (0.11 + 0.30 * twist) * (0.62 + 0.38 * drive))])
      const widthMain = Math.min(main * 0.91, 3 + limit * (0.15 + 0.38 * crease) * (0.64 + 0.36 * env))
      const crossing = knot * Math.min(main * 0.28, Math.max(0, main - voice) * 0.70)
      ribbons[2].push([x, main, Math.min(main * 0.93, widthMain + crossing), knot])
    }
    return ribbons
  }

  Canvas {
    renderStrategy: Canvas.Threaded
    anchors.fill: parent
    visible: root.software && root.visible
    // One audio frame updates multiple uniforms in sequence. Invalidate the
    // Canvas here and build the three ribbons once, at paint time.
    readonly property var inputs: visible ? [
      root.bands0, root.bands1, root.bands2, root.bands3, root.phase, root.flash,
      root.bass, root.mid, root.high, root.highAccent, root.vocal, root.vocalDrive,
      root.voiceCenter, root.playing, root.target, root.axis, root.centerHeight,
      root.protectedCenterX, root.protectedWidth, root.heightLimit, width, height
    ] : null
    property var colors: root.tones
    property var highlights: root.glintTones
    property var rims: root.litTones
    onHighlightsChanged: if (visible) requestPaint()
    onInputsChanged: if (visible) requestPaint()
    onRimsChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      const axis = root.axis
      const phase = root.phase
      const folds = root.buildFolds()
      if (!folds.length || !colors.length) return
      const brush = ctx.createLinearGradient(0, 0, width, 0)
      const lit = ctx.createLinearGradient(0, 0, width, 0)
      const voiceShine = ctx.createLinearGradient(0, 0, width, 0)
      lit.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      brush.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      for (let i = 0; i < colors.length; ++i) {
        const u = (i + 0.5) / colors.length
        const edge = Math.min(1, u * 15, (1 - u) * 15)
        const fade = edge * edge * (3 - 2 * edge)
        const glint = highlights[i] || colors[i]
        const tint = Qt.tint(rims[i] || colors[i], Commons.Util.alpha(glint, 0.34 + 0.26 * Math.sin(u * Math.PI)))
        brush.addColorStop(u, Commons.Util.alpha(colors[i], fade))
        const main = folds[2]
        const j = Math.min(main.length - 2, Math.floor(u * (main.length - 1)))
        const slope = (main[j + 1][1] - main[j][1]) / (main[j + 1][0] - main[j][0])
        const faceLight = 0.84 + 0.16 * slope / Math.sqrt(1 + slope * slope)
        lit.addColorStop(u, Commons.Util.alpha(tint, fade * faceLight))
        voiceShine.addColorStop(u, Commons.Util.alpha(glint, main[j][3] * fade))
      }
      lit.addColorStop(1, Commons.Util.alpha(colors[colors.length - 1], 0))
      brush.addColorStop(1, Commons.Util.alpha(colors[colors.length - 1], 0))
      ctx.fillStyle = brush
      ctx.strokeStyle = brush
      ctx.lineJoin = "round"

      function ribbon(points, reflected, intensity, main) {
        const strength = intensity * (root.playing ? 1 : 0.38)
        function y(p, depth) {
          return axis - (p[1] - depth * p[2]) * (reflected ? -1 : 1)
        }
        function trace(depth) {
          ctx.beginPath()
          ctx.moveTo(points[0][0], y(points[0], depth))
          for (let i = 1; i < points.length; i++) ctx.lineTo(points[i][0], y(points[i], depth))
        }
        function face(depth, alpha) {
          trace(0)
          for (let i = points.length - 1; i >= 0; --i) ctx.lineTo(points[i][0], y(points[i], depth))
          ctx.closePath()
          ctx.globalAlpha = strength * alpha
          ctx.fill()
        }
        if (main) {
          const voice = folds[1]
          ctx.beginPath()
          for (let i = 0; i < points.length; ++i) {
            const p = points[i]
            const ridge = y(p, 0), throat = y(voice[i], 0)
            const ypos = throat + (ridge - throat) * p[3] * 0.78
            if (i === 0) ctx.moveTo(p[0], ypos)
            else ctx.lineTo(p[0], ypos)
          }
          for (let i = points.length - 1; i >= 0; --i) ctx.lineTo(points[i][0], y(voice[i], 0))
          ctx.closePath()
          ctx.globalAlpha = strength * (0.15 + 0.09 * root.vocal)
          ctx.fill()
          ctx.beginPath()
          for (let i = 0; i < points.length; ++i) {
            const ypos = y(voice[i], 0)
            if (i === 0) ctx.moveTo(points[i][0], ypos)
            else ctx.lineTo(points[i][0], ypos)
          }
          for (let i = points.length - 1; i >= 0; --i) {
            const ypos = y(voice[i], 0)
            ctx.lineTo(points[i][0], ypos + (axis - ypos) * points[i][3])
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.145
          ctx.fill()
          trace(0)
          for (let i = points.length - 1; i >= 0; --i) {
            const p = points[i]
            ctx.lineTo(p[0], axis - p[1] * 0.29 * (reflected ? -1 : 1))
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.16
          ctx.fill()
        }
        face(1, 0.15)
        const steps = main ? 4 : 2
        for (let i = 1; i <= steps; i++)
          face(i / (steps + 1), (0.86 / steps) * (1 - i / (steps + 2)))
        ctx.strokeStyle = lit
        trace(1)
        ctx.lineWidth = 1.05
        ctx.globalAlpha = strength * 0.23
        ctx.stroke()
        trace(0)
        ctx.lineWidth = 10
        ctx.globalAlpha = strength * .095
        ctx.stroke()
        ctx.lineWidth = 4.5
        ctx.globalAlpha = strength * 0.24
        ctx.stroke()
        ctx.lineWidth = 1.35
        ctx.globalAlpha = strength
        ctx.stroke()
        if (main) {
          // Interleave parallel threads through the main sweep. Batch the
          // narrow paths into a single stroke, including their turning points.
          const count = 6
          ctx.beginPath()
          for (let strand = 1; strand <= count; ++strand) {
            const depth = strand / (count + 1)
            for (let i = 0; i < points.length; ++i) {
              const p = points[i]
              const outer = y(p, depth)
              const inner = y(folds[1][i], depth)
              const pull = depth * (0.15 + p[3] * 0.6)
              const position = outer + (inner - outer) * pull
              if (i === 0) ctx.moveTo(p[0], position)
              else ctx.lineTo(p[0], position)
            }
          }
          ctx.globalAlpha = strength * .17
          ctx.lineWidth = 0.78
          ctx.stroke()
          for (let j = 0; j < 2; ++j) {
            ctx.beginPath()
            for (let i = 0; i < points.length; ++i) {
              const p = points[i], u = p[0] / width
              const weave = j === 0 ? 0.38 + 0.26 * Math.sin(u * 16 - phase * 0.78)
                : 0.49 + 0.30 * Math.cos(u * 19 + phase * 0.61)
              let ypos = y(p, weave)
              if (j === 1) {
                const target = Math.min(0.9, Math.max(0.1, root.targetCenterX / width))
                const across = (u - target) / Math.max(target, 1 - target)
                const pull = 0.23 + 0.15 * Math.sin(across * 6 - phase * 0.73)
                ypos += (y(folds[1][i], 0.20) - ypos) * pull
              }
              if (i === 0) ctx.moveTo(p[0], ypos)
              else ctx.lineTo(p[0], ypos)
            }
            ctx.globalAlpha = strength * .25
            ctx.lineWidth = 1.1
            ctx.stroke()
          }
        }
      }
      const gains = [.23 + .32 * root.high, .45 + .24 * root.vocal, .96]
      for (let i = 0; i < folds.length; ++i) {
        ribbon(folds[i], true, gains[i], i === 2)
        ribbon(folds[i], false, gains[i], i === 2)
      }
      ctx.globalAlpha = 0.40 + 0.38 * root.bass
      ctx.fillRect(0, axis, width, 1)
      if (root.playing) {
        // The midrange crest passes in front where the folds cross. Paint
        // its soft shoulder, then its narrow seam over the translucent face.
        ctx.strokeStyle = voiceShine
        for (const reflected of [true, false]) {
          ctx.beginPath()
          for (let i = 0; i < folds[1].length; ++i) {
            const p = folds[1][i]
            const y = axis - p[1] * (reflected ? -1 : 1)
            if (i === 0) ctx.moveTo(p[0], y)
            else ctx.lineTo(p[0], y)
          }
          const strength = (0.72 + 0.28 * root.vocalDrive)
          ctx.lineWidth = 6
          ctx.globalAlpha = 0.25 * strength
          ctx.stroke()
          ctx.lineWidth = 1.65
          ctx.globalAlpha = strength
          ctx.stroke()
        }
      }
    }
  }
}
