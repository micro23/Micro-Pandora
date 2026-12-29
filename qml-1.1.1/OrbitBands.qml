pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  required property var paletteTexture
  property var firePaletteTexture: paletteTexture
  required property AudioEnvelope envelope
  required property var levels
  required property var litTones
  required property var tones
  property bool moving: false
  property bool selfClocked: true
  property bool appleSurface: Qt.platform.os === "osx" || Qt.platform.os === "ios"
  property real nativeTick: 0
  property real previousNativeTick: -1
  property bool calmAudio: false
  // Keep the silhouette and ring separation visible in compact windows.
  readonly property real compactness: Math.max(0, Math.min(1, (220 - height) / 120))
  readonly property real riseScale: calmAudio ? .23
    : (appleSurface ? (fullscreen ? .78 : .62) : .76) * (1 - .16 * compactness)
  property bool fullscreen: false
  property real originX: width / 2
  // Some RHI drivers can paint the globe's simple quad while rejecting
  // the custom bar mesh or a texture. Treat Orbit as a single scene: never
  // leave a lone planet when one of its passes cannot be drawn.
  readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    || rear.status === ShaderEffect.Error || front.status === ShaderEffect.Error
    || globe.status === ShaderEffect.Error || (appleSurface && sphere.status === ShaderEffect.Error)
    || (appleSurface ? firePaletteTexture : paletteTexture)?.status === Image.Error
    || cloudAtlas.status === Image.Error
  readonly property real ringWidth: {
    const pad = appleSurface && fullscreen ? 13 : 9
    return Math.max(0, Math.min(originX - pad, width - originX - pad,
      height * (appleSurface ? (fullscreen ? 1.27 : 1.82) : 1.6)))
  }
  readonly property real ringHeight: Math.min(ringWidth * (.60 + .035 * compactness), height * (appleSurface ? (fullscreen ? .465 : .57) : .49))
  readonly property real planetRadius: Math.min(ringWidth * (appleSurface ? (fullscreen ? .487 : .503) : .49),
    height * (appleSurface ? (fullscreen ? .455 : .402) : .438))
  readonly property real centerY: Math.min(height - planetRadius - 3,
    height * .53 + (fullscreen ? Math.min(16, height * .047) : 0))
  readonly property real tilt: Math.min(.261, .17 + ringWidth / 2600) * Math.cos(2 * Math.PI * seconds / 27)
  readonly property real beat: moving ? Math.min(1, .60 * envelope.flash + .61 * envelope.pulseStrength * (1 - envelope.pulseAge)) : 0
  readonly property bool drawable: visible && ringWidth > 12 && planetRadius > 6
  // The planet rolls like a ball around its own tilted axis. Keep a common
  // clock for the 36 s and 54 s rings, 27 s tilt, and 72/48 s planet, so none
  // of their phases jump at another part’s wrap. The ring pace is unchanged.
  property real elapsedOrbitSeconds: 0
  readonly property real seconds: elapsedOrbitSeconds % 108
  readonly property real outerRingTurns: (elapsedOrbitSeconds / 36) % 1
  readonly property real globePeriod: appleSurface ? 72 : 48
  readonly property real globeTurns: (elapsedOrbitSeconds / globePeriod) % 1
  readonly property real globeAngle: 2 * Math.PI * globeTurns
  readonly property vector2d globeSpin: Qt.vector2d(Math.cos(globeAngle), Math.sin(globeAngle))

  function advanceOrbit(delta) {
    if (drawable && moving && isFinite(delta) && delta > 0)
      elapsedOrbitSeconds = (elapsedOrbitSeconds + Math.min(.125, delta)) % 432
  }

  function level(i) { return moving || calmAudio ? (levels[i] || 0) : 0 }
  function band4(i) { return Qt.vector4d(level(i), level(i+1), level(i+2), level(i+3)) }

  FrameAnimation {
    running: root.drawable && root.moving && root.selfClocked && !root.appleSurface
    onTriggered: root.advanceOrbit(frameTime)
  }

  // On Apple the native Qt animation itself schedules the next frame,
  // even if the rest of the scene is still and audio capture has not arrived.
  NumberAnimation {
    id: orbitTicker
    target: root
    property: "nativeTick"
    from: 0
    to: 600
    duration: 600000
    loops: Animation.Infinite
    running: root.drawable && root.moving && root.selfClocked && root.appleSurface
    onStarted: root.previousNativeTick = -1
  }
  onNativeTickChanged: {
    const previous = previousNativeTick
    previousNativeTick = nativeTick
    if (orbitTicker.running && previous >= 0 && nativeTick > previous)
      advanceOrbit(Math.min(.064, nativeTick - previous))
  }

  Image {
    id: cloudAtlas
    visible: false
    smooth: true
    source: root.drawable && GraphicsInfo.api !== GraphicsInfo.Software ? "orbit-spin-albedo.jpg" : ""
  }

  property color orbitLight: "#999999"
  // Keep the light around the orbit in a narrow, cached strip. Shear
  // the texture with the same projection as the bar vertices at draw time.
  Loader {
    id: ringLight
    active: root.drawable && root.tones.length > 0
    readonly property real scaleFactor: root.appleSurface && !root.software ? .96 : 1
    readonly property real rx: root.ringWidth * scaleFactor
    readonly property real ry: root.ringHeight * scaleFactor
    width: 2 * rx + 28
    height: .58 * ry + 28
    x: root.originX - width / 2
    y: root.centerY - height / 2
    transform: Matrix4x4 {
      readonly property real slope: -root.tilt * root.ringHeight / Math.max(1, root.ringWidth)
      matrix: Qt.matrix4x4(1, 0, 0, 0,
                           slope, 1, 0, -slope * ringLight.width / 2,
                           0, 0, 1, 0,
                           0, 0, 0, 1)
    }
    sourceComponent: Canvas {
      readonly property color light: root.orbitLight
      onLightChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.beginPath()
        ctx.ellipse(13, 13, width - 26, height - 26)
        for (let band = 8; band > 0; --band) {
          ctx.lineWidth = band * 2 - 1
          const alpha = band === 1 ? .96 : .46 / (band * band * .40)
          ctx.strokeStyle = Qt.rgba(light.r, light.g, light.b, alpha)
          ctx.stroke()
        }
        // Fine inner and outer tracks share the cached canvas and the ring's
        // transform. No additional per-frame geometry, paint or texture upload.
        const rx = (width-26)*.5, ry = (height-26)*.5
        for (const ratio of [1.009, .929, .827, .762]) {
          ctx.beginPath()
          ctx.ellipse(width*.5-rx*ratio, height*.5-ry*ratio, 2*rx*ratio, 2*ry*ratio)
          ctx.lineWidth = ratio > 1 ? 2.0 : 1.35
          ctx.strokeStyle = ratio > 1 ? Qt.tint(light, "#55ffffff") : Qt.darker(light, 1.18)
          ctx.stroke()
        }
      }
    }
  }

  component SaturnBars: ShaderEffect {
    required property real nearPass
    readonly property color glowColor: root.orbitLight
    anchors.fill: parent
    blending: true
    // 250 bars per hemisphere. Every fourth column starts an unfused bar.
    mesh: GridMesh { resolution: root.appleSurface ? Qt.size(2999, 1) : Qt.size(999, 2) }
    readonly property vector4d geometry: Qt.vector4d(root.originX, root.centerY,
      root.ringWidth * (root.appleSurface ? .96 : 1), root.ringHeight * (root.appleSurface ? .96 : 1))
    readonly property vector4d motion: Qt.vector4d(root.seconds, root.tilt, root.riseScale, root.beat)
    readonly property vector4d b0: root.band4(0)
    readonly property vector4d b1: root.band4(4)
    readonly property vector4d b2: root.band4(8)
    readonly property vector4d b3: root.band4(12)
    readonly property vector4d b4: root.band4(16)
    readonly property vector4d b5: root.band4(20)
    readonly property vector4d b6: root.band4(24)
    readonly property vector4d b7: root.band4(28)
    readonly property vector4d b8: root.band4(32)
    readonly property vector4d b9: root.band4(36)
    readonly property vector4d b10: root.band4(40)
    readonly property vector4d b11: root.band4(44)
    readonly property vector4d b12: root.band4(48)
    readonly property vector4d b13: root.band4(52)
    property var paletteStrip: root.appleSurface ? root.firePaletteTexture : root.paletteTexture
    vertexShader: root.appleSurface ? "orbit-fire-ring.vert.qsb" : "orbit-bars.vert.qsb"
    fragmentShader: root.appleSurface ? "orbit-fire-ring.frag.qsb" : "orbit-bars.frag.qsb"
  }

  Item {
    anchors.fill: parent
    visible: root.drawable && !root.software
    SaturnBars { id: rear; objectName: "orbitShader"; nearPass: 0 }
    ShaderEffect {
      id: globe
      readonly property color glowColor: root.orbitLight
      objectName: "orbitGlobeShader"
      width: 2.44 * root.planetRadius
      height: width
      x: root.originX - width / 2
      y: root.centerY - height / 2
      readonly property vector4d uDrive: Qt.vector4d(root.envelope.phase, root.beat, 0, root.appleSurface ? 1 : 0)
      readonly property vector2d globeSpin: root.globeSpin
      readonly property real uPixel: Math.max(.004, 1.35 / root.planetRadius)
      property var uAtmosphere: cloudAtlas
      property var paletteStrip: root.appleSurface ? root.firePaletteTexture : root.paletteTexture
      fragmentShader: "orbit-globe.frag.qsb"
    }
    ShaderEffect {
      id: sphere
      readonly property color glowColor: root.orbitLight
      objectName: "orbitSphereMesh"
      visible: root.appleSurface
      anchors.fill: globe
      blending: true
      mesh: GridMesh { resolution: Qt.size(96, 48) }
      readonly property vector4d sphereGeometry: Qt.vector4d(width/2, height/2,
        root.planetRadius * (.935 + .024 * root.beat), root.beat)
      readonly property vector2d globeSpin: root.globeSpin
      property var uAtmosphere: cloudAtlas
      property var paletteStrip: root.firePaletteTexture
      vertexShader: "orbit-sphere.vert.qsb"
      fragmentShader: "orbit-sphere.frag.qsb"
    }
    SaturnBars { id: front; objectName: "orbitFrontShader"; nearPass: 1 }

    // The planet occludes the rear half of each rail. The near half goes
    // in front of it, using the same projection and tilt as the bars. Only
    // the transform animates, so the cached surface is a narrow half-ellipse.
    Canvas {
      id: nearRails
      readonly property color light: root.orbitLight
      readonly property real rx: ringLight.rx
      readonly property real ry: ringLight.ry * .29
      x: root.originX - width / 2
      y: root.centerY - 4
      width: rx * 2 + 12
      height: ry + 12
      transform: Matrix4x4 {
        readonly property real slope: -root.tilt * root.ringHeight / Math.max(1, root.ringWidth)
        matrix: Qt.matrix4x4(1, 0, 0, 0,
                            slope, 1, 0, -slope * nearRails.width / 2,
                            0, 0, 1, 0,
                            0, 0, 0, 1)
      }
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onLightChanged: requestPaint()
      onPaint: {
        const c = getContext("2d")
        c.reset()
        c.beginPath()
        c.rect(0, 4, width, height)
        c.clip()
        const beam = c.createLinearGradient(0, 0, width, 0)
        for (const u of [0, .18, .38, .58, .79, 1])
          beam.addColorStop(u, light)
        for (const u of [.12, .305, .64, .865])
          beam.addColorStop(u, Qt.tint(light, "#c0ffffff"))
        for (const r of [1, .94, .828, .766]) {
          c.beginPath()
          c.ellipse(width / 2 - rx*r, 4 - ry*r, 2*rx*r, 2*ry*r)
          c.lineWidth = r === 1 ? 4 : 2.2
          c.strokeStyle = Qt.rgba(light.r, light.g, light.b, .18)
          c.stroke()
          c.lineWidth = r === 1 ? 1.4 : .88
          c.strokeStyle = beam
          c.stroke()
        }
      }
    }
  }

  // Preserve the same count, rotation, tilt and upright rises when the
  // scene graph or the selected graphics driver cannot consume ShaderEffects.
  Canvas {
    id: disc
    objectName: "orbitCanvas"
    anchors.fill: parent
    antialiasing: true
    visible: root.drawable && root.software
    readonly property url atlasUrl: Qt.resolvedUrl("orbit-roll-atlas.jpg")
    readonly property int tileSize: 192
    readonly property int atlasColumns: 12
    readonly property int rotations: 96
    readonly property var lanes: [[68,1,.045,.21,0,53,1], [65,.94,.043,.62,136,49,.88],
                                   [61,.828,.044,.37,266,47,.82], [56,.766,.044,.77,388,43,.72]]
    onVisibleChanged: if (visible) { loadImage(atlasUrl); requestPaint() }
    Component.onCompleted: if (visible) loadImage(atlasUrl)
    onImageLoaded: requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    Connections {
      target: root
      function onElapsedOrbitSecondsChanged() { if (disc.visible) disc.requestPaint() }
      function onOrbitLightChanged() { if (disc.visible) disc.requestPaint() }
      function onTonesChanged() { if (disc.visible) disc.requestPaint() }
      function onLitTonesChanged() { if (disc.visible) disc.requestPaint() }
      function onMovingChanged() { if (disc.visible) disc.requestPaint() }
      function onCalmAudioChanged() { if (disc.visible) disc.requestPaint() }
      function onLevelsChanged() { if (disc.visible && root.calmAudio) disc.requestPaint() }
      function onOriginXChanged() { if (disc.visible) disc.requestPaint() }
      // Fullscreen can shift the center even when Canvas dimensions do not
      // change. Paused or reduced-motion scenes have no animation to repaint.
      function onCenterYChanged() { if (disc.visible) disc.requestPaint() }
      function onRingWidthChanged() { if (disc.visible) disc.requestPaint() }
      function onRingHeightChanged() { if (disc.visible) disc.requestPaint() }
      function onPlanetRadiusChanged() { if (disc.visible) disc.requestPaint() }
    }

    onPaint: {
      const ctx = getContext("2d")
      if (!ctx) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      if (!root.tones.length || !root.drawable) return
      ctx.translate(root.originX, root.centerY)
      const hw = root.ringWidth, hh = root.ringHeight, r = root.planetRadius * (.935 + .024 * root.beat)
      const tilt = root.tilt, time = root.seconds, beat = root.beat, bank = root.tones
      const edgeBank = root.litTones
      const motion = root.moving || root.calmAudio ? root.levels : []
      const mix = (a, b, t) => a + (b - a) * t
      const unit = t => Math.max(0, Math.min(1,t))
      const band = i => motion[Math.max(0,Math.min(55,i))] || 0
      const trim = (c, scale, glow) => Qt.rgba(unit(c.r*scale+glow),unit(c.g*scale+glow),unit(c.b*scale+glow),1)
      const tone = t => bank[Math.round(unit(t)*(bank.length-1))]
      function ring(near) {
        for (const lane of disc.lanes) {
          const count = lane[0], radius = lane[1], thickness = lane[2], lead = lane[3]
          const pitch = Math.PI / count, inner = lane[4] >= 266
          const travel = .5 + lead + time * (inner ? -1/54 : 1/36) * count * 2
          const whole = Math.floor(travel), fraction = travel - whole
          for (let i = 0; i < count; i++) {
            const slot = i + ((root.appleSurface ? !near : near) ? 0 : count)
            const theta = (slot + fraction) * pitch
            const id = (slot - whole + count * 144) % (count * 2)
            const bow = 1 - Math.abs(2 * id / (count * 2) - 1)
            const w = (id + 17 * lead) * .618033989, person = w - Math.floor(w)
            const frequency = Math.max(0, Math.min(55, bow*55 + (person-.5)*4))
            const j = Math.min(54, Math.floor(frequency)), note = mix(band(j),band(j+1),frequency-j)
            const detail = Math.max(0, note - .5 * (band(j-2) + band(j+3)))
            const loud = unit(1.19*note + .38*detail - .022)
            const peak = unit((loud + beat * (.035 + .22 * (1-bow)*(1-bow))) * mix(.64,1.23,person))
            const lift = hh*(.014 + root.riseScale*peak*lane[6])
            const half = pitch * (inner ? .405 : .436)
            const a = theta - half, b = theta + half
            const axis = root.appleSurface ? -1 : 1
            const ca = Math.cos(a), cb = Math.cos(b), sa = axis * .29 * Math.sin(a) - tilt * ca
            const sb = axis * .29 * Math.sin(b) - tilt * cb
            const xa = hw*radius*ca, xb = hw*radius*cb, ya = hh*radius*sa, yb = hh*radius*sb
            const position = (lane[4] + (id * lane[5] % (count * 2)) + .5) / 1000
            const dye = tone(position)
            const glint = edgeBank[Math.round(position*(edgeBank.length-1))] || dye
            ctx.globalAlpha = (near ? .84 : .70) + peak*.11
            ctx.fillStyle = trim(dye, .95+peak*.45, .065)
            ctx.beginPath()
            ctx.moveTo(xa,ya); ctx.lineTo(xb,yb); ctx.lineTo(xb,yb-lift); ctx.lineTo(xa,ya-lift); ctx.closePath(); ctx.fill()
            ctx.fillStyle = trim(glint,1.02+peak*.30,.07+peak*.06)
            ctx.beginPath()
            ctx.moveTo(xa,ya-lift); ctx.lineTo(xb,yb-lift)
            ctx.lineTo(hw*(radius-thickness)*cb,hh*(radius-thickness)*sb-lift)
            ctx.lineTo(hw*(radius-thickness)*ca,hh*(radius-thickness)*sa-lift)
            ctx.closePath(); ctx.fill()
          }
        }
      }
      ring(false)
      ctx.globalAlpha = 1
      const ink = root.orbitLight
      const halo = ctx.createRadialGradient(0, 0, r*.935, 0, 0, r*1.14)
      halo.addColorStop(0, Qt.rgba(ink.r,ink.g,ink.b,.77))
      halo.addColorStop(.45, Qt.rgba(ink.r,ink.g,ink.b,.22))
      halo.addColorStop(1, "transparent")
      ctx.fillStyle = halo
      ctx.fillRect(-r*1.14,-r*1.14,2.28*r,2.28*r)
      ctx.save()
      ctx.beginPath(); ctx.arc(0,0,r,0,Math.PI*2); ctx.clip()
      const gas = ctx.createRadialGradient(-r*.58,-r*.63,r*.03,0,0,r)
      gas.addColorStop(0,trim(tone(.49),1.24,.14))
      gas.addColorStop(.56,trim(tone(.39),1.01,.075))
      gas.addColorStop(1,trim(tone(.29),.27,.015))
      ctx.fillStyle = gas
      ctx.fillRect(-r,-r,2*r,2*r)
      if (isImageLoaded(atlasUrl)) {
        // Preprojected local-X rotation from the identical 3D atlas. Blend
        // adjacent samples rather than projecting a scrolling flat texture.
        ctx.globalCompositeOperation = "overlay"
        const angle = root.globeTurns * disc.rotations
        const nearest = Math.floor(angle)
        const second = (nearest + 1) % disc.rotations
        const position = angle - nearest
        const tile = disc.tileSize
        const columns = disc.atlasColumns
        ctx.globalAlpha = (root.appleSurface ? .84 : .65) * (1 - position)
        ctx.drawImage(atlasUrl, (nearest % columns) * tile, Math.floor(nearest / columns) * tile,
                      tile, tile, -r, -r, 2*r, 2*r)
        if (position > .001) {
          ctx.globalAlpha = (root.appleSurface ? .84 : .65) * position
          ctx.drawImage(atlasUrl, (second % columns) * tile, Math.floor(second / columns) * tile,
                        tile, tile, -r, -r, 2*r, 2*r)
        }
        ctx.globalCompositeOperation = "source-over"
      }
      ctx.globalAlpha = 1
      const night = ctx.createLinearGradient(-r*.82,-r*.9,r*.86,r*.79)
      night.addColorStop(0,Qt.rgba(ink.r,ink.g,ink.b,.37))
      night.addColorStop(.47,Qt.rgba(0,0,0,.08))
      night.addColorStop(.72,Qt.rgba(0,0,0,.65))
      night.addColorStop(1,Qt.rgba(0,0,0,.94))
      ctx.fillStyle = night
      ctx.fillRect(-r,-r,2*r,2*r)
      ctx.restore()
      ctx.beginPath()
      ctx.arc(0,0,r,0,Math.PI*2)
      ctx.strokeStyle = Qt.rgba(ink.r,ink.g,ink.b,.59)
      ctx.lineWidth = Math.max(1,r*.008)
      ctx.stroke()
      ring(true)
      ctx.globalAlpha = 1
    }
  }
}
