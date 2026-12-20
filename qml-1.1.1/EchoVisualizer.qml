pragma ComponentBehavior: Bound
import QtQuick
import "Api.js" as Api

Item {
  id: root
  property var pillarEdges: pillarTones
  property var crestTones: tones
  required property var paletteTexture
  objectName: "echoVisualizer"

  required property var pillarTones
  required property var tones
  required property bool running
  property real phase: 0
  property real flash: 0
  property real waveAge: 1
  property real beatStrength: 0
  property real highLevel: 0
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || driveShader.status === ShaderEffect.Error || paletteTexture?.status === Image.Error
    || glassTexture.status === Image.Error
  readonly property int bands: 16
  readonly property int rearBands: 32
  readonly property real crownWidth: width * 0.78
  readonly property real horizonY: height * 0.40
  readonly property int depth: 7
  readonly property real sliceSeconds: 0.095
  property real skyPad: height * 0.72
  property real progress: 0
  property var history: []
  property var contours: []
  property var rearLevels: []
  property var slicePeaks: []
  readonly property real bass: Math.max(rearLevels[0] || 0, rearLevels[1] || 0, rearLevels[2] || 0)

  onRunningChanged: {
    history = []
    contours = []
    rearLevels = []
    slicePeaks = []
    progress = 0
  }

  function sample(levels, elapsed) {
    if (!running || !levels.length) return
    rearLevels = Api.downsampleBands(levels, rearBands, 0.85)
    const live = Api.downsampleBands(levels, bands, 1)
    for (let i = 0; i < bands; ++i)
      slicePeaks[i] = Math.max(slicePeaks[i] || 0, live[i])
    const next = progress + elapsed / sliceSeconds
    if (next < 1) {
      progress = next
      return
    }
    progress = next - 1
    const slice = slicePeaks.map((peak, i) => peak * 0.72 + live[i] * 0.28)
    slicePeaks = []
    const audible = slice.some(value => value > 0.015)
    if (!audible && !history.length) return
    // A new attack rises against the measured level of the preceding slice.
    // Holding a note keeps a ridge in the same lane. A falling note recedes.
    const previous = history[0]
    const profile = audible ? slice.map((level, i) => {
      const delta = level - (previous ? previous[i] : 0)
      const neighbors = (slice[Math.max(0, i - 1)] + slice[Math.min(bands - 1, i + 1)]) * 0.5
      const relief = 0.51 * Math.max(0, delta) + 0.28 * Math.min(0, delta) + 0.16 * (level - neighbors)
      return Math.max(0, Math.min(1, level + relief))
    }) : null
    const rows = [audible ? slice : null].concat(history.slice(0, depth - 1))
    history = rows.some(row => row !== null) ? rows : []
    contours = history.length ? [profile].concat(contours.slice(0, depth - 1)) : []
  }

  function group(values, offset) {
    if (!values || !values.length) return Qt.vector4d(0, 0, 0, 0)
    return Qt.vector4d(values[offset], values[offset + 1], values[offset + 2], values[offset + 3])
  }

  Image {
    id: glassTexture
    source: root.visible && GraphicsInfo.api !== GraphicsInfo.Software ? "meter-glass.png" : ""
    visible: false
    smooth: true
  }

  ShaderEffect {
    id: driveShader
    objectName: "echoShader"
    anchors.fill: parent
    anchors.topMargin: -root.skyPad
    visible: !root.software && width > 0 && height > 0
    readonly property vector2d fieldSize: Qt.vector2d(width, root.height)
    readonly property real skyPad: root.skyPad
    readonly property vector4d motion: Qt.vector4d(root.progress, root.phase, root.bass, root.running ? 1 : 0)
    readonly property vector4d wave: Qt.vector4d(root.highLevel, root.flash, root.waveAge, root.beatStrength)
    // Empty slices represent rests in the waterfall. Preserve that distinction
    // in the shader, where an absent row's sixteen amplitudes are all zero.
    readonly property int recordedRows: root.contours.reduce((mask, row, i) => row ? mask | (1 << i) : mask, 0)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, recordedRows)
    readonly property vector4d rear0: root.group(root.rearLevels, 0)
    readonly property vector4d rear1: root.group(root.rearLevels, 4)
    readonly property vector4d rear2: root.group(root.rearLevels, 8)
    readonly property vector4d rear3: root.group(root.rearLevels, 12)
    readonly property vector4d rear4: root.group(root.rearLevels, 16)
    readonly property vector4d rear5: root.group(root.rearLevels, 20)
    readonly property vector4d rear6: root.group(root.rearLevels, 24)
    readonly property vector4d rear7: root.group(root.rearLevels, 28)
    readonly property vector4d s0a: root.group(root.contours[0], 0)
    readonly property vector4d s0b: root.group(root.contours[0], 4)
    readonly property vector4d s0c: root.group(root.contours[0], 8)
    readonly property vector4d s0d: root.group(root.contours[0], 12)
    readonly property vector4d s1a: root.group(root.contours[1], 0)
    readonly property vector4d s1b: root.group(root.contours[1], 4)
    readonly property vector4d s1c: root.group(root.contours[1], 8)
    readonly property vector4d s1d: root.group(root.contours[1], 12)
    readonly property vector4d s2a: root.group(root.contours[2], 0)
    readonly property vector4d s2b: root.group(root.contours[2], 4)
    readonly property vector4d s2c: root.group(root.contours[2], 8)
    readonly property vector4d s2d: root.group(root.contours[2], 12)
    readonly property vector4d s3a: root.group(root.contours[3], 0)
    readonly property vector4d s3b: root.group(root.contours[3], 4)
    readonly property vector4d s3c: root.group(root.contours[3], 8)
    readonly property vector4d s3d: root.group(root.contours[3], 12)
    readonly property vector4d s4a: root.group(root.contours[4], 0)
    readonly property vector4d s4b: root.group(root.contours[4], 4)
    readonly property vector4d s4c: root.group(root.contours[4], 8)
    readonly property vector4d s4d: root.group(root.contours[4], 12)
    readonly property vector4d s5a: root.group(root.contours[5], 0)
    readonly property vector4d s5b: root.group(root.contours[5], 4)
    readonly property vector4d s5c: root.group(root.contours[5], 8)
    readonly property vector4d s5d: root.group(root.contours[5], 12)
    readonly property vector4d s6a: root.group(root.contours[6], 0)
    readonly property vector4d s6b: root.group(root.contours[6], 4)
    readonly property vector4d s6c: root.group(root.contours[6], 8)
    readonly property vector4d s6d: root.group(root.contours[6], 12)
    property var glassMap: glassTexture
    property var paletteStrip: root.paletteTexture
    fragmentShader: "echo.frag.qsb"
  }

  Repeater {
    model: root.software ? root.rearBands : 0
    MeterGlass {
      required property int index
      readonly property real level: root.rearLevels[index] || 0
      readonly property real pitch: root.crownWidth / root.rearBands
      width: Math.max(1, pitch * 0.56)
      height: 2 + Math.max(0, root.horizonY + root.skyPad - 5) * level * (2 - level)
      x: (root.width - root.crownWidth) * 0.5 + (index + 0.22) * pitch
      y: root.horizonY - height
      pigment: root.pillarTones[index] || "transparent"
      glint: root.pillarEdges[index] || pigment
      mirrored: index >= root.rearBands / 2
      opacity: root.running ? 1 : 0.32
    }
  }

  // Composite the terrain back-to-front, just as the shader does. A ridge's
  // silhouette comes from one recorded spectrum and occludes the older rows.
  Canvas {
    anchors.fill: parent
    anchors.topMargin: -root.skyPad
    visible: root.software && root.visible
    property real progress: root.progress
    property var rows: root.contours
    property var pigments: root.tones
    property var highlights: root.crestTones
    onHighlightsChanged: if (visible) requestPaint()
    onProgressChanged: if (visible) requestPaint()
    onRowsChanged: if (visible) requestPaint()
    onPigmentsChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!pigments.length) return
      const horizon = root.skyPad + root.horizonY
      const floorHeight = root.height - root.horizonY
      const activity = root.running ? 1 : 0.32
      ctx.lineJoin = "round"

      function brush(left, span, colors) {
        const g = ctx.createLinearGradient(left, 0, left + span, 0)
        const first = colors[0], last = colors[colors.length - 1]
        g.addColorStop(0, Qt.rgba(first.r, first.g, first.b, 0))
        for (let i = 0; i < colors.length; ++i) {
          const u = (i + 0.5) / colors.length, c = colors[i]
          g.addColorStop(u, Qt.rgba(c.r, c.g, c.b, Math.min(1, u * 9.0, (1 - u) * 9.0)))
        }
        g.addColorStop(1, Qt.rgba(last.r, last.g, last.b, 0))
        return g
      }
      const crownLeft = (width - root.crownWidth) / 2
      const fieldBrush = brush(0, width, pigments)
      ctx.fillStyle = brush(crownLeft, root.crownWidth, pigments)
      ctx.globalAlpha = activity * (0.54 + root.bass * 0.30)
      ctx.fillRect(crownLeft, horizon, root.crownWidth, 1.4)
      ctx.strokeStyle = fieldBrush
      ctx.globalAlpha = activity * 0.21
      ctx.lineWidth = 1
      ctx.beginPath()
      for (let i = 0; i < 8; ++i) {
        const x = (i + 0.5) / 8 - 0.5
        ctx.moveTo(width * (0.5 + x * 0.38), horizon)
        ctx.lineTo(width * (0.5 + x), height)
      }
      for (let i = 0; i < 8; ++i) {
        const d = Math.pow((i + progress + 0.5) / 8, 2), spread = 0.38 + 0.62 * d
        const y = horizon + d * floorHeight
        ctx.moveTo(width * (1 - spread) / 2, y)
        ctx.lineTo(width * (1 + spread) / 2, y)
      }
      ctx.stroke()

      const crestPigments = highlights
      for (let row = 0; row < rows.length; ++row) {
        const slice = rows[row]
        if (!slice) continue
        const d = (row + progress) / root.depth
        const fade = Math.max(0, Math.min(1, d / 0.12, (1 - d) / 0.14))
        if (!fade) continue
        const base = horizon + floorHeight * (0.055 + 0.85 * Math.pow(d, 1.35))
        const span = width * (0.42 + 0.54 * d), left = (width - span) / 2
        const elevations = []
        const steps = Math.max(45, Math.min(150, Math.ceil(span / 5)))
        for (let j = 0; j <= steps; ++j) {
          const u = j / steps
          const pos = Math.min(14.9999, Math.max(0, 15 * (u - 0.055) / 0.89))
          const i = Math.floor(pos), t = pos - i
          const edge = Math.min(1, Math.min(u, 1 - u) / 0.115)
          const skirt = 0.78 + 0.22 * edge * edge * (3 - 2 * edge)
          const prev = slice[Math.max(0, i - 1)], leftBand = slice[i]
          const rightBand = slice[i + 1], next = slice[Math.min(15, i + 2)]
          const a = 0.5 * (-prev + 3 * leftBand - 3 * rightBand + next)
          const b = 0.5 * (2 * prev - 5 * leftBand + 4 * rightBand - next)
          const level = Math.min(1, Math.max(0, ((a * t + b) * t + 0.5 * (rightBand - prev)) * t + leftBand))
          elevations.push(floorHeight * (0.014 + skirt * level * (0.38 + 0.34 * d)))
        }
        function trace(depth) {
          ctx.beginPath()
          ctx.moveTo(left, base - elevations[0] * (1 - depth))
          for (let j = 1; j <= steps; ++j)
            ctx.lineTo(left + span * j / steps, base - elevations[j] * (1 - depth))
        }
        trace(0)
        ctx.lineTo(left + span, base)
        ctx.lineTo(left, base)
        ctx.closePath()
        const pigment = brush(left, span, pigments)
        ctx.fillStyle = pigment
        ctx.strokeStyle = brush(left, span, crestPigments)
        ctx.globalCompositeOperation = "destination-out"
        ctx.globalAlpha = fade * 0.45
        ctx.fill()
        ctx.globalCompositeOperation = "source-over"
        ctx.globalAlpha = fade * activity * (0.53 + 0.15 * d)
        ctx.fill()

        // Shade the already-colored face once. This avoids the visible color
        // steps caused by piling up many faint gradients on an 8-bit canvas.
        ctx.save()
        ctx.clip()
        ctx.globalCompositeOperation = "destination-out"
        const pitch = span / steps
        // Two contour segments share a face gradient. The measured crest
        // keeps its full resolution while the broad shading changes slowly.
        for (let j = 0; j < steps; j += 2) {
          const end = Math.min(steps, j + 2)
          const x = left + j * pitch, y = base - elevations[j]
          const slope = (elevations[j] - elevations[end]) / ((end - j) * pitch)
          const vertical = (elevations[j] + elevations[end]) * 0.5 / (1 + slope * slope)
          const shade = ctx.createLinearGradient(x, y, x - slope * vertical, y + vertical)
          shade.addColorStop(0, "rgba(0,0,0,0)")
          shade.addColorStop(0.38, "rgba(0,0,0,0.42)")
          shade.addColorStop(1, "rgba(0,0,0,0.97)")
          ctx.fillStyle = shade
          const u = (j + end) * 0.5 / steps
          ctx.globalAlpha = fade * 0.72 * Math.min(1, u * 14, (1 - u) * 14)
          const start = Math.floor(x)
          ctx.fillRect(start, 0, Math.floor(left + end * pitch) - start, base + 1)
        }
        ctx.restore()
        trace(0)
        ctx.globalAlpha = fade * activity * 0.24
        ctx.lineWidth = 3.6
        ctx.stroke()
        ctx.globalAlpha = fade * activity * 0.94
        ctx.lineWidth = 1.05
        ctx.stroke()
      }
    }
  }
}
