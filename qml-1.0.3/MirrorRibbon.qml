pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons

Item {
  id: root
  property color coverLight: tones.length ? tones[Math.floor(tones.length / 2)] : "transparent"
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
  readonly property real axis: height - Math.min(height * 0.34, centerHeight * (lyricsBelow ? 0.40 : 0.49))
  ShaderEffect {
    objectName: "mirrorShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    readonly property color glintColor: root.coverLight
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.axis)
    readonly property vector4d motion: Qt.vector4d(root.targetCenterX, root.phase,
      root.flash, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.bass, root.mid, root.high, root.midAccent)
    readonly property vector4d wave: Qt.vector4d(root.waveAge, root.beatStrength, root.highAccent, 0)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d b0: root.bands0
    readonly property vector4d b1: root.bands1
    readonly property vector4d b2: root.bands2
    readonly property vector4d b3: root.bands3
    property var paletteStrip: root.paletteTexture
    fragmentShader: "mirror.frag.qsb"
  }

  // The software path uses the same sixteen bands and three independently
  // driven ribbons. Each point stores both edges and its reflection scale.
  readonly property var folds: {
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
    const count = Math.max(40, Math.min(144, Math.ceil(width / 6)))
    const drive = Math.min(1, vocal * 0.65 + lyricPulse * 0.72 + lyricPresence * 0.28)
    const target = Math.min(0.9, Math.max(0.1, targetCenterX / width))
    const voiceCenter = target + (playing ? 0.074 * (mid - bass) + 0.055 * Math.sin(phase * 0.61) * drive : 0)
    for (let j = 0; j <= count; ++j) {
      const u = j / count, x = width * u
      const across = Math.abs(u - target) / Math.max(target, 1 - target)
      const voiceU = (u - voiceCenter) / Math.max(target, 1 - target)
      const limit = playing ? Math.min(axis * 0.78, heightLimit(x, 0) * 0.68) : centerHeight * 0.24
      const env = playing ? 0.9 * bandAt(u) + 0.1 * bandAt(1 - u) : 0.12 + 0.05 * Math.sin(u * 12.56)
      const main = Math.max(3, limit * (0.08 + env * 0.92) *
        (0.84 + 0.16 * Math.sin(u * 11 - phase * 1.25) * Math.cos(across * 3.5 + phase * 0.5) + 0.14 * flash))
      const anchored = 0.68 + 0.32 * Math.sin(Math.abs(voiceU) * 14 - phase * 2.2)
      const traveling = 0.69 + 0.31 * Math.cos(voiceU * 12.3 - phase * 1.35 + 0.42 * bandAt(1 - u))
      const ripple = 0.56 * anchored + 0.44 * traveling + 0.06 * Math.exp(-across * across * 3.2) * drive
      const knot = Math.exp(-Math.pow((u - voiceCenter) / (0.105 + 0.075 * mid), 2))
      const voice = Math.max(2, limit * (0.05 + (mid * 0.42 + drive * 0.58) * (0.45 + 0.55 * Math.exp(-across * across * 3.2))) *
        ripple) + (playing ? limit * 0.145 * knot * drive : 0)
      const treble = Math.max(1.5, limit * (0.04 + (high * 0.65 + env * 0.35) * 0.48) * (0.65 + 0.35 * Math.sin(u * 32 - phase * 2.8)))
      const fold = 0.5 + 0.5 * Math.sin(u * 14 - phase * 0.78)
      const twist = 0.5 + 0.5 * Math.cos(u * 20 + phase * 0.65)
      const reflect = Math.min(0.60, Math.max(1, height - axis - 4) / Math.max(1, limit))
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
    property var folds: root.folds
    property var colors: root.tones
    property color glint: root.coverLight
    onGlintChanged: if (visible) requestPaint()
    onFoldsChanged: if (visible) requestPaint()
    onColorsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!folds.length || !colors.length) return
      const brush = ctx.createLinearGradient(0, 0, width, 0)
      const lit = ctx.createLinearGradient(0, 0, width, 0)
      const reflectedLit = ctx.createLinearGradient(0, 0, width, 0)
      reflectedLit.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      lit.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      brush.addColorStop(0, Commons.Util.alpha(colors[0], 0))
      for (let i = 0; i < colors.length; ++i) {
        const u = (i + 0.5) / colors.length
        const fade = Math.min(1, u * 15, (1 - u) * 15)
        const tint = Qt.tint(colors[i], Commons.Util.alpha(glint, 0.16 + 0.22 * Math.sin(u * Math.PI)))
        brush.addColorStop(u, Commons.Util.alpha(colors[i], fade))
        const main = folds[2]
        const j = Math.min(main.length - 2, Math.floor(u * (main.length - 1)))
        const slope = (main[j + 1][1] - main[j][1]) / (main[j + 1][0] - main[j][0])
        const faceLight = 0.84 + 0.16 * slope / Math.sqrt(1 + slope * slope)
        const depth = main[j][1] * main[j][3] / Math.max(1, height - root.axis)
        lit.addColorStop(u, Commons.Util.alpha(tint, fade * faceLight))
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
        const strength = intensity * (root.playing ? 1 : 0.38) * (reflected ? 0.57 : 1)
        function y(p, depth) {
          return root.axis - (p[1] - depth * p[2]) * (reflected ? -p[3] : 1)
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
            ctx.lineTo(points[i][0], ypos + (root.axis - ypos) * points[i][4])
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.145
          ctx.fill()
          trace(0)
          for (let i = points.length - 1; i >= 0; --i) {
            const p = points[i]
            ctx.lineTo(p[0], root.axis - p[1] * 0.29 * (reflected ? -p[3] : 1))
          }
          ctx.closePath()
          ctx.globalAlpha = strength * 0.16
          ctx.fill()
        }
        face(1, 0.20)
        face(0.60, 0.16)
        face(0.24, 0.15)
        ctx.strokeStyle = reflected ? reflectedLit : lit
        trace(1)
        ctx.lineWidth = 1.05
        ctx.globalAlpha = strength * 0.23
        ctx.stroke()
        trace(0)
        ctx.lineWidth = 3.5
        ctx.globalAlpha = strength * 0.13
        ctx.stroke()
        ctx.lineWidth = 1.35
        ctx.globalAlpha = strength
        ctx.stroke()
        if (main) {
          for (let j = 0; j < 2; ++j) {
            ctx.beginPath()
            for (let i = 0; i < points.length; ++i) {
              const p = points[i], u = p[0] / width
              const weave = j === 0 ? 0.38 + 0.26 * Math.sin(u * 16 - root.phase * 0.78)
                : 0.49 + 0.30 * Math.cos(u * 19 + root.phase * 0.61)
              let ypos = y(p, weave)
              if (j === 1) {
                const target = Math.min(0.9, Math.max(0.1, root.targetCenterX / width))
                const across = (u - target) / Math.max(target, 1 - target)
                const pull = 0.23 + 0.15 * Math.sin(across * 6 - root.phase * 0.73)
                ypos += (y(folds[1][i], 0.20) - ypos) * pull
              }
              if (i === 0) ctx.moveTo(p[0], ypos)
              else ctx.lineTo(p[0], ypos)
            }
            ctx.globalAlpha = strength * (reflected ? 0.09 : 0.23)
            ctx.lineWidth = 1.1
            ctx.stroke()
          }
        }
      }
      const gains = [0.38 + 0.43 * root.high, 0.56 + 0.34 * root.vocal, 0.90]
      for (let i = 0; i < folds.length; ++i) {
        ribbon(folds[i], true, gains[i] * [0.36, 0.70, 1][i], i === 2)
        ribbon(folds[i], false, gains[i], i === 2)
      }
      ctx.globalAlpha = 0.40 + 0.38 * root.bass
      ctx.fillRect(0, root.axis, width, 1)
    }
  }
}
