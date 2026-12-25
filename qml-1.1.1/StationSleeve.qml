import QtQuick

// A small, local print for a station without art. Keep the same horizon and
// colorway through filtering and reordering. No animation or network request.
Canvas {
  id: sleeve
  required property string stationKey
  required property real cornerRadius
  onStationKeyChanged: requestPaint()
  onCornerRadiusChanged: requestPaint()

  onPaint: {
    if (width <= 0 || height <= 0) return
    const ctx = getContext("2d")
    ctx.reset()
    let seed = 2166136261
    for (let i = 0; i < stationKey.length; ++i)
      seed = Math.imul(seed ^ stationKey.charCodeAt(i), 16777619)
    function random() {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
      return seed / 4294967296
    }
    const inks = [
      ["#202044", "#e26c75", "#ffdf9d", "#452552", "#161836"],
      ["#14324c", "#40c8bc", "#fff1b8", "#195772", "#0d203f"],
      ["#29225c", "#aa87e9", "#ffe2ed", "#53418e", "#181635"],
      ["#393157", "#fa9958", "#ffedb9", "#874453", "#291e3b"],
      ["#122855", "#639fe8", "#c5fbf4", "#364990", "#131c3d"],
      ["#143341", "#a4cb89", "#fff3c6", "#2f6c65", "#112739"]
    ]
    const ink = inks[(seed >>> 0) % inks.length]
    const size = Math.min(width, height)
    ctx.beginPath()
    const r = Math.min(cornerRadius, size / 2)
    ctx.roundedRect(0, 0, width, height, r, r)
    ctx.clip()
    const sky = ctx.createLinearGradient(0, 0, 0, height * .74)
    sky.addColorStop(0, ink[0])
    sky.addColorStop(.73, ink[1])
    sky.addColorStop(1, ink[2])
    ctx.fillStyle = sky
    ctx.fillRect(0, 0, width, height)
    ctx.fillStyle = "#d9ffffff"
    for (let i = 0; i < 23; ++i) {
      const dot = size * (.003 + random() * .007)
      ctx.fillRect(width * random(), height * random() * .44, dot, dot)
    }
    ctx.fillStyle = ink[2]
    ctx.beginPath()
    ctx.arc(width * (.20 + random() * .12), height * (.24 + random() * .12),
            size * (.09 + random() * .09), 0, Math.PI * 2)
    ctx.fill()

    // The varying ridge profiles are drawn once per size. Include a fine
    // highlight at each crest so the layers also read at thumbnail size.
    for (let layer = 0; layer < 5; ++layer) {
      const phase = random() * Math.PI * 2
      const pitch = 4 + random() * 4
      ctx.beginPath()
      ctx.moveTo(0, height)
      for (let n = 0; n <= 64; ++n) {
        const t = n / 64
        const wave = .096 * Math.sin(pitch * t + phase)
                   + .038 * Math.sin(14 * t - phase) + .012 * Math.cos(29 * t + phase)
        ctx.lineTo(width * t, height * (.52 + layer * .092 + wave))
      }
      ctx.lineTo(width, height)
      const shade = ctx.createLinearGradient(0, height * (.39 + layer * .09), 0, height)
      shade.addColorStop(0, layer === 4 ? ink[4] : ink[3])
      shade.addColorStop(1, ink[4])
      ctx.fillStyle = shade
      ctx.fill()
      ctx.lineWidth = Math.max(.8, size / 145)
      ctx.strokeStyle = "#49ffffff"
      ctx.stroke()
    }
  }
}
