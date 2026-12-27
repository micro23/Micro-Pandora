import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: root
  property var testedPanel
  property var testedService
  property var testedBackdrop

  TestEvent { id: input }
  TestResult { id: events }
  function click(item) {
    check(item && item.visible && item.enabled && item.width > 0 && item.height > 0,
          "Missing or inactive control " + item)
    check(input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0),
          "Pointer event failed for " + item)
  }

  function key(code, modifiers = Qt.NoModifier) {
    check(input.keyClick(code, modifiers, 0), "Key event failed for " + code)
  }

  function component(name) {
    var url = "file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/" + name + ".qml"
    var result = Qt.createComponent(url)
    check(result.status === Component.Ready, name + ": " + result.errorString())
    return result
  }

  function check(result, message) {
    if (!result) throw new Error(message)
  }

  function findVisualChild(item, name) {
    if (item.objectName === name) return item
    for (var child of item.children) {
      var match = findVisualChild(child, name)
      if (match) return match
    }
    return null
  }

  Component.onCompleted: root.testedService = root.component("Service").createObject(null, { manifest: {version: "1.0.0"} })

  Timer {
    interval: 80
    repeat: true
    running: true
    onTriggered: {
      const backend = root.testedService && root.testedService.nativeBackend
      if (!backend || !backend.ready || backend.restoring) return
      stop()
      try {
        root.check(root.testedService.visualizerMode === 8 && root.testedService.lyricsOn,
                   "fresh Omarchy settings select Random and enable lyrics")
        var visualizer = root.component("Visualizer").createObject(null, {
          width: 1600, height: 760, centerHeight: 250, protectedWidth: 700, active: false
        })
        root.check(visualizer.modeName === "Spectrum", "initial visualizer")
        for (var name of ["Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism", "Random", "Off", "Spectrum"]) {
          visualizer.nextMode()
          root.check(visualizer.modeName === name, "visualizer cycles to " + name)
        }
        const orbitEnvelope = root.component("AudioEnvelope").createObject(null, {})
        const orbitClock = root.component("OrbitBands").createObject(null, {
          width: 720, height: 400, moving: true, envelope: orbitEnvelope, levels: [],
          tones: [], litTones: [], paletteTexture: null
        })
        for (let frame=0;frame<450;frame++) orbitClock.advanceOrbit(.04)
        root.check(Math.abs(orbitClock.seconds - 18) < 1e-6
                   && Math.abs(orbitClock.outerRingTurns - .5) < 1e-6
                   && Math.abs(orbitClock.globeTurns - .375) < 1e-6,
                   "The globe rolls perceptibly without changing outer-ring speed")
        orbitClock.elapsedOrbitSeconds = 12
        root.check(Math.abs(orbitClock.globeSpin.x) < 1e-6
                   && Math.abs(orbitClock.globeSpin.y - 1) < 1e-6,
                   "A quarter turn sends (0,1) to the actual globe transform")
        orbitClock.elapsedOrbitSeconds = 108
        root.check(orbitClock.seconds === 0 && orbitClock.globeTurns === .25,
                   "Globe preserves its phase across the ring clock wrap")
        orbitClock.elapsedOrbitSeconds = 431.75
        orbitClock.advanceOrbit(.125)
        orbitClock.advanceOrbit(.125)
        root.check(orbitClock.seconds === 0 && orbitClock.globeTurns === 0, "Seamless common clock wrap")
        orbitClock.advanceOrbit(.6)
        root.check(orbitClock.elapsedOrbitSeconds === .125, "A delayed frame moves instead of freezing or leaping")
        orbitClock.moving = false
        orbitClock.advanceOrbit(.125)
        root.check(orbitClock.elapsedOrbitSeconds === .125, "Reduced motion or pause freezes both angles")
        orbitClock.destroy()
        orbitEnvelope.destroy()
        root.check(visualizer.heightLimit(12, 24) === 760, "room for high peaks at the edge")
        root.check(visualizer.heightLimit(800, 24) === 250, "protect the artwork at the center")
        visualizer.parseFrame("72;".repeat(55) + "100;")
        root.check(visualizer.levels[0] < 0.9 && visualizer.levels[55] === 1,
                   "loud bands retain headroom")
        root.check(visualizer.displayLevels === visualizer.levels,
                   "a hidden visualizer applies new levels without animation")
        visualizer.displayLevels = visualizer.blankLevels()
        visualizer.peakLevels = visualizer.blankLevels()
        visualizer.settleLevels(0.016)
        var risingBand = visualizer.displayLevels[55]
        root.check(risingBand > 0.12 && risingBand < 0.25 && visualizer.peakLevels[55] > risingBand && visualizer.peakLevels[55] < 1,
                   "band attack eases upward with a separate peak marker")
        visualizer.parseFrame("0;".repeat(56))
        visualizer.heldLevels = []
        visualizer.displayLevels = Array(56).fill(risingBand)
        visualizer.peakLevels = Array(56).fill(1)
        visualizer.settleLevels(0.016)
        root.check(visualizer.displayLevels[55] < risingBand
                   && visualizer.peakLevels[55] > visualizer.displayLevels[55],
                   "peak marker falls more slowly than the band")
        for (var frame = 0; frame < 40; frame++) visualizer.settleLevels(0.05)
        root.check(!visualizer.settling && visualizer.displayLevels[55] === 0
                   && visualizer.peakLevels[55] === 0,
                   "a quiet spectrum settles and stops requesting frames")
        var quietLevels = visualizer.levels
        visualizer.parseFrame("0;".repeat(56))
        root.check(quietLevels === visualizer.levels, "repeated silence leaves the spectrum settled")
        visualizer.swatches = Array.from({length: 16}, (_, i) => ({
          color: "#" + (0x203040 + i * 0x050301).toString(16), weight: i === 0 ? 200 : 1
        }))
        root.check(new Set(visualizer.colorStops.map(s => String(s.color))).size === 16,
                   "The shared gradient retains every anchor on a strongly dominant cover")
        root.check(!root.findVisualChild(visualizer, "prismVisualizer"), "Inactive controller must not load the renderer")
        visualizer.active = true
        const prism = root.findVisualChild(visualizer, "prismVisualizer")
        root.check(prism.colors.length === 8 && prism.colors[0] === "#ff6253" && prism.colors[7] === "#c193f1",
                   "Prism retains its independent rainbow")
        visualizer.swatches = [{color: "#fcf9f2", weight: 90}, {color: "#393749", weight: 10}]
        visualizer.backdropColor = "#bcb6ad"
        root.check(Qt.colorEqual(visualizer.coverLight, "#393749"),
                   "A light cover uses its own dark highlight on a pale backdrop")
        visualizer.backdropColor = "#111111"
        root.check(Qt.colorEqual(visualizer.coverLight, "#fcf9f2"),
                   "The same cover uses its light highlight on a dark backdrop")
        const fixtureSwatches = [{color: "#ff0000", weight: 10}, {color: "#00ff00", weight: 60},
                                {color: "#0000ff", weight: 30}]
        visualizer.swatches = fixtureSwatches
        visualizer.playing = true
        visualizer.barCount = 100
        const tones = visualizer.linearTones
        const dominant = c => c.g > c.b && c.g > c.r ? "G" : c.b > c.r ? "B" : "R"
        const wing = "G".repeat(30) + "B".repeat(15) + "R".repeat(5)
        root.check(tones.map(dominant).join("") === wing + wing.split("").reverse().join(""),
                   "A 60/30/10 cover puts 30/15/5 percent on each side, from the edge inward")
        root.check(tones.every((c, i) => Qt.colorEqual(c, tones[99 - i]))
                   && visualizer.litTones.every((c, i, a) => Qt.colorEqual(c, a[99 - i])),
                   "Both the base colors and their contrasting edges mirror at every sample")
        root.check(new Set(tones.map(String)).size > 10, "Color boundaries blend smoothly")
        visualizer.swatches = [{color: "#db333e", weight: 32}, {color: "#2458c2", weight: 27},
                               {color: "#bbe442", weight: 4}, {color: "#ab2736", weight: 17},
                               {color: "#346cce", weight: 18}, {color: "#f2cb35", weight: 2}]
        const ranked = [...new Set(visualizer.colorStops.map(s => String(s.color)))]
        root.check(ranked.join(",") === "#db333e,#2458c2,#346cce,#ab2736,#bbe442,#f2cb35",
                   "An individual shade's prevalence takes priority over its hue family")
        visualizer.swatches = [{color: "#116633", weight: 997}, {color: "#ee9922", weight: 2},
                               {color: "#cc55dd", weight: 1}]
        for (const count of [1, 31, 32, 56]) {
          visualizer.barCount = count
          const samples = visualizer.linearTones
          root.check(samples.length === count && Qt.colorEqual(samples[Math.floor(count / 2)], count % 2 ? "#cc55dd" : "#116633")
                     && samples.every((c, i) => Qt.colorEqual(c, samples[count - 1 - i])),
                     "Sub-bar accents occupy their true mirrored position with " + count + " samples")
        }
        visualizer.swatches = [{color: "#10204c", weight: 90}, {color: "#4389ee", weight: 5},
                               {color: "#ffc953", weight: 5}]
        visualizer.backdropColor = "#111111"
        const navy = visualizer.colorStops.find(s => String(s.color) === "#10204c")
        root.check(navy.ink.b > navy.ink.r && navy.ink.b > 0.65,
                   "A dark blue bar borrows its visible edge from a lighter blue on the same cover")
        visualizer.swatches = [{color: "#000000", weight: 95}, {color: "#3db659", weight: 4},
                               {color: "#ffffff", weight: 1}]
        visualizer.backdropColor = "#000000"
        const dark = visualizer.colorStops.find(s => String(s.color) === "#000000")
        root.check(String(dark.ink) === "#ffffff" && String(visualizer.litTones[0]) === "#ffffff",
                   "Black bars keep their base and use a neutral outline from the artwork")
        visualizer.swatches = [{color: "#000000", weight: 1}]
        const blackEdge = visualizer.materialStops[0].edge
        root.check(String(visualizer.colorStops[0].color) === "#000000" && blackEdge.r > 0.2
                   && blackEdge.r === blackEdge.g && blackEdge.g === blackEdge.b,
                   "A black-only cover retains black pigment with a visible neutral edge")
        const charcoalCover = [{color: "#101010", weight: 68}, {color: "#343434", weight: 23},
                               {color: "#ab1376", weight: 4}, {color: "#d44f24", weight: 3},
                               {color: "#777777", weight: 2}]
        visualizer.swatches = charcoalCover
        visualizer.barCount = 100
        for (const role of [visualizer.linearTones, visualizer.litTones, visualizer.canvasEdges, visualizer.canvasGlints]) {
          root.check(role.slice(0, Math.floor(role.length * 0.44)).every(c => c.r === c.g && c.g === c.b),
                     "Charcoal retains neutral pigment, edges and highlights across the outer bars")
        }
        visualizer.swatches = [{color: "#000000", weight: 95}, {color: "#3db659", weight: 4},
                               {color: "#ffffff", weight: 1}]
        visualizer.backdropColor = "#ffffff"
        root.check(String(visualizer.colorStops[0].ink) === "#000000",
                   "Black bars retain black edges on a light stage")
        visualizer.barCount = 56
        // Orbit and Nebula share the pitch envelope. A note should be
        // visible on the first frame and reach half strength in about 60 ms,
        // independent of whether the display presents at 60 or 120 Hz.
        for (const halo of [2, 6]) {
          visualizer.selectMode(halo)
          visualizer.levels = Array(56).fill(1)
          visualizer.displayLevels = visualizer.blankLevels()
          visualizer.heldLevels = []
          visualizer.settleLevels(1 / 60)
          const attack = visualizer.displayLevels[0]
          root.check(attack > 0.16 && attack < 0.19, visualizer.modeName + " eases into a sudden note")
          for (let i = 1; i < 4; ++i) visualizer.settleLevels(1 / 60)
          const rise = visualizer.displayLevels[0]
          root.check(rise > 0.51 && rise < 0.56, visualizer.modeName + " responds within four frames")
          visualizer.displayLevels = visualizer.blankLevels()
          visualizer.heldLevels = []
          for (let i = 0; i < 8; ++i) visualizer.settleLevels(1 / 120)
          root.check(Math.abs(visualizer.displayLevels[0] - rise) < 0.001,
                     visualizer.modeName + " reaches the same strength at 120 Hz")
          visualizer.levels = visualizer.blankLevels()
          visualizer.heldLevels = []
          visualizer.displayLevels = Array(56).fill(rise)
          for (let i = 0; i < 12; ++i) visualizer.settleLevels(1 / 60)
          const tail = visualizer.displayLevels[0] / rise
          root.check(tail > 0.46 && tail < 0.51, visualizer.modeName + " releases more slowly than it rises")
        }
        visualizer.selectMode(7)
        const prismAudio = prism.envelope
        const lowRay = root.findVisualChild(prism, "prismRay0")
        const highRay = root.findVisualChild(prism, "prismRay7")
        const lowNote = Array(7).fill(0.9).concat(Array(49).fill(0))
        const highNote = Array(49).fill(0).concat(Array(7).fill(0.9))
        prismAudio.active = true
        prismAudio.present(Array(56).fill(0), 1/60, true)
        function verifyPrismJoints() {
          const white = root.findVisualChild(prism, "prismWhiteCore")
          root.check(white.start.x < white.end.x && Math.abs(white.end.x - prism.width / 2) < 0.01,
                     "the white beam reaches the center of the front face")
          for (let i = 0; i < 8; ++i) {
            const inner = root.findVisualChild(prism, "prismInside" + i)
            const outer = root.findVisualChild(prism, "prismOutside" + i)
            root.check(inner.start.x === white.end.x && inner.start.y === white.end.y
                       && inner.end.x === outer.start.x && inner.end.y === outer.start.y,
                       "ray " + i + " starts at the split and stays connected through the exit face")
          }
        }
        verifyPrismJoints()
        const quietReach = lowRay.reach
        const quietMouth = lowRay.mouth
        prismAudio.present(lowNote, 1/60, true)
        root.check(lowRay.reach > quietReach + 0.65 && highRay.reach === quietReach
                   && lowRay.mouth > quietMouth && lowRay.bassSpread > lowRay.trebleSpread,
                   "A bass note opens the warm fan and extends the red ray independently")
        prismAudio.present(highNote, 1/60, true)
        root.check(highRay.reach > quietReach + 0.65 && lowRay.reach === quietReach
                   && highRay.trebleSpread > highRay.bassSpread,
                   "A treble note opens the cool fan and extends the violet ray independently")
        const soloSpan = lowRay.tip.y - highRay.tip.y
        prismAudio.present(Array(56).fill(0.91), 1/60, true)
        verifyPrismJoints()
        const chordLow = lowRay.tip.y, chordHigh = highRay.tip.y
        root.check(prism.fanOpening > 0.95 && chordLow - chordHigh > soloSpan
                   && chordHigh >= -prism.fanClearance && chordLow <= prism.height + prism.fanClearance,
                   "a loud chord spreads the whole rainbow within the stage")
        prismAudio.present(Array(56).fill(0.18), 1/60, true)
        root.check(lowRay.tip.y < chordLow && highRay.tip.y > chordHigh && prism.fanOpening < 0.05,
                   "both warm and cool ends of the rainbow retract in a quiet passage")
        prism.motionEnabled = true
        const rawBassFrame = Array(7).fill(90).concat(Array(49).fill(0)).join(";")
        visualizer.parseFrame(rawBassFrame)
        root.check(lowRay.impulse > 0.8 && highRay.impulse === 0,
                   "A captured bass attack launches a pulse only in its own ray")
        lowRay.impulse = 0
        visualizer.parseFrame(rawBassFrame)
        root.check(lowRay.impulse === 0,
                   "Holding the same note does not launch another pulse")
        prism.motionEnabled = false
        root.check(lowRay.impulse === 0 && lowRay.travel === 1,
                   "Deactivating Prism clears in-flight attacks")
        visualizer.destroy()

        var env = root.component("AudioEnvelope").createObject(null, { active: true })
        var bassHit = Array(10).fill(0.94).concat(Array(46).fill(0))
        var quiet = Array(56).fill(0)
        env.sample(bassHit)
        root.check(env.kick > 0.7 && env.bass === 0 && env.phase === 0,
                   "capture retains a bass attack until the display clock runs")
        env.present(bassHit, 1/60, true)
        root.check(env.bass > 0.7 && env.flash > 0 && env.flash < 0.5 && env.mid === 0,
                   "the beat light fades in on the display clock")
        var mixed = bassHit.slice()
        mixed[26] = 0.6
        mixed[48] = 0.4
        env.sample(mixed)
        env.present(mixed, 1/60, true)
        root.check(env.midAccent > 0 && env.highAccent > 0 && env.vocal > 0.3,
                   "mid and treble attacks survive sustained bass")
        for (var frame = 0; frame < 120; frame++) {
          env.sample(mixed)
          env.present(mixed, 1/60, false)
        }
        root.check(env.flash === 0 && env.highAccent === 0 && env.high > 0.2,
                   "sustained notes retain energy without repeating the attack")
        mixed = mixed.slice()
        mixed[25] = mixed[26]
        mixed[26] = 0
        env.sample(mixed)
        root.check(env.midAttack > 0.8, "a new pitch at the same level triggers an accent")
        env.sample(quiet)
        for (var frame = 0; frame < 120; frame++) env.present(quiet, 1/60, true)
        root.check(env.energy === 0 && !env.moving, "silence releases the animation clock")
        env.active = false
        env.sample(mixed)
        root.check(env.phase === 0 && env.energy === 0, "inactive envelopes stay at rest")
        env.destroy()

        const flightAudio = root.component("AudioEnvelope").createObject(null)
        const flock = root.component("StarlingVisualizer").createObject(null, {
          width: 420, height: 110, tones: [], litTones: [], envelope: flightAudio
        })
        flock.advance(1/60)
        root.check(flock.elapsed === 0, "Starling caps painting at 30 frames per second")
        flightAudio.bass = 1
        flightAudio.pulseAge = 0.25
        flightAudio.pulseStrength = 0.9
        flock.advance(1/60)
        root.check(flock.elapsed > 0 && flock.bass > 0 && flock.turn === 0 && flock.air === 0
                   && flock.waveAge === 0.25 && flock.waveStrength === 0.9,
                   "A kick parts the flock independently of steering and wingbeats")
        const glideRate = flock.wingPhase / flock.elapsed
        flightAudio.mid = 0.8
        flightAudio.high = 0.9
        for (let i = 0; i < 60; i++) flock.advance(1/60)
        root.check(flock.turn > 0.7 && flock.wingPhase / flock.elapsed > glideRate * 1.5
                   && Math.abs(flock.elapsed - 62/60) < 0.001,
                   "Mids build into the turns and treble speeds the wingbeats on the display clock")
        root.check(flock.birds.length >= 400 && flock.wingspan <= 6,
                   "Compact stages keep hundreds of uniformly small starlings")
        flock.width = 3840
        flock.height = 2160
        root.check(flock.birds.length === 760 && flock.wingspan === 18,
                   "Large stages bound both flock count and the shared wingspan")
        flock.destroy()
        flightAudio.destroy()

        var echo = root.component("EchoVisualizer").createObject(null, {
          width: 900, height: 260, tones: [], pillarTones: [], paletteTexture: null, running: true
        })
        echo.sample(bassHit, 1/60)
        root.check(echo.rearLevels.length === 32 && echo.rearLevels[0] > 0.7 && echo.rearLevels[31] === 0 && echo.history.length === 0,
                   "Echo rear bars react before the next history slice")
        for (var sample = 0; sample < 5; sample++) echo.sample(quiet, 1/60)
        root.check(echo.history.length === 1 && echo.history[0][0] > 0.6
                   && Math.abs(echo.progress - (0.1 / echo.sliceSeconds - 1)) < 0.001,
                   "Echo preserves short hits and fractional scroll time at a history boundary")
        const trebleHit = Array(54).fill(0).concat([0.82, 0.97])
        echo.sample(trebleHit, echo.sliceSeconds)
        root.check(echo.rearLevels[0] === 0 && echo.rearLevels[31] > 0.9 && echo.history[0][15] > 0.9,
                   "The outermost Echo pillar and ridge retain high-frequency hits")
        echo.destroy()

        var cover = root.component("CoverTransition").createObject(null, {
          artworkOpacity: 0.43, blend: 0.58
        })
        var combined = cover.incomingOpacity + (1 - cover.incomingOpacity) * cover.outgoingOpacity
        root.check(Math.abs(combined - cover.artworkOpacity) < 0.001,
                   "translucent covers keep the same total opacity during a crossfade")
        cover.destroy()

        var service = root.testedService
        function snapshot() {
          return { connected: true, stations: [{ path: "ST:0:101", name: "Evening Jazz" },
                              { path: "ST:0:102", name: "Dance" }],
                   artPalette: { background: "#24313b" } }
        }
        service.applyStatus(snapshot())
        var stations = service.stations
        var palette = service.artPalette
        service.applyStatus(snapshot())
        root.check(stations === service.stations, "stable station delegate input during polling")
        root.check(palette === service.artPalette, "stable palette during polling")

        service.applyStatus({ connected: true, title: "Light poll" })
        root.check(service.stations === stations && service.artPalette === palette
                   && service.title === "Light poll",
                   "light playback updates preserve cached station rows and artwork")

        service.applyStatus({ connected: false, stations: [] })
        root.check(!service.connected && service.stations.length === 0,
                   "Ending a session clears the previous listener’s stations")

        // Privacy / gating: closed panel or disabled lyrics must not query LRCLIB
        service.lyricsPanelVisible = false
        service.lyricsOn = true
        service.applyStatus(Object.assign(snapshot(), { connected: true, title: "Secret Song", artist: "Secret Artist" }))
        root.check(!service.shouldFetchLyrics && service.lyricState === "none",
                   "lyrics lookup stays idle while full player is closed")
        service.lyricsPanelVisible = true
        root.check(service.shouldFetchLyrics && service.lyricState === "loading",
                   "opening the full player initiates lyrics lookup when enabled")
        service.lyricsFetchedKey = service.lyricsRequestKey
        service.lyricLines = [{ time: 1, text: "Previous song" }]
        service.lyricState = "ready"
        service.applyStatus(Object.assign({}, service.status, { trackId: "another-track" }))
        root.check(service.lyricState === "loading" && !service.lyricLines.length && !service.lyricsFetchedKey,
                   "a different playback ID clears old lyrics immediately, even with identical metadata")
        service.lyricsOn = false
        root.check(!service.shouldFetchLyrics && service.lyricState === "none",
                   "disabling lyrics cancels pending lookup and clears loading state")
        service.applyStatus(Object.assign(snapshot(), { isAd: true, title: "Pandora ad" }))
        service.lyricsOn = true
        root.check(!service.lyricsKey && !service.shouldFetchLyrics, "ads never trigger lyrics requests")
        service.lyricsPanelVisible = false

        var parsedLrc = service.parseLyricsLrc("[offset:+500]\n[00:25.00][00:05.00]Chorus line\n[00:10.00]<00:10.00>Word <00:10.50>two\n")
        root.check(parsedLrc.length === 3 && Math.abs(parsedLrc[0].time - 4.5) < 0.001
                   && Math.abs(parsedLrc[1].time - 9.5) < 0.001
                   && parsedLrc[1].text === "Word two"
                   && parsedLrc[1].wordTimes.length === 2
                   && Math.abs(parsedLrc[2].time - 24.5) < 0.001,
                   "LRC parser handles multi-timestamp lines, offset, sorting, and inline word tags")

        var partial = service.parseLyricsLrc("[00:01.20]First phrase <00:01.75>lands <00:02.00>")
        root.check(partial[0].wordTimes[0].time === 1.2 && partial[0].wordTimes[2].time === 1.75,
                   "untagged opening words inherit the line timestamp")
        root.check(partial[0].wordTimes[3].rest && partial[0].wordTimes[3].time === 2,
                   "a trailing enhanced-LRC tag ends the sung cue")
        var repeatedTimes = "[00:01.00]".repeat(500) + "bounded"
        var repeatedTimeLines = service.parseLyricsLrc(repeatedTimes)
        root.check(repeatedTimeLines.length <= service.maxLyricsTimesPerLine,
                   "LRC parser caps repeated timestamps on one line")
        var repeatedWordTags = "[00:00.00]" + "<00:00.00>word ".repeat(300)
        var repeatedWordLines = service.parseLyricsLrc(repeatedWordTags)
        root.check(repeatedWordLines.length === 1
                   && repeatedWordLines[0].wordTimes.length <= service.maxLyricsWordsPerLine,
                   "LRC parser caps inline word tags")
        var manyLyricRows = "[00:01.00]line\n".repeat(service.maxLyricsEntries + 200)
        root.check(service.parseLyricsLrc(manyLyricRows).length <= service.maxLyricsEntries,
                   "LRC parser caps total line entries")

        service.applyStatus(snapshot())
        // Newer Omarchy shells expose a test override; older shells allow assignment.
        if ("reduceMotionOverride" in Style) Style.reduceMotionOverride = true
        else Style.reduceMotion = true
        var panel = root.component("Panel").createObject(null, { service: service })
        panel.open("{}")
        var win = null
        var content = null
        for (var object of panel.data) {
          if (object.contentItem && object.title === "Micro-Pandora") {
            win = object
            content = object.contentItem
          }
        }
        root.check(content !== null, "full player window exists")
        var sidebar = root.findVisualChild(content, "stationSidebar")
        root.testedBackdrop = root.findVisualChild(content, "windowAlbumBackdrop")
        root.check(root.testedBackdrop && root.testedBackdrop.fullWindow
                   && root.testedBackdrop.width === content.width, "the album backdrop fills the window")
        var sidebarToggle = root.findVisualChild(content, "stationSidebarToggle")
        root.check(panel.currentTab === "stations" && !sidebar.visible && sidebar.width === 0
                   && !sidebarToggle.visible && !service.stationSidebarCollapsed,
                   "launch uses the main list without changing the saved drawer preference")
        panel.chooseTab("nowplaying")
        panel.toggleSidebar()
        root.check(panel.currentTab === "stations" && panel.launchStations && !sidebar.visible
                   && !sidebarToggle.visible, "idle navigation stays on the full station grid")
        panel.close()
        service.applyStatus(Object.assign(snapshot(), { stationPath: "ST:0:101" }))
        panel.open("{}")
        root.check(panel.currentTab === "stations" && panel.launchStations && !sidebar.visible,
                   "reopening with a saved station and no track keeps the grid")
        service.applyStatus(Object.assign(snapshot(), { title: "Paused track", status: "Paused" }))
        root.check(panel.currentTab === "nowplaying" && sidebar.visible && sidebarToggle.visible && sidebar.width > 0,
                   "the player restores the saved drawer preference")
        var headerSettings = root.findVisualChild(root.findVisualChild(content, "headerActionsPill"), "headerPreferencesButton")
        var sidebarSettings = root.findVisualChild(sidebar, "sidebarPreferencesButton")
        panel.chooseTab("stations")
        root.check(headerSettings.visible && headerSettings.enabled && sidebarSettings.visible && sidebarSettings.enabled,
                   "Settings is available in the header and the expanded stations menu")
        headerSettings.clicked()
        root.check(panel.currentTab === "setup" && sidebarSettings.active, "the header opens Settings")
        sidebarSettings.clicked()
        root.check(panel.currentTab === "stations", "closing Settings returns to the station list that opened it")
        panel.chooseTab("nowplaying")
        sidebarToggle.clicked()
        root.check(panel.sidebarCollapsed && service.stationSidebarCollapsed && sidebar.width === 0,
                   "the header control hides the sidebar and frees its complete width")
        root.check(sidebarToggle.visible && sidebarToggle.enabled, "the restore control stays available")
        root.check(headerSettings.visible && headerSettings.enabled, "the header keeps Settings when stations are hidden")
        panel.shortcutHelpOpen = true
        panel.close()
        panel.open("{}")
        root.check(!panel.shortcutHelpOpen, "reopening the player dismisses stale shortcut help")
        root.check(panel.sidebarCollapsed && sidebar.width === 0, "sidebar choice survives a reopening")
        sidebarToggle.clicked()
        root.check(!panel.sidebarCollapsed && sidebar.width > 0, "the header control restores the sidebar")
        root.check(headerSettings.visible && sidebarSettings.visible, "both Settings controls survive reopening stations")
        sidebarSettings.clicked()
        root.check(panel.currentTab === "setup", "the sidebar opens Settings")
        headerSettings.clicked()
        root.check(panel.currentTab === "nowplaying", "closing Settings returns to the player that opened it")
        panel.selectVisualizer(2)
        root.check(service.visualizerMode === 2, "the picker records the chosen visualizer")
        var picker = root.findVisualChild(content, "visualizerPicker")
        root.check(picker.modes.length === 9 && picker.modes[7] === "Random" && picker.modes[8] === "Off",
                   "the seven visualizers are followed by Random and Off")
        root.check(!picker.popupOpen && picker.currentLabel === "Orbit" && picker.width < 220,
                   "ModePicker renders a single compact pill until opened")
        picker.openMenu()
        root.check(picker.popupOpen, "opening the pill shows the mode choices")
        picker.close()
        picker.chosen(3)
        var panelVisualizer = root.findVisualChild(content, "playerVisualizer")
        var playButton = root.findVisualChild(content, "playerPlayButton")
        const footer = root.findVisualChild(content, "playerFooter")
        const trackPlate = root.findVisualChild(footer, "playerTrackPlate")
        const transportPlate = root.findVisualChild(footer, "playerTransportPlate")
        const volumePlate = root.findVisualChild(footer, "playerVolumePlate")
        const plateRight = plate => plate.mapToItem(footer, plate.width, 0).x
        const plateLeft = plate => plate.mapToItem(footer, 0, 0).x
        root.check(plateLeft(trackPlate) >= 0 && plateRight(trackPlate) < plateLeft(transportPlate)
                   && plateRight(transportPlate) < plateLeft(volumePlate) && plateRight(volumePlate) <= footer.width,
                   "desktop footer plates fit separate content groups, leaving the empty gaps uncovered")
        root.check(Math.abs(transportPlate.mapToItem(content, transportPlate.width / 2, 0).x
                   - playButton.mapToItem(content, playButton.width / 2, 0).x) <= 1,
                   "tight center plate remains aligned with play and visualizer")
        var heroTitle = root.findVisualChild(content, "nowPlayingTitle")
        var heroBox = heroTitle.parent.parent
        var playWindowX = playButton.mapToItem(content, playButton.width / 2, 0).x
        var heroWindowX = heroBox.mapToItem(content, heroBox.width / 2, 0).x
        root.check(Math.abs(playWindowX - content.width / 2) <= 1
                   && Math.abs(heroWindowX - content.width / 2) <= 1,
                   "play button and hero stay centered on the window with the station sidebar open")
        var playCenterX = playButton.mapToItem(panelVisualizer,
          playButton.width / 2, playButton.height / 2).x
        root.check(Math.abs(panelVisualizer.targetCenterX - playCenterX) < 1
                   && Math.abs(panelVisualizer.protectedCenterX - playCenterX) < 1,
                   "visualizers share the window center with the station sidebar open")
        var panelOrbit = root.findVisualChild(content, "orbitVisualizer")
        root.check(Math.abs(panelOrbit.mapToItem(panelVisualizer, panelOrbit.originX, 0).x - playCenterX) < 1,
                   "Orbit keeps its own center aligned with the sidebar open")
        service.applyStatus(Object.assign(snapshot(), { connected: true, title: "Playing track", status: "Playing",
          audioStream: "Micro-Pandora " + "a".repeat(32) }))
        root.check(service.visualizerMode === 4 && panelVisualizer.modeName === "Starling"
                   && panelVisualizer.visualizing,
                   "the fourth picker slot selects the saved Starling ID")
        var scene = root.findVisualChild(content, "visualizerScene")
        root.check(Math.abs(scene.x + scene.width / 2 - playCenterX) < 1
                   && scene.x >= -1 && scene.x + scene.width <= panelVisualizer.width + 1,
                   "Starling and Echo fit around the play control with the sidebar open")
        picker.chosen(4)
        root.check(service.visualizerMode === 5 && panelVisualizer.modeName === "Echo",
                   "the fifth picker slot selects the saved Echo ID")
        var liveEcho = root.findVisualChild(scene, "echoVisualizer")
        root.check(liveEcho.skyPad <= scene.y && liveEcho.skyPad + liveEcho.horizonY >= scene.height,
                   "Echo can reach above the ridges without clipping the tips in a full player")
        picker.chosen(5)
        root.check(service.visualizerMode === 6 && panelVisualizer.modeName === "Nebula"
                   && panelVisualizer.visualizing,
                   "the sixth picker slot selects the new Nebula visualizer")
        picker.chosen(6)
        root.check(service.visualizerMode === 7 && panelVisualizer.modeName === "Prism"
                   && panelVisualizer.visualizing,
                   "the seventh picker slot selects the new Prism visualizer")
        picker.chosen(7)
        root.check(service.visualizerMode === 8 && panelVisualizer.modeName === "Random"
                   && panelVisualizer.effects.includes(panelVisualizer.displayMode),
                   "Random saves its own ID and displays a live effect")
        picker.chosen(8)
        root.check(service.visualizerMode === 3 && !panelVisualizer.visualizing
                   && !panelVisualizer.shouldCapture && panelVisualizer.stageEnergy === 0
                   && service.playing && panelVisualizer.playing,
                   "Off stops the visualizer and keeps Pandora playing")
        panel.close()
        panel.open("{}")
        root.check(panelVisualizer.modeName === "Off", "Off survives reopening the player")
        panel.nextVisualizer()
        root.check(service.visualizerMode === 0 && panelVisualizer.shouldCapture,
                   "the saved Off ID remains compatible and cycles to Spectrum")
        service.applyStatus(snapshot())
        root.check(panel.currentTab === "stations" && panel.launchStations && !sidebar.visible,
                   "clearing the track returns to the grid")

        panel.focusSearch()
        service.applyStatus({ connected: true, stations: [
          { path: "ST:0:103", name: "Café Jazz Radio" },
          { path: "ST:0:104", name: "Café Piano" },
          { path: "ST:0:105", name: "東京 Jazz" }
        ] })
        panel.stationFilter = "  JAZZ   cafe "
        root.check(panel.keyboardStations.length === 1 && panel.cursorPath() === "ST:0:103",
                   "station search matches every term in any order, ignoring case and accents")
        panel.stationFilter = "東京"
        root.check(panel.keyboardStations.length === 1 && panel.cursorPath() === "ST:0:105",
                   "station search preserves non-Latin names")
        panel.stationFilter = "cafe"
        panel.moveStation(1)
        root.check(panel.cursorPath() === "ST:0:104", "matches keep library order")
        panel.stationFilter = "   "
        root.check(panel.keyboardStations.length === 3 && panel.stationCursor === 0,
                   "clearing the filter restores the library and resets selection")
        service.applyStatus(snapshot())
        panel.stationFilter = "jazz"
        root.check(panel.currentTab === "stations" && panel.stationMode === "library",
                   "search opens library results")
        root.check(panel.keyboardStations.length === 1
                   && panel.keyboardStations[0].path === "ST:0:101", "keyboard navigation uses filtered results")
        // The panel was closed and reopened in this same handler. Let
        // Quickshell attach the window overlay before presenting a popup.
        events.wait(50)
        panel.focusAddStation()
        for (let i = 0; i < 20 && !panel.pandoraStationHelpOpen; ++i) events.wait(10)
        root.check(panel.pandoraStationHelpOpen && panel.currentTab === "stations"
                   && panel.stationMode === "library" && panel.stationFilter === "jazz",
                   "Add station opens catalog search without replacing the library filter")
        panel.windowsBack()
        panel.closeSearch()
        root.check(panel.currentTab === "stations" && panel.launchStations && panel.stationMode === "library", "idle search returns to the grid")
        var settings = root.component("PlayerSettings").createObject(null, {
          account: service.account, updater: service.updater, service: service,
          foreground: "#eee", muted: "#ccc", accent: "#8cf", accentAlt: "#fba", background: "#203243"
        })
        root.check(settings, "Create player settings")
        root.check(root.findVisualChild(settings, "appUpdates").visible, "Settings includes app updates")
        root.check(root.findVisualChild(settings, "lyricsPrivacyCard").visible,
                   "Settings includes synced lyrics privacy control")
        var albumTheme = root.findVisualChild(settings, "albumThemeOption")
        var omarchyTheme = root.findVisualChild(settings, "omarchyThemeOption")
        root.check(albumTheme.selected && root.testedBackdrop.showArtwork
                   && Qt.colorEqual(panel.background, "#24313b"), "album colors and backdrops are the default")
        root.check(panel.visualizerSwatches.length === 1 && String(panel.visualizerSwatches[0].color) === "#808080",
                   "Album mode stays neutral while cover swatches are pending")
        omarchyTheme.clicked()
        root.check(service.useOmarchyTheme && omarchyTheme.selected && !albumTheme.selected
                   && !root.testedBackdrop.showArtwork
                   && Qt.colorEqual(panel.background, Commons.Color.background),
                   "the settings option switches to the Omarchy palette")
        var omarchyBackground = Commons.Color.background
        var omarchyForeground = Commons.Color.foreground
        var omarchyAccent = Commons.Color.accent
        Commons.Color.background = "#f2eee5"
        Commons.Color.foreground = "#232323"
        Commons.Color.accent = "#275a76"
        service.applyStatus({ connected: true, artPalette: { background: "#804030", accent: "#fa972a", swatches: fixtureSwatches } })
        root.check(Qt.colorEqual(panel.background, "#f2eee5")
                   && Qt.colorEqual(panel.foreground, "#232323")
                   && Qt.colorEqual(panel.accent, "#275a76"),
                   "the player follows live light Omarchy colors across track changes")
        root.check(panel.visualizerSwatches === panel.themeSwatches && new Set(panelVisualizer.colorStops.map(s => String(s.color))).size >= 3,
                   "Theme mode uses the theme palette across the spectrum")
        const themeBands = panelVisualizer.linearTones
        root.check(Qt.colorEqual(themeBands[0], panel.accent) && Qt.colorEqual(themeBands[themeBands.length - 1], panel.accent),
                   "The theme accent anchors both outer edges")
        albumTheme.clicked()
        const albumStops = new Set(panelVisualizer.colorStops.map(s => String(s.color)))
        root.check(albumStops.size === fixtureSwatches.length && fixtureSwatches.every(s => albumStops.has(s.color)), "Switch back to all cover colors")
        root.check(!service.useOmarchyTheme && root.testedBackdrop.showArtwork
                   && Qt.colorEqual(panel.background, "#804030") && Qt.colorEqual(panel.accent, "#fa972a"),
                   "switching back uses the current album palette")
        Commons.Color.background = omarchyBackground
        Commons.Color.foreground = omarchyForeground
        Commons.Color.accent = omarchyAccent
        service.applyStatus(snapshot())
        root.check(service.updater.isNewer("0.10.0", "0.9.12")
                   && !service.updater.isNewer("0.9.4", "0.9.12")
                   && !service.updater.isNewer("0.10.0-beta", "0.9.12"),
                   "update availability compares stable version numbers")
        const previousManifest = service.manifest
        service.manifest = { version: "1.0.0" }
        service.updater.latestVersion = "99.0.0"
        root.check(typeof service.updater.install === "function" && service.updater.canInstall
                   && service.updater.releaseUrl === "https://github.com/micro23/Micro-Pandora/releases/tag/v99.0.0",
                   "updates offer installation and a stable GitHub release link")
        service.updater.latestVersion = "invalid/path"
        root.check(!service.updater.releaseUrl, "invalid releases have no link")
        service.updater.latestVersion = ""
        service.manifest = previousManifest
        settings.destroy()

        var lyricsStageStandalone = root.component("LyricsStage").createObject(null, {
          width: 800, position: 10, playing: true, active: false
        })
        lyricsStageStandalone.timedLines = [
          { time: 10, text: "2024 日本語", wordTimes: [{ time: 10, text: "2024" }, { time: 10.5, text: "日本語" }] },
          { time: 10, text: "same timestamp" }
        ]
        root.check(lyricsStageStandalone.words.length === 3
                   && lyricsStageStandalone.words[2].time === 10.5
                   && lyricsStageStandalone.words[2].text === "日本語"
                   && lyricsStageStandalone.words[1].text === "same timestamp",
                   "explicit word times survive coincident lines and non-Latin text")
        lyricsStageStandalone.position = 42
        lyricsStageStandalone.active = true
        root.check(Math.abs(lyricsStageStandalone.smooth - 42) < 0.001,
                   "LyricsStage resyncs clock position when becoming active")
        lyricsStageStandalone.position = 42.3
        root.check(lyricsStageStandalone.smooth === 42.3, "large drift is corrected on the report")
        lyricsStageStandalone.advanceClock(0.05)
        root.check(Math.abs(lyricsStageStandalone.smooth - 42.35) < 0.001, "clock interpolates between reports")
        lyricsStageStandalone.advanceClock(2)
        root.check(lyricsStageStandalone.smooth <= 42.51, "a stalled position cannot run away")
        lyricsStageStandalone.position = 1.7
        root.check(lyricsStageStandalone.smooth === 1.7, "backward seeks re-anchor the lyrics")
        lyricsStageStandalone.playing = false
        lyricsStageStandalone.advanceClock(0.08)
        root.check(lyricsStageStandalone.smooth === 1.7, "pause freezes the lyric clock")
        lyricsStageStandalone.playing = true
        lyricsStageStandalone.advanceClock(0.04)
        root.check(Math.abs(lyricsStageStandalone.smooth - 1.74) < 0.001, "resume follows the reported position")
        lyricsStageStandalone.syncOffset = 1.0
        lyricsStageStandalone.timedLines = [
          { time: 10, text: "a word, last" },
          { time: 18, text: "next line" }
        ]
        root.check(lyricsStageStandalone.words.length === 2
                   && lyricsStageStandalone.words[0].text === "a word, last"
                   && lyricsStageStandalone.wordIndexAt(17.999) === 0 && lyricsStageStandalone.wordIndexAt(18) === 1,
                   "line-only lyrics hold the whole phrase until the next timestamp")
        lyricsStageStandalone.smooth = 9.0
        root.check(lyricsStageStandalone.current >= 0,
                   "LyricsStage applies positive syncOffset to line activation")
        var abusiveLyrics = []
        var abusiveLine = "word ".repeat(100)
        for (var flood = 0; flood < 5000; flood++)
          abusiveLyrics.push({ time: flood, text: abusiveLine })
        lyricsStageStandalone.timedLines = abusiveLyrics
        root.check(lyricsStageStandalone.words.length <= 4096
                   && root.findVisualChild(lyricsStageStandalone, "lyricPhrase") !== null,
                   "large inputs have bounded cue counts and a single phrase renderer")
        lyricsStageStandalone.syncOffset = 0
        lyricsStageStandalone.timedLines = [{time: 0, text: "One two three four",
          wordTimes: [{time: 0, text: "One"}, {time: 0, text: "two"},
            {time: 0.32, text: "three"}, {time: 0.48, text: "four"}]},
          {time: 3, text: "A new phrase"}]
        lyricsStageStandalone.smooth = 0.1
        var currentPage = lyricsStageStandalone.page
        root.check(lyricsStageStandalone.cue.text === "One two" && currentPage.text === "One two three four"
                   && lyricsStageStandalone.preview === "A new phrase",
                   "simultaneous words stay together and the next phrase is shown ahead")
        lyricsStageStandalone.smooth = 0.32
        root.check(lyricsStageStandalone.page === currentPage && lyricsStageStandalone.cue.text === "three"
                   && root.findVisualChild(lyricsStageStandalone, "lyricPhrase").text === currentPage.text,
                   "recorded word times do not alter any of the visible text")
        lyricsStageStandalone.smooth = -0.1
        root.check(!lyricsStageStandalone.singingNow && lyricsStageStandalone.preview === currentPage.text,
                   "the first lyric is ready to read before the singer enters")
        lyricsStageStandalone.timedLines = [{time: 2, text: "Hold"}, {time: 2.4, text: "on"},
          {time: 2.8, text: "for one more beat"}, {time: 5, text: ""}, {time: 9, text: "Back again"}]
        lyricsStageStandalone.smooth = 2.5
        root.check(lyricsStageStandalone.page.text === "Hold on for one more beat"
                   && lyricsStageStandalone.cue.text === "on", "short lines stay on screen through a fast run")
        lyricsStageStandalone.smooth = 5.5
        root.check(!lyricsStageStandalone.page && !lyricsStageStandalone.singingNow
                   && lyricsStageStandalone.preview === "Back again", "rests prepare the next entry")
        lyricsStageStandalone.smooth = 20
        root.check(!lyricsStageStandalone.page && !lyricsStageStandalone.preview
                   && !root.findVisualChild(lyricsStageStandalone, "lyricPhrase").text
                   && !root.findVisualChild(lyricsStageStandalone, "lyricBackdrop").visible,
                   "the final phrase and its backdrop clear without a closing timestamp")
        lyricsStageStandalone.smooth = 9
        root.check(lyricsStageStandalone.page.text === "Back again", "seeking back restores the last phrase")
        lyricsStageStandalone.timedLines = [{time: 12, text: "Take the long way around, follow the turning road and wait by the old stand of silver trees"}, {time: 20, text: "Home"}]
        var groups = lyricsStageStandalone.score.pages
        root.check(groups.length > 2 && groups[0].time === 12 && groups[groups.length - 1].time === 20
                   && groups.slice(0, -1).map(g => g.text).join(" ") === lyricsStageStandalone.timedLines[0].text,
                   "long line-timed passages use readable pages inside their original interval")
        var ls = lyricsStageStandalone
        ls.playing = false
        ls.touchLayout = true
        ls.width = 310
        var verse = "one two three four five six, seven eight nine ten eleven twelve"
        ls.timedLines = [{time: 1, text: verse, wordTimes: [
          {time: 1, text: "one"}, {time: 5.25, text: "seven"}]}, {time: 8, text: "Go"}]
        ls.smooth = 5.249
        var compactPanel = root.findVisualChild(ls, "lyricBackdrop")
        var compactLabel = root.findVisualChild(ls, "lyricPhrase")
        var nextLabel = root.findVisualChild(ls, "nextLyricPhrase")
        var reservedHeight = ls.height
        root.check(ls.page.text === "one two three four five six,"
                   && ls.upcoming.time === 5.25 && ls.score.pages.length === 3,
                   "measured pages turn on recorded times")
        ls.smooth = 5.25
        root.check(ls.page.text === "seven eight nine ten eleven twelve"
                   && ls.preview === "Go" && compactLabel.contentWidth <= compactLabel.width
                   && compactPanel.width === Math.ceil(Math.max(compactLabel.contentWidth,
                      nextLabel.contentWidth)) + 2 * compactPanel.horizontalPad,
                   "a compact phone fits a long phrase and shades its exact text bounds")
        var widePanel = compactPanel.width
        ls.smooth = 8
        root.check(compactPanel.width < widePanel / 2 && compactPanel.width < 60
                   && compactPanel.height <= compactLabel.contentHeight + 2 * compactPanel.verticalPad + 1
                   && ls.height === reservedHeight, "short endings shrink only the background")
        ls.timedLines = [{time: 1, text: "風が吹く夜の空🌙静かな海の歌を聴いて".repeat(5)}]
        var pieces = ls.score.pages
        root.check(pieces.length > 1 && pieces.every(p => p.rows <= 2 && p.end > p.time)
                   && pieces.map(p => p.display.replace(/\n/g, "")).join("") === ls.timedLines[0].text,
                   "unspaced lyrics keep every character on a small display")
        ls.width = 399
        var oldScore = ls.score, oldLimit = ls.layoutWidth, oldType = ls.typeSize
        ls.width = 400
        root.check(ls.typeSize > oldType && oldLimit === ls.layoutWidth && ls.score !== oldScore,
                   "a change of font size remeasures a loaded song even within one width bucket")
        lyricsStageStandalone.destroy()

        service.applyStatus({ connected: true, title: "Offset Track", artist: "Artist" })
        service.nudgeLyricsOffset(0.25)
        root.check(Math.abs(service.lyricsOffsetSeconds - 0.25) < 0.001,
                   "Service nudges and persists track lyric sync offset")
        var firstLyricsKey = service.lyricsKey
        service.applyStatus({ connected: true, title: "Offset Track", artist: "Artist",
          album: "Live", lengthMs: 210000 })
        root.check(service.lyricsKey !== firstLyricsKey && service.lyricsOffsetSeconds === 0,
                   "recordings with the same title have independent lyric offsets")
        service.applyStatus({ connected: true, title: "Offset Track", artist: "Artist" })
        service.resetLyricsOffset()
        root.check(Math.abs(service.lyricsOffsetSeconds) < 0.001,
                   "Service resets track lyric sync offset")
        service.applyStatus({ connected: false, stations: [] })
        panel.open("{}")
        root.check(panel.currentTab === "setup", "a fresh install opens directly to setup")
        root.testedPanel = panel
        root.testedService = service
        var coverUrl = "file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/../helpers/micro-pandora.png"
        service.applyStatus({ connected: true, artUrl: coverUrl,
          title: "Kush (Main) (feat. Snoop Dogg & Akon) — "
            + "Live from the studio with the original collaborators — ".repeat(8) })
        panel.chooseTab("nowplaying")
        service.lyricsFetchedKey = service.lyricsRequestKey
        coverCheck.start()
        return
      } catch (error) {
        console.error("MICRO_PANDORA_RUNTIME_FAILURE " + error, error.stack)
      }
      Qt.quit()
    }
  }

  function checkInputs(content, picker, visualizer) {
    const panel = testedPanel
    const service = testedService
    function control(name) { return root.findVisualChild(content, name) }

    key(Qt.Key_Slash, Qt.ControlModifier)
    check(panel.shortcutHelpOpen, "Ctrl+/ opens keyboard shortcuts")
    const firstCategory = control("shortcutCategory_0")
    const stationCategory = control("shortcutCategory_1")
    check(firstCategory.activeFocus, "The shortcut guide focuses its first category")
    key(Qt.Key_Right)
    check(stationCategory.activeFocus && stationCategory.Accessible.selected, "Arrow keys select a guide category")
    key(Qt.Key_Tab)
    check(control("closeShortcutGuide").activeFocus, "Tab stays inside the shortcut guide")
    key(Qt.Key_Backtab)
    check(stationCategory.activeFocus, "Backtab returns to the current category")
    key(Qt.Key_S)
    key(Qt.Key_V)
    key(Qt.Key_L)
    check(panel.sidebarCollapsed && picker.currentLabel === "Off" && !service.lyricsOn,
          "Keyboard help blocks player shortcuts")
    key(Qt.Key_Escape)
    check(!panel.shortcutHelpOpen && panel.opened, "Escape dismisses help without closing the player")
    key(Qt.Key_S)
    check(!panel.sidebarCollapsed, "S restores the sidebar")
    click(control("stationSidebarToggle"))
    check(panel.sidebarCollapsed, "The stations toggle collapses the sidebar")

    for (const name of ["Spectrum", "Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism", "Random", "Off"]) {
      key(Qt.Key_V)
      check(picker.currentLabel === name && visualizer.modeName === name,
            "V keeps the header and visualizer in sync for " + name)
    }
    key(Qt.Key_V, Qt.AltModifier)
    check(picker.popupOpen, "Alt+V opens the visualizer chooser")
    key(Qt.Key_Escape)
    check(control("visualizerMenuTrigger").activeFocus, "Dismissing the chooser restores keyboard focus")
    key(Qt.Key_Return)
    check(picker.popupOpen, "The keyboard-focused trigger reopens its menu")
    key(Qt.Key_Down)
    key(Qt.Key_Return)
    check(!picker.popupOpen && visualizer.modeName === "Spectrum", "The picker wraps from Off to Spectrum")

    for (const choice of ["Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism", "Random", "Off", "Spectrum"]) {
      click(picker)
      const row = findVisualChild(picker, "modeOption_" + choice)
      for (let i = 0; i < 20 && row && !row.visible; ++i) events.wait(20)
      click(row)
      check(!picker.popupOpen && picker.currentLabel === choice && visualizer.modeName === choice,
            "Clicking a menu row selects " + choice)
    }
    click(picker)
    click(control("headerPreferencesButton"))
    check(!picker.popupOpen && panel.currentTab === "nowplaying", "An outside click only dismisses the picker")

    key(Qt.Key_P)
    check(panel.currentTab === "setup", "P opens Preferences")
    events.wait(60)
    click(control("albumThemeOption"))
    check(!service.useOmarchyTheme && testedBackdrop.showArtwork, "Album theme restores the artwork")
    click(control("omarchyThemeOption"))
    check(service.useOmarchyTheme && !testedBackdrop.showArtwork, "Omarchy theme removes the backdrop")
    key(Qt.Key_Escape)
    check(panel.currentTab === "nowplaying", "Escape leaves settings")

    key(Qt.Key_F)
    events.wait(60)
    const search = control("stationSearchField")
    check(search.visible && search.activeFocus && panel.stationMode === "library", "F focuses the library")
    const selectedSearch = search.selectedText
    key(Qt.Key_Slash, Qt.ControlModifier)
    check(panel.shortcutHelpOpen, "A search field can open the shortcut guide")
    key(Qt.Key_Escape)
    check(search.activeFocus && search.selectedText === selectedSearch, "Dismissing help restores search focus and selection")
    key(Qt.Key_S)
    key(Qt.Key_V)
    key(Qt.Key_L)
    check(panel.stationFilter === "svl" && panel.sidebarCollapsed && !service.lyricsOn
          && visualizer.modeName === "Spectrum", "Typing in search cannot trigger player shortcuts")
    click(search.children.find(item => item.tooltipText === "Clear search"))
    check(panel.stationFilter === "" && search.activeFocus, "Clear search resets the filter and preserves focus")
    click(control("addStationTabButton"))
    check(panel.pandoraStationHelpOpen && panel.stationMode === "library", "Add station opens catalog search")
    events.wait(60)
    const catalog = content.Window.window.activeFocusItem
    check(catalog && catalog.objectName === "pandoraStationQuery", "Add station focuses the catalog field")
    key(Qt.Key_S)
    key(Qt.Key_V)
    check(catalog.text === "sv" && panel.stationFilter === "" && panel.sidebarCollapsed
          && visualizer.modeName === "Spectrum", "Catalog typing is independent of library and player shortcuts")
    key(Qt.Key_Escape)
    check(!panel.pandoraStationHelpOpen && panel.currentTab === "stations", "Escape dismisses just the catalog")
    key(Qt.Key_Escape)
    check(panel.currentTab === "nowplaying" && !search.activeFocus, "Escape leaves library search")
  }

  Timer {
    id: coverCheck
    interval: 30
    repeat: true
    property int attempts: 0
    onTriggered: {
      try {
        if (!root.testedBackdrop.silhouetteReady && ++attempts < 100) return
        stop()
        root.check(root.testedBackdrop.silhouetteReady,
                   "the original cover becomes a silhouette")
        var stage = root.findVisualChild(root.testedBackdrop.parent, "stageAtmosphere")
        root.check(stage && stage.artworkVisible && stage.lighting === 0,
                   "the stage does not paint a color wash over the loaded album silhouette")
        var art = root.findVisualChild(root.testedBackdrop, "fullWindowCoverArt")
        root.check(art && art.fillMode === Image.PreserveAspectCrop
                   && art.clip && art.width === root.testedBackdrop.width
                   && art.height === root.testedBackdrop.height,
                   "the album silhouette fills the full player without a visible image edge")
        root.check(art.holdUntilReplaced && art.blend === 1
                   && art.requestedSource === root.testedService.artUrl,
                   "the fallback keeps the original image visible with no fade")
        var title = root.findVisualChild(root.testedBackdrop.parent, "nowPlayingTitle")
        root.check(title && title.text === root.testedService.title
                   && title.lineCount > 2 && !title.truncated,
                   "the full player wraps long song titles without truncating them")
        var lyricsPill = root.findVisualChild(root.testedBackdrop.parent, "lyricsTogglePill")
        var actionsPill = root.findVisualChild(root.testedBackdrop.parent, "headerActionsPill")
        var modePicker = lyricsPill.parent.children.find(child => child.modes !== undefined)
        root.check(lyricsPill.width > 40 && actionsPill.width > 100
                   && modePicker.x + modePicker.width <= lyricsPill.x
                   && lyricsPill.x + lyricsPill.width <= actionsPill.x,
                   "header pills do not overlap with sidebar expanded")
        root.testedPanel.toggleSidebar()
        for (var mode of [0, 1, 2, 3]) {
          root.testedPanel.selectVisualizer(mode)
          root.check(root.testedBackdrop.silhouetteReady, "sidebar and mode changes preserve the backdrop")
        }
        root.check(modePicker.x + modePicker.width <= lyricsPill.x
                   && lyricsPill.x + lyricsPill.width <= actionsPill.x,
                   "header pills do not overlap with sidebar collapsed")
        var lyrics = root.findVisualChild(stage.parent, "playerLyrics")
        var visualizer = root.findVisualChild(stage.parent, "playerVisualizer")
        var playButton = root.findVisualChild(root.testedBackdrop.parent, "playerPlayButton")
        root.testedService.lyricLines = [{ time: 0, text: "First second third", wordTimes: [
          { time: 0, text: "First" }, { time: 0.5, text: "second" }, { time: 1, text: "third" }] }]
        root.testedService.lyricState = "ready"
        root.check(root.testedPanel.lyricsOn && root.testedService.lyricsKey !== "",
                   "the open full player requests lyrics and shows them by default")
        const priorStatus = root.testedService.status
        const legacyPlayer = Object.assign({}, priorStatus, {audioStream: "Micro-Pandora fixture", positionMs: 1359})
        root.testedService.applyStatus(legacyPlayer)
        lyrics.syncClock()
        root.check(lyrics.cue.text === "second" && Math.abs(lyrics.position - 0.999) < 0.00001
                   && root.testedService.positionSeconds === 1.359,
                   "a reattached older player delays the lyric cue until its audible onset")
        root.testedService.nudgeLyricsOffset(0.05)
        root.check(lyrics.cue.text === "third", "the saved recording adjustment adds to the output correction")
        root.testedService.resetLyricsOffset()
        root.testedService.applyStatus(Object.assign({}, legacyPlayer, {positionMs: 1201, outputDelayMs: 200}))
        lyrics.syncClock()
        root.check(lyrics.cue.text === "third" && Math.abs(lyrics.lyricTime - 1.001) < 0.00001,
                   "a player's reported output delay takes precedence over the legacy estimate")
        root.testedService.applyStatus(Object.assign({}, legacyPlayer, {positionMs: 100, outputDelayMs: 0}))
        root.check(lyrics.position === 0.1, "an explicit zero-latency output preserves its own clock")
        root.testedService.applyStatus(priorStatus)
        for (var lyricMode of visualizer.modeOrder) {
          root.testedPanel.selectVisualizer(lyricMode)
          root.check(lyrics.visible && visualizer.lyricsBelow && visualizer.clip
                     && Math.abs(lyrics.y - visualizer.y - visualizer.height
                                 - visualizer.anchors.bottomMargin) < 1
                     && lyrics.y + lyrics.height < stage.height,
                     "the lyric row fits directly below the visualizer in every mode")
        }
        root.check(playButton && Math.abs(lyrics.targetCenterX
                   - playButton.mapToItem(lyrics, playButton.width / 2, playButton.height / 2).x) < 1,
                   "the lyric anchor follows the actual play-button center")
        var activePhrase = root.findVisualChild(lyrics, "lyricPhrase")
        var backdrop = root.findVisualChild(lyrics, "lyricBackdrop")
        lyrics.smooth = lyrics.words[1].time
        var cueIndex = lyrics.current
        var shownText = activePhrase.text
        root.check(shownText === "First second third" && activePhrase.color === lyrics.foreground,
                   "the entire singing phrase remains legible on the album surface")
        root.check(backdrop.visible && backdrop.width < lyrics.width / 2
                   && backdrop.width >= activePhrase.contentWidth
                   && Math.abs(backdrop.x + backdrop.width / 2 - lyrics.phraseCenter) < 1,
                   "the backdrop hugs short lyrics at the phrase center")
        lyrics.smooth = lyrics.words[cueIndex + 1].time
        root.check(lyrics.current === cueIndex + 1 && activePhrase.text === shownText
                   && activePhrase.selectedText === undefined && activePhrase.color === lyrics.foreground,
                   "word cues drive audio effects without selecting or recoloring syllables")
        root.check(!root.findVisualChild(root.testedBackdrop.parent, "stationSearchField").activeFocus,
                   "A delayed search focus request cannot swallow player shortcuts")
        root.key(Qt.Key_BracketRight)
        root.check(lyrics.syncOffset === 0.05, "Right bracket advances lyric timing by 50 ms")
        root.key(Qt.Key_BracketLeft)
        root.key(Qt.Key_BracketLeft)
        root.check(lyrics.syncOffset === -0.05, "Left bracket delays lyrics by 50 ms")
        root.key(Qt.Key_Backslash)
        root.check(lyrics.syncOffset === 0, "Backslash resets lyric timing")
        root.click(lyricsPill)
        root.check(!root.testedService.lyricsOn && !lyrics.visible, "The Lyrics pill hides timed lyrics")
        root.key(Qt.Key_L)
        root.check(root.testedService.lyricsOn && root.testedService.shouldFetchLyrics, "L restores lyrics")
        root.key(Qt.Key_L)
        root.check(!visualizer.lyricsBelow && !visualizer.clip, "hiding lyrics restores the visualizer")
        var originalArtUrl = root.testedService.artUrl
        root.testedService.applyStatus({ connected: true, artUrl: "" })
        root.check(root.testedBackdrop.silhouetteReady && art.blend === 1,
                   "missing metadata between tracks leaves the backdrop visible")
        root.testedService.applyStatus({ connected: true, title: "Next track", artUrl: originalArtUrl })
        root.testedService.useOmarchyTheme = true
        var frontCover = root.findVisualChild(root.testedBackdrop.parent, "nowPlayingCover")
        root.check(!root.testedBackdrop.silhouetteReady && frontCover.requestedSource === originalArtUrl,
                   "Omarchy mode removes the cover backdrop and keeps the track cover")
        root.checkInputs(root.testedBackdrop.parent, modePicker, visualizer)
        root.key(Qt.Key_W, Qt.MetaModifier)
        root.check(!root.testedPanel.opened && !root.testedService.nativeBackend.shuttingDown,
                   "Super+W closes only the panel, not the playback backend")
        root.check(!root.testedBackdrop.silhouetteReady, "closing releases the backdrop")
        root.testedPanel.open("{}")
        root.check(root.testedPanel.opened, "the bar can reopen a closed player")
        root.key(Qt.Key_Q, Qt.ControlModifier | Qt.ShiftModifier)
        root.check(!root.testedPanel.opened && root.testedService.nativeBackend.shuttingDown,
                   "the focused Quit shortcut stops the plugin instead of closing the shell")
        root.testedPanel.destroy()
        root.testedService.destroy()
        console.log("MICRO_PANDORA_RUNTIME_OK")
      } catch (error) {
        console.error("MICRO_PANDORA_RUNTIME_FAILURE " + error, error.stack)
      }
      stop()
      Qt.quit()
    }
  }
}
