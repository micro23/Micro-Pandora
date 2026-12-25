import QtQuick

// Tiny, static drawings for the chooser. Never spin up a second visualizer.
Canvas {
  id: mark
  required property string effect
  required property color ink
  required property color highlight
  onInkChanged: requestPaint()
  onHighlightChanged: requestPaint()
  onEffectChanged: requestPaint()

  onPaint: {
    const c = getContext("2d")
    c.reset()
    c.scale(width / 38, height / 24)
    c.lineCap = "round"
    c.lineJoin = "round"
    c.lineWidth = 1.6
    c.strokeStyle = ink
    c.fillStyle = ink
    function line(x, y, u, v) {
      c.beginPath()
      c.moveTo(x, y)
      c.lineTo(u, v)
      c.stroke()
    }
    function dot(x, y, r) {
      c.beginPath()
      c.arc(x, y, r, 0, Math.PI * 2)
      c.fill()
    }
    switch (effect) {
      case "Spectrum":
        c.lineWidth = 3
        for (let i = 0; i < 7; ++i) {
          c.strokeStyle = i % 3 === 1 ? highlight : ink
          line(4 + 5*i, 20, 4 + 5*i, [14, 7, 11, 4, 9, 13, 10][i])
        }
        break
      case "Orbit":
        c.translate(19, 12)
        c.rotate(-.32)
        dot(0, 0, 8)
        c.strokeStyle = highlight
        c.beginPath()
        c.ellipse(-17, -3, 34, 6)
        c.stroke()
        break
      case "Starling":
        for (const point of [[4, 14], [10, 8], [15, 16], [21, 10], [28, 5], [29, 16]]) {
          const x = point[0], y = point[1]
          c.beginPath()
          c.moveTo(x-3, y)
          c.lineTo(x, y+2)
          c.lineTo(x+3, y-1)
          c.stroke()
        }
        break
      case "Prism":
        line(2, 12, 13, 12)
        for (let i = 0; i < 5; ++i) {
          c.strokeStyle = ["#ab8bff","#559fea","#38beac","#eda84c","#ec6a70"][i]
          line(20, 12, 36, 5 + i*3.5)
        }
        c.strokeStyle = ink
        c.beginPath()
        c.moveTo(9, 20)
        c.lineTo(17, 4)
        c.lineTo(25, 20)
        c.closePath()
        c.stroke()
        break
      default:
        for (let i = 0; i < 3; ++i) {
          c.strokeStyle = i === 1 ? highlight : ink
          c.beginPath()
          for (let x = 1; x <= 37; ++x) {
            const t = x / 38
            const wave = Math.sin(Math.PI*t) * Math.sin(t*10 + (effect === "Nebula" ? i : 0))
            const y = effect === "Echo" ? 10 + i*5 - Math.abs(wave)*7
              : effect === "Mirror" ? 12 + (i-1)*wave*10 : 12 + wave*9
            if (x === 1) c.moveTo(x, y)
            else c.lineTo(x, y)
          }
          c.stroke()
        }
        if (effect === "Nebula") { dot(8, 4, 1); dot(32, 19, 1.3) }
    }
  }
}
