pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons

Item {
  id: root
  objectName: "nebulaVisualizer"

  required property var tones
  required property bool playing
  required property real centerHeight
  required property real protectedCenterX
  required property real protectedWidth
  required property real targetCenterX
  required property real phase
  required property real flash
  required property real bass
  required property real mid
  required property real high
  required property real midAccent
  required property real highAccent
  required property vector4d lowerBands
  required property vector4d upperBands
  property real lyricPulse: 0
  property real lyricPresence: 0
  property real vocal: 0

  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software

  function toneAt(index) {
    return tones.length ? tones[index % tones.length] : Commons.Color.accent
  }

  ShaderEffect {
    objectName: "nebulaShader"
    anchors.fill: parent
    visible: !root.software && width > 0 && height > 0
    // The cloud is diffuse. Bound noise evaluation cost on large or high-DPI stages.
    readonly property real noiseScale: Math.min(Screen.devicePixelRatio, 1280 / Math.max(1, width), 800 / Math.max(1, height))
    layer.enabled: visible && noiseScale < Screen.devicePixelRatio
    layer.textureSize: Qt.size(Math.max(1, Math.round(width * noiseScale)), Math.max(1, Math.round(height * noiseScale)))
    layer.smooth: true
    readonly property vector2d fieldSize: Qt.vector2d(width, height)
    readonly property vector4d geom: Qt.vector4d(root.protectedCenterX, root.protectedWidth,
      root.centerHeight, root.targetCenterX)
    readonly property vector4d motion: Qt.vector4d(root.phase, root.flash, root.bass, root.playing ? 1 : 0)
    readonly property vector4d audio: Qt.vector4d(root.mid, root.high, root.midAccent, root.highAccent)
    readonly property vector4d lyric: Qt.vector4d(root.lyricPulse, root.lyricPresence, root.vocal, 0)
    readonly property vector4d lowerBands: root.lowerBands
    readonly property vector4d upperBands: root.upperBands
    readonly property color tone0: root.toneAt(0)
    readonly property color tone1: root.toneAt(1)
    readonly property color tone2: root.toneAt(2)
    readonly property color tone3: root.toneAt(3)
    readonly property color tone4: root.toneAt(4)
    fragmentShader: "nebula.frag.qsb"
  }

  // Software fallback: soft radial aurora glows
  Canvas {
    visible: root.software && root.visible && width > 0 && height > 0
    anchors.fill: parent
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    property vector3d drive: Qt.vector3d(root.bass, root.mid, root.high)
    onDriveChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx || width <= 0 || height <= 0) return
      ctx.clearRect(0, 0, width, height)
      var energies = [root.bass, root.mid, root.high]
      for (var i = 0; i < 3; i++) {
        var cx = root.targetCenterX + (i - 1) * width * 0.22
        var cy = height - root.centerHeight * (0.45 + i * 0.16)
        cy -= root.centerHeight * energies[i] * 0.13
        var r = Math.max(40, width * (0.20 + energies[i] * 0.075))
        var grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, r)
        var strength = root.playing ? (0.14 + energies[i] * 0.34) : 0.07
        grad.addColorStop(0, Commons.Util.alpha(root.toneAt(i * 2), strength))
        grad.addColorStop(0.5, Commons.Util.alpha(root.toneAt(i * 2), strength * 0.38))
        grad.addColorStop(1, Commons.Util.alpha(root.toneAt(i * 2), 0))
        ctx.fillStyle = grad
        ctx.fillRect(0, 0, width, height)
      }
    }
  }
}
