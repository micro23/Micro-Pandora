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
  readonly property real axis: panoramic ? height * 0.5 : height - Math.min(height * 0.34, centerHeight * (lyricsBelow ? 0.40 : 0.49))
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
  // driven ribbons. Each point stores both edges and its reflection scale.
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
      return Math.pow(Math.min(1, Math.max(0, ((a * t + b) * t + 0.5 * (right - prev)) * t + left)), 1.10)
    }
    const ribbons = [[], [], []]
    const count = Math.max(40, Math.min(288, Math.ceil(width / 6)))
    const drive = vocalDrive
    const sweep = panoramic && playing
    const profile = []
    // Forward and reflected sampling use the same lattice.
    for (let j = 0; j <= count; ++j) profile.push(bandAt(j / count))
    for (let j = 0; j <= count; ++j) {
      const u = j / count, x = width * u
      const across = Math.abs(u - target) / Math.max(target, 1 - target)
      const voiceU = (u - voiceCenter) / Math.max(target, 1 - target)
      const limit = playing ? Math.min(axis * 0.78, heightLimit(x, 0) * 0.68) : centerHeight * 0.24
      const reverseBand = profile[count - j]
      const env = playing ? 0.9 * profile[j] + 0.1 * reverseBand : 0.12 + 0.05 * Math.sin(u * 12.56)
      const lane = Math.min(1, Math.abs(voiceU) * 1.75)
      const spread = sweep ? lane * (2 - lane) : 0
      const knotDistance = Math.min(1, Math.abs(voiceU) * 6)
      const pinch = sweep ? 0.08 + 0.92 * knotDistance * knotDistance * (3 - 2 * knotDistance) : 1
      const widthDrive = spread * (0.18 + 0.25 * bass + 0.17 * drive)
      const main = pinch * Math.max(3, limit * Math.min(1, 0.08 + env * 0.92 + widthDrive) *
        (0.84 + 0.16 * Math.sin(u * 11 - phase * 1.25) * Math.cos(across * 3.5 + phase * 0.5) + 0.14 * flash))
      const anchored = 0.68 + 0.32 * Math.sin(Math.abs(voiceU) * 14 - phase * 2.2)
      const traveling = 0.69 + 0.31 * Math.cos(voiceU * 12.3 - phase * 1.35 + 0.42 * reverseBand)
      const ripple = 0.56 * anchored + 0.44 * traveling + 0.06 * Math.exp(-across * across * 3.2) * drive
      const knot = Math.exp(-Math.pow((u - voiceCenter) / (0.105 + 0.075 * mid), 2))
      const voice = pinch * Math.max(2, limit * (0.05 + widthDrive * 0.82 + (mid * 0.42 + drive * 0.58) * (0.45 + 0.55 * Math.exp(-across * across * 3.2))) *
        ripple) + (playing ? pinch * limit * 0.145 * knot * drive : 0)
      const trebleBand = 0.66 * high + 0.34 * (playing ? reverseBand : env)
      const treble = pinch * Math.max(1.5, limit * (0.04 + widthDrive * 0.85 + trebleBand * (0.56 + 0.22 * highAccent)) * (0.60 + 0.40 * Math.sin(u * 25 - phase * 2.8)))
      const fold = 0.5 + 0.5 * Math.sin(u * 14 - phase * 0.78)
      const twist = 0.5 + 0.5 * Math.cos(u * 20 + phase * 0.65)
      const reflect = Math.min(panoramic ? 1 : 0.60, Math.max(1, height - axis - 4) / Math.max(1, limit))
      ribbons[0].push([x, treble, Math.min(treble * 0.80, 1 + limit * (0.025 + 0.085 * fold)), reflect])
      ribbons[1].push([x, voice, Math.min(voice * 0.88, 2 + limit * (0.11 + 0.30 * twist) * (0.62 + 0.38 * drive)), reflect])
      const widthMain = Math.min(main * 0.91, 3 + limit * (0.15 + 0.38 * fold) * (0.64 + 0.36 * env))
      const crossing = knot * Math.min(main * 0.28, Math.max(0, main - voice) * 0.70)
      ribbons[2].push([x, main, Math.min(main * 0.93, widthMain + crossing), reflect, knot])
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
      const reflectedLit = ctx.createLinearGradient(0, 0, width, 0)
      const voiceShine = ctx.createLinearGradient(0, 0, width, 0)
      reflectedLit.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      lit.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      brush.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      for (let i = 0; i < colors.length; ++i) {
        const u = (i + 0.5) / colors.length
        const fade = Math.min(1, u * 15, (1 - u) * 15)
        const glint = highlights[i] || colors[i]
        const tint = Qt.tint(rims[i] || colors[i], Commons.Util.alpha(glint, 0.34 + 0.26 * Math.sin(u * Math.PI)))
        brush.addColorStop(u, Commons.Util.alpha(colors[i], fade))
        const main = folds[2]
        const j = Math.min(main.length - 2, Math.floor(u * (main.length - 1)))
        const slope = (main[j + 1][1] - main[j][1]) / (main[j + 1][0] - main[j][0])
        const faceLight = 0.84 + 0.16 * slope / Math.sqrt(1 + slope * slope)
        const depth = main[j][1] * main[j][3] / Math.max(1, height - axis)
        lit.addColorStop(u, Commons.Util.alpha(tint, fade * faceLight))
        voiceShine.addColorStop(u, Commons.Util.alpha(glint, main[j][4] * fade))
        reflectedLit.addColorStop(u, Commons.Util.alpha(tint, fade * faceLight *
          (0.73 + 0.24 * Math.sin(u * Math.PI)) * Math.exp(-0.27 * depth)))
      }
      reflectedLit.addColorStop(1, Commons.Util.alpha(colors[colors.length - 1], 0))
      lit.addColorStop(1, Commons.Util.alpha(colors[colors.length - 1], 0))
      brush.addColorStop(1, Commons.Util.alpha(colors[colors.length - 1], 0))
      ctx.fillStyle = brush
      ctx.strokeStyle = brush
      ctx.lineJoin = "round"

      function ribbon(points, reflected, intensity, main) {
        const strength = intensity * (root.playing ? 1 : 0.38) * (reflected ? (root.panoramic ? 0.82 : 0.62) : 1)
        function y(p, depth) {
          return axis - (p[1] - depth * p[2]) * (reflected ? -p[3] : 1)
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
            const ypos = throat + (ridge - throat) * p[4] * 0.78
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
            ctx.lineTo(points[i][0], ypos + (axis - ypos) * points[i][4])
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.145
          ctx.fill()
          trace(0)
          for (let i = points.length - 1; i >= 0; --i) {
            const p = points[i]
            ctx.lineTo(p[0], axis - p[1] * 0.29 * (reflected ? -p[3] : 1))
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.16
          ctx.fill()
        }
        // A narrow reflected ribbon needs fewer coverage layers. Spend
        // the saved draws on a feathered, brighter leading edge.
        face(1, 0.15)
        const steps = reflected ? 2 : main ? 5 : 3
        for (let i = 1; i <= steps; i++)
          face(i / (steps + 1), (0.86 / steps) * (1 - i / (steps + 2)))
        ctx.strokeStyle = reflected ? reflectedLit : lit
        trace(1)
        ctx.lineWidth = 1.05
        ctx.globalAlpha = strength * 0.23
        ctx.stroke()
        trace(0)
        if (!reflected) {
          ctx.lineWidth = 11
          ctx.globalAlpha = strength * 0.10
          ctx.stroke()
        }
        ctx.lineWidth = 4.5
        ctx.globalAlpha = strength * 0.24
        ctx.stroke()
        ctx.lineWidth = 1.35
        ctx.globalAlpha = strength
        ctx.stroke()
        if (main) {
          // Interleave parallel threads through the main sweep. Batch the
          // narrow paths into a single stroke, including their turning points.
          const count = reflected ? 4 : 7
          ctx.beginPath()
          for (let strand = 1; strand <= count; ++strand) {
            const depth = strand / (count + 1)
            for (let i = 0; i < points.length; ++i) {
              const p = points[i]
              const outer = y(p, depth)
              const inner = y(folds[1][i], depth)
              const pull = depth * (0.15 + p[4] * 0.6)
              const position = outer + (inner - outer) * pull
              if (i === 0) ctx.moveTo(p[0], position)
              else ctx.lineTo(p[0], position)
            }
          }
          ctx.globalAlpha = strength * (reflected ? 0.095 : 0.15)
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
            ctx.globalAlpha = strength * (reflected ? 0.18 : 0.33)
            ctx.lineWidth = 1.1
            ctx.stroke()
          }
        }
      }
      const gains = [0.45 + 0.42 * root.high, 0.62 + 0.34 * root.vocal, 0.96]
      for (let i = 0; i < folds.length; ++i) {
        ribbon(folds[i], true, gains[i] * [0.36, 0.70, 1][i], i === 2)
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
            const y = axis - p[1] * (reflected ? -p[3] : 1)
            if (i === 0) ctx.moveTo(p[0], y)
            else ctx.lineTo(p[0], y)
          }
          const strength = (0.72 + 0.28 * root.vocalDrive) * (reflected ? 0.53 : 1)
          ctx.lineWidth = 6
          ctx.globalAlpha = 0.25 * strength
          ctx.stroke()
          ctx.lineWidth = 1.65
          ctx.globalAlpha = strength
          ctx.stroke()
        }
        // The vocal fold and its reflection meet in a narrow pool of light.
        const x = root.voiceCenter * width
        const reach = width * (0.034 + 0.025 * root.vocalDrive)
        const glint = highlights[Math.max(0, Math.min(highlights.length - 1, Math.floor(root.voiceCenter * highlights.length)))]
        if (root.panoramic) {
          const pool = ctx.createRadialGradient(x, axis, 0, x, axis, reach * 2)
          pool.addColorStop(0, Commons.Util.alpha(glint, 0.82))
          pool.addColorStop(0.31, Commons.Util.alpha(glint, 0.28))
          pool.addColorStop(1, Commons.Util.alpha(glint, 0))
          ctx.fillStyle = pool
          ctx.globalAlpha = 0.86
          ctx.fillRect(x - 2 * reach, axis - 2 * reach, 4 * reach, 4 * reach)
        }
        const span = reach * 2.4
        const beam = ctx.createLinearGradient(x - span, axis, x + span, axis)
        beam.addColorStop(0, Commons.Util.alpha(glint, 0))
        beam.addColorStop(0.50, glint)
        beam.addColorStop(1, Commons.Util.alpha(glint, 0))
        ctx.fillStyle = beam
        ctx.globalAlpha = 0.40 + 0.31 * root.vocalDrive
        ctx.fillRect(x - span, axis - 0.6, span * 2, 1.2)
        const shine = ctx.createLinearGradient(x - reach, 0, x + reach, 0)
        shine.addColorStop(0, Commons.Util.alpha(glint, 0))
        shine.addColorStop(0.5, glint)
        shine.addColorStop(1, Commons.Util.alpha(glint, 0))
        ctx.fillStyle = shine
        ctx.globalAlpha = 0.27
        ctx.fillRect(x - reach, axis - 1.5, 2 * reach, 4)
        ctx.globalAlpha = 0.55 + 0.35 * root.bass
        ctx.fillRect(x - reach, axis, 2 * reach, 1.25)
      }
    }
  }
}
