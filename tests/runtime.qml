import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: root
  property var testedPanel
  property var testedService
  property var testedBackdrop
  property var nativeController
  property var nativeService
  property var nativePanel
  property var nativeContent
  property int nativeStep: 0
  property bool sawPairingCode: false
  property int pandoraBrowserOpens: 0
  property bool sawActivationControls: false
  property string ratedTrackKey: ""

  function component(name, source) {
    var url = "file://" + Quickshell.env(source || "MICRO_PANDORA_TEST_UI") + "/" + name + ".qml"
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

  Timer {
    interval: 80
    running: true
    onTriggered: {
      try {
        var visualizer = root.component("Visualizer").createObject(null, {
          width: 1600, height: 760, centerHeight: 250, protectedWidth: 700, active: false
        })
        root.check(visualizer.modeName === "Spectrum", "initial visualizer")
        for (var name of ["Mirror", "Orbit", "Reactor", "Echo", "Off", "Spectrum"]) {
          visualizer.nextMode()
          root.check(visualizer.modeName === name, "visualizer cycles to " + name)
        }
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
        root.check(risingBand > 0.06 && risingBand < 1 && visualizer.peakLevels[55] === 1,
                   "band attack eases upward with a separate peak marker")
        visualizer.parseFrame("0;".repeat(56))
        visualizer.displayLevels = Array(56).fill(risingBand)
        visualizer.peakLevels = Array(56).fill(1)
        visualizer.settleLevels(0.016)
        root.check(visualizer.displayLevels[55] < risingBand
                   && visualizer.peakLevels[55] > visualizer.displayLevels[55],
                   "peak marker falls more slowly than the band")
        for (var frame = 0; frame < 40; frame++) visualizer.settleLevels(0.05)
        root.check(!visualizer.settling && visualizer.displayLevels[55] === 0.03
                   && visualizer.peakLevels[55] === 0.03,
                   "a quiet spectrum settles and stops requesting frames")
        var quietLevels = visualizer.levels
        visualizer.parseFrame("0;".repeat(56))
        root.check(quietLevels === visualizer.levels, "repeated silence leaves the spectrum settled")
        visualizer.destroy()

        var orbit = root.component("OrbitBands").createObject(null, {
          width: 980, height: 310, playing: true, motionEnabled: false,
          guideColor: "#acf", tones: Array(56).fill(Qt.rgba(0.5, 0.8, 1, 1)),
          levels: Array(56).fill(0.04)
        })
        var floor = orbit.originY
        var east = orbit.point(0, 1, 0)
        var west = orbit.point(Math.PI, 1, 0)
        root.check(east[1] === west[1] && (east[0] + west[0]) / 2 === orbit.originX,
                   "Orbit is level and centered at rest")
        var lowHit = Array(9).fill(0.98).concat(Array(47).fill(0.17))
        orbit.levels = lowHit
        var peakLift = 0
        for (var hitFrame = 0; hitFrame < 23; hitFrame++) {
          orbit.advance(0.016)
          peakLift = Math.max(peakLift, orbit.lift)
        }
        root.check(orbit.beatStrength > 0.75 && Math.abs(orbit.orbitTilt) > 0.1,
                   "bass hits launch a strong ripple and tilt the rings")
        root.check(orbit.phase > 0.5 && peakLift >= 0.5 && orbit.originY < floor - 13,
                   "Orbit turns and lifts on a bass hit")
        east = orbit.point(0.36, 1.2, -25)
        west = orbit.point(Math.PI - 0.36, 1.2, -25)
        root.check(Math.abs(east[1] - west[1]) < 0.001
                   && Math.abs(east[0] + west[0] - 2 * orbit.originX) < 0.001,
                   "a bass hit lifts the two sides equally")
        orbit.levels = Array(56).fill(0.03)
        for (var releaseFrame = 0; releaseFrame < 60; releaseFrame++) orbit.advance(0.016)
        root.check(orbit.lift < peakLift * 0.18, "Orbit settles after the hit")
        root.check(!orbit.moving && !orbit.settling, "Orbit respects reduced motion")
        orbit.resetMotion()
        orbit.levels = lowHit
        orbit.advance(0.016)
        orbit.levels = Array(56).fill(0.03)
        for (var kickGap = 0; kickGap < 11; kickGap++) orbit.advance(0.016)
        orbit.levels = lowHit
        orbit.advance(0.016)
        root.check(orbit.waveAge < 0.06 && orbit.oldWaveAge > 0.30 && orbit.oldWaveAge < 0.60,
                   "a fast second kick launches a new ripple while the first is still visible")
        orbit.resetMotion()
        root.check(orbit.oldWaveAge === 1 && orbit.waveAge === 1,
                   "reset clears both active ripples")
        orbit.destroy()

        var bassHit = Array(10).fill(0.94).concat(Array(46).fill(0.07))
        var quiet = Array(56).fill(0.03)
        var reactor = root.component("ReactorVisualizer").createObject(null, {
          width: 900, height: 260, tones: [], running: true
        })
        reactor.sample(bassHit)
        root.check(reactor.pulseAge < 0.1 && reactor.pulseStrength > 0.7 && reactor.bass > 0.6,
                   "Reactor reacts to the first bass transient")
        reactor.running = false
        root.check(reactor.bass === 0 && reactor.pulseAge === 1, "Reactor idles when playback stops")
        reactor.running = true
        var midsOnly = quiet.slice()
        midsOnly[19] = 0.41
        reactor.sample(midsOnly)
        root.check(reactor.mid > 0.20 && reactor.midAccent > 0.60 && reactor.pulseAge === 1
                   && reactor.bass === 0 && reactor.high === 0,
                   "a midrange transient animates Reactor without bass")
        reactor.running = false
        reactor.running = true
        var trebleOnly = quiet.slice()
        trebleOnly[44] = 0.31
        reactor.sample(trebleOnly)
        root.check(reactor.high > 0.29 && reactor.highAccent > 0.8 && reactor.pulseAge === 1
                   && reactor.bass === 0 && reactor.mid === 0,
                   "a treble transient lights Reactor sparks without bass")
        for (var release = 0; release < 36; release++) reactor.sample(quiet)
        root.check(reactor.high < 0.01 && reactor.highAccent === 0,
                   "Reactor settles after the high notes stop")
        reactor.destroy()

        var echo = root.component("EchoVisualizer").createObject(null, {
          width: 900, height: 260, tones: [], running: true
        })
        echo.sample(quiet)
        echo.sample(bassHit)
        root.check(echo.bass > 0.7 && echo.history.length === 0,
                   "Echo lights up on a transient between history slices")
        for (var sample = 0; sample < 3; sample++) echo.sample(quiet)
        root.check(echo.history.length > 0 && echo.history[0][0] > 0.6,
                   "Echo preserves transients in the next history slice")
        echo.destroy()

        var cover = root.component("CoverTransition").createObject(null, {
          artworkOpacity: 0.43, blend: 0.58
        })
        var combined = cover.incomingOpacity + (1 - cover.incomingOpacity) * cover.outgoingOpacity
        root.check(Math.abs(combined - cover.artworkOpacity) < 0.001,
                   "translucent covers keep the same total opacity during a crossfade")
        cover.destroy()

        var service = root.component("Service").createObject(null)
        function snapshot() {
          return { stations: [{ path: "/jazz", name: "Evening Jazz" },
                              { path: "/dance", name: "Dance" }],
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

        // Privacy / gating: closed panel or disabled lyrics must not query LRCLIB
        service.lyricsPanelVisible = false
        service.lyricsOn = true
        service.applyStatus(Object.assign(snapshot(), { connected: true, title: "Secret Song", artist: "Secret Artist" }))
        root.check(!service.shouldFetchLyrics && service.lyricState === "none",
                   "lyrics lookup stays idle while full player is closed")
        service.lyricsPanelVisible = true
        root.check(service.shouldFetchLyrics && service.lyricState === "loading",
                   "opening the full player initiates lyrics lookup when enabled")
        service.lyricsOn = false
        root.check(!service.shouldFetchLyrics && service.lyricState === "none",
                   "disabling lyrics cancels pending lookup and clears loading state")
        service.lyricsOn = true
        service.lyricsPanelVisible = false

        var parsedLrc = service.parseLyricsLrc("[offset:+500]\n[00:25.00][00:05.00]Chorus line\n[00:10.00]<00:10.00>Word <00:10.50>two\n")
        root.check(parsedLrc.length === 3 && Math.abs(parsedLrc[0].time - 4.5) < 0.001
                   && Math.abs(parsedLrc[1].time - 9.5) < 0.001
                   && parsedLrc[1].text === "Word two"
                   && parsedLrc[1].wordTimes.length === 2
                   && Math.abs(parsedLrc[2].time - 24.5) < 0.001,
                   "LRC parser handles multi-timestamp lines, offset, sorting, and inline word tags")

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

        Style.reduceMotion = true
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
        root.check(sidebar && sidebarToggle && sidebar.width > 0, "station sidebar starts expanded")
        sidebarToggle.clicked()
        root.check(panel.sidebarCollapsed && service.stationSidebarCollapsed && sidebar.width === 0,
                   "the header control hides the sidebar and frees its complete width")
        root.check(sidebarToggle.visible && sidebarToggle.enabled, "the restore control stays available")
        panel.close()
        panel.open("{}")
        root.check(panel.sidebarCollapsed && sidebar.width === 0, "sidebar choice survives a reopening")
        sidebarToggle.clicked()
        root.check(!panel.sidebarCollapsed && sidebar.width > 0, "the header control restores the sidebar")
        panel.selectVisualizer(2)
        root.check(service.visualizerMode === 2, "the picker records the chosen visualizer")
        var picker = root.findVisualChild(content, "visualizerPicker")
        root.check(picker.modes[picker.modes.length - 1] === "Off", "Off is the last picker slot")
        picker.chosen(3)
        var panelVisualizer = root.findVisualChild(content, "playerVisualizer")
        var playButton = root.findVisualChild(content, "playerPlayButton")
        var playCenterX = playButton.mapToItem(panelVisualizer,
          playButton.width / 2, playButton.height / 2).x
        root.check(Math.abs(panelVisualizer.targetCenterX - playCenterX) < 1,
                   "visualizers share the transport center with the station sidebar open")
        var panelOrbit = root.findVisualChild(content, "orbitVisualizer")
        root.check(Math.abs(panelOrbit.mapToItem(panelVisualizer, panelOrbit.originX, 0).x - playCenterX) < 1,
                   "Orbit keeps its own center aligned with the sidebar open")
        service.applyStatus(Object.assign(snapshot(), { connected: true, status: "Playing" }))
        root.check(service.visualizerMode === 4 && panelVisualizer.modeName === "Reactor"
                   && panelVisualizer.visualizing,
                   "the fourth picker slot selects the saved Reactor ID")
        var scene = root.findVisualChild(content, "visualizerScene")
        root.check(Math.abs(scene.x + scene.width / 2 - playCenterX) < 1
                   && scene.x >= -1 && scene.x + scene.width <= panelVisualizer.width + 1,
                   "Reactor and Echo fit around the play control with the sidebar open")
        picker.chosen(4)
        root.check(service.visualizerMode === 5 && panelVisualizer.modeName === "Echo",
                   "the fifth picker slot selects the saved Echo ID")
        picker.chosen(5)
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

        panel.focusSearch()
        panel.stationFilter = "jazz"
        root.check(panel.currentTab === "stations" && panel.stationMode === "library",
                   "search opens library results")
        root.check(panel.keyboardStations.length === 1
                   && panel.keyboardStations[0].path === "/jazz", "keyboard navigation uses filtered results")
        root.check(panel.existingStationByName("Evening Jazz") !== null,
                   "existingStationByName detects library stations")
        panel.focusAddStation("")
        root.check(panel.currentTab === "stations" && panel.stationMode === "discover",
                   "Add station opens Pandora catalog search mode")
        panel.closeSearch()
        root.check(panel.currentTab === "nowplaying", "search returns to now playing")
        var settings = root.component("PlayerSettings").createObject(null, {
          account: service.account, updater: service.updater, service: service,
          foreground: "#eee", muted: "#ccc", accent: "#8cf", accentAlt: "#fba", background: "#203243"
        })
        root.check(settings && !settings.formReady, "sign-in waits for dependency checks")
        root.check(root.findVisualChild(settings, "appUpdates").visible, "Settings includes app updates")
        root.check(root.findVisualChild(settings, "lyricsPrivacyCard").visible,
                   "Settings includes synced lyrics privacy control")
        var albumTheme = root.findVisualChild(settings, "albumThemeOption")
        var omarchyTheme = root.findVisualChild(settings, "omarchyThemeOption")
        root.check(albumTheme.selected && root.testedBackdrop.showArtwork
                   && Qt.colorEqual(panel.background, "#24313b"), "album colors and backdrops are the default")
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
        service.applyStatus({ artPalette: { background: "#804030", accent: "#fa972a" } })
        root.check(Qt.colorEqual(panel.background, "#f2eee5")
                   && Qt.colorEqual(panel.foreground, "#232323")
                   && Qt.colorEqual(panel.accent, "#275a76"),
                   "the player follows live light Omarchy colors across track changes")
        albumTheme.clicked()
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
        root.check(typeof service.updater.install === "undefined"
                   && typeof service.updater.openReleaseNotes === "function",
                   "remote release metadata can only open the release notes")
        settings.togglePlaylist("removed")
        settings.togglePlaylist("protected")
        settings.togglePlaylist("uncertain")
        service.finishPlaylistDeletion(["removed", "protected", "uncertain"], {
          deleted: ["removed", "unrequested", "removed"],
          errors: [{ id: "protected" }], unconfirmed: ["uncertain"]
        })
        root.check(settings.selectedCount === 2 && !settings.isPlaylistSelected("removed")
                   && settings.isPlaylistSelected("protected") && settings.isPlaylistSelected("uncertain")
                   && settings.playlistMessageFailed && settings.playlistMessage.indexOf("Removed 1 playlist.") === 0
                   && settings.playlistMessage.indexOf("Could not confirm 1.") >= 0,
                   "partial deletion counts confirmed requests and keeps unresolved selections")
        service.finishPlaylistDeletion(["uncertain"], null)
        root.check(settings.playlistMessageFailed && settings.isPlaylistSelected("uncertain")
                   && settings.playlistMessage.indexOf("Removed 0 playlists.") === 0,
                   "a lost reply never reports any playlist removed")
        settings.destroy()

        var lyricsStageStandalone = root.component("LyricsStage").createObject(null, {
          width: 800, position: 10, playing: true, active: false
        })
        lyricsStageStandalone.timedLines = [
          { time: 10, text: "2024 日本語", wordTimes: [{ time: 10, text: "2024" }, { time: 10.5, text: "日本語" }] },
          { time: 10, text: "same timestamp" }
        ]
        root.check(lyricsStageStandalone.words.length === 4
                   && lyricsStageStandalone.words[1].time === 10.5
                   && lyricsStageStandalone.words[3].time >= lyricsStageStandalone.words[2].time
                   && lyricsStageStandalone.words.every((word, index, all) =>
                     index === 0 || word.time >= all[index - 1].time)
                   && lyricsStageStandalone.current === 0
                   && lyricsStageStandalone.words[3].text === "timestamp",
                   "LyricsStage handles inline word tags, non-Latin text, and duplicate timestamps")
        lyricsStageStandalone.position = 42
        lyricsStageStandalone.active = true
        root.check(Math.abs(lyricsStageStandalone.smooth - 42) < 0.001,
                   "LyricsStage resyncs clock position when becoming active")
        var smoothBeforeCorrection = lyricsStageStandalone.smooth
        lyricsStageStandalone.position = 42.3
        root.check(Math.abs(lyricsStageStandalone.smooth - smoothBeforeCorrection) < 0.001
                   && lyricsStageStandalone.clockRate > 1
                   && lyricsStageStandalone.clockRate <= 1.03,
                   "LyricsStage corrects normal backend drift without jumping the lyric clock")
        lyricsStageStandalone.advanceClock(0.1)
        root.check(lyricsStageStandalone.smooth > smoothBeforeCorrection
                   && lyricsStageStandalone.smooth < smoothBeforeCorrection + 0.11,
                   "LyricsStage advances the corrected clock continuously between reports")
        lyricsStageStandalone.syncOffset = 1.0
        lyricsStageStandalone.timedLines = [
          { time: 10, text: "a word, last" },
          { time: 18, text: "next line" }
        ]
        var gapWords = lyricsStageStandalone.words
        root.check(gapWords.some(w => w.rest === true && w.text === "♪"),
                   "LyricsStage inserts an instrumental rest marker across long gaps")
        root.check(gapWords[2].time - gapWords[1].time > gapWords[1].time - gapWords[0].time,
                   "LyricsStage gives punctuated words longer beat weight than short articles")
        lyricsStageStandalone.smooth = 9.0
        root.check(lyricsStageStandalone.current >= 0,
                   "LyricsStage applies positive syncOffset to line activation")
        var abusiveLyrics = []
        var abusiveLine = "word ".repeat(100)
        for (var flood = 0; flood < 5000; flood++)
          abusiveLyrics.push({ time: flood, text: abusiveLine })
        lyricsStageStandalone.timedLines = abusiveLyrics
        var boundedTicker = root.findVisualChild(lyricsStageStandalone, "lyricsTicker")
        root.check(lyricsStageStandalone.words.length <= lyricsStageStandalone.maxWords
                   && boundedTicker.children.length < 100,
                   "LyricsStage bounds generated words and virtualizes the rendered ticker")
        var windowLines = []
        for (var lineIndex = 0; lineIndex < 100; lineIndex++)
          windowLines.push({ time: lineIndex, text: "word" })
        lyricsStageStandalone.timedLines = windowLines
        lyricsStageStandalone.syncOffset = 0
        var standaloneTicker = root.findVisualChild(lyricsStageStandalone, "lyricsTicker")
        lyricsStageStandalone.cueSlideDuration = 240
        lyricsStageStandalone.smooth = 27.72 - lyricsStageStandalone.lyricLeadSeconds
        var startX = lyricsStageStandalone.stripOffset
        var previousWord = standaloneTicker.children.find(item => item.wordIndex === 27)
        var nextWord = standaloneTicker.children.find(item => item.wordIndex === 28)
        var nextCenter = nextWord.x + nextWord.width / 2
        root.check(lyricsStageStandalone.current === 27
                   && Math.abs(lyricsStageStandalone.activeWordCenterX
                     - lyricsStageStandalone.scrollAnchorX) < 1
                   && nextCenter - startX > lyricsStageStandalone.scrollAnchorX,
                   "the live word holds the center before the glide")
        lyricsStageStandalone.smooth = 27.88 - lyricsStageStandalone.lyricLeadSeconds
        var middleX = lyricsStageStandalone.stripOffset
        lyricsStageStandalone.smooth = 27.99 - lyricsStageStandalone.lyricLeadSeconds
        var nearingCue = lyricsStageStandalone.stripOffset
        lyricsStageStandalone.smooth = 28.00001 - lyricsStageStandalone.lyricLeadSeconds
        root.check(lyricsStageStandalone.current === 28
                   && startX < middleX && middleX < nearingCue
                   && Math.abs(lyricsStageStandalone.stripOffset - nearingCue) < 2
                   && Math.abs(lyricsStageStandalone.activeWordCenterX
                     - lyricsStageStandalone.scrollAnchorX) < 1
                   && standaloneTicker.children.find(item => item.wordIndex === 27) === previousWord,
                   "the tape moves left into the next cue without popping or dropping its previous delegate")
        lyricsStageStandalone.targetCenterX -= 100
        lyricsStageStandalone.updateTickerScroll()
        root.check(Math.abs(lyricsStageStandalone.activeWordCenterX
                   - lyricsStageStandalone.scrollAnchorX) < 2,
                   "the active word follows an asymmetric play-button anchor")
        lyricsStageStandalone.timedLines = [{ time: 0, text: "One two three four",
          wordTimes: [{ time: 0, text: "One" }, { time: 0, text: "two" },
            { time: 0.32, text: "three" }, { time: 0.48, text: "four" }] }]
        root.check(Math.abs(lyricsStageStandalone.words[1].time - 0.16) < 0.001,
                   "words under one enhanced-LRC tag fill the interval to the next cue")
        var inFastRun = []
        for (var step = 0; step < 5; step++) {
          lyricsStageStandalone.smooth = 0.14 + step * 0.01 - lyricsStageStandalone.lyricLeadSeconds
          inFastRun.push(lyricsStageStandalone.stripOffset)
        }
        root.check(inFastRun.every((x, i) => i === 0 || x > inFastRun[i - 1] + 0.4),
                   "an uninterrupted fast phrase keeps sliding through adjacent cue boundaries")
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
        service.applyStatus(snapshot())
        service.account.missing = ["pithos"]
        service.account.checked = true
        panel.open("{}")
        root.check(panel.currentTab === "setup", "a fresh install opens directly to setup")
        root.testedPanel = panel
        root.testedService = service
        var coverUrl = "file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/../helpers/micro-pandora.png"
        service.applyStatus({ connected: true, artUrl: coverUrl,
          title: "Kush (Main) (feat. Snoop Dogg & Akon) — "
            + "Live from the studio with the original collaborators — ".repeat(8) })
        panel.chooseTab("nowplaying")
        coverCheck.start()
        return
      } catch (error) {
        console.error("MICRO_PANDORA_RUNTIME_FAILURE " + error, error.stack)
      }
      Qt.quit()
    }
  }

  Timer {
    id: coverCheck
    interval: 30
    repeat: true
    property int attempts: 0
    onTriggered: {
      try {
        if (!root.testedBackdrop.silhouetteReady && ++attempts < 100) return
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
        var playButton = root.findVisualChild(root.testedPanel, "playerPlayButton")
        root.testedService.lyricLines = [{ time: 0, text: "First second third" }]
        root.testedService.lyricState = "ready"
        root.check(root.testedPanel.lyricsOn && root.testedService.lyricsKey !== "",
                   "the open full player requests lyrics and shows them by default")
        for (var lyricMode of [0, 1, 2, 3, 4, 5]) {
          root.testedPanel.selectVisualizer(lyricMode)
          root.check(lyrics.visible && visualizer.lyricsBelow && visualizer.clip
                     && Math.abs(lyrics.y - visualizer.y - visualizer.height
                                 - visualizer.anchors.bottomMargin) < 1
                     && lyrics.y + lyrics.height < stage.height,
                     "the lyric row fits directly below the visualizer in every mode")
        }
        if (playButton) {
          root.check(Math.abs(lyrics.targetCenterX
                     - playButton.mapToItem(lyrics, playButton.width / 2, playButton.height / 2).x) < 1,
                     "the lyric anchor follows the actual play-button center")
        } else {
          root.check(Math.abs(lyrics.scrollAnchorX - lyrics.targetCenterX) < 1,
                     "the fallback lyric anchor uses the configured stage coordinate")
        }
        var ticker = root.findVisualChild(lyrics, "lyricsTicker")
        var activeGlow = root.findVisualChild(lyrics, "lyricsActiveWordGlow")
        lyrics.cueSlideDuration = 0
        lyrics.smooth = lyrics.words[1].time - lyrics.lyricLeadSeconds
        lyrics.updateTickerScroll()
        var activeWord = ticker.children.find(item => item.singing)
        var activeLabel = activeWord.children.find(child => child.text !== undefined)
        root.check(activeWord && Math.abs(lyrics.activeWordCenterX - lyrics.scrollAnchorX) < 1,
                   "the active lyric word remains directly over the play-button center")
        root.check(activeLabel && activeLabel.color === lyrics.foreground,
                   "the singing word uses the high contrast theme foreground")
        var cueIndex = lyrics.current
        var cueEnd = lyrics.words[cueIndex + 1].time
        var earlierX = lyrics.stripOffset
        lyrics.smooth = cueEnd - lyrics.lyricLeadSeconds
        lyrics.updateTickerScroll()
        var nextActiveWord = ticker.children.find(item => item.singing)
        root.check(activeWord && nextActiveWord && nextActiveWord.singing && activeGlow.visible
                   && lyrics.current === cueIndex + 1 && lyrics.stripOffset > earlierX
                   && Math.abs(lyrics.activeWordCenterX - lyrics.scrollAnchorX) < 1
                   && Math.abs(activeGlow.x
                     - (lyrics.activeWordCenterX - activeGlow.width / 2)) < 1,
                   "the active word stays centered as the lyrics tape advances left to the next cue")
        root.testedService.lyricsOn = false
        root.check(!visualizer.lyricsBelow && !visualizer.clip, "hiding lyrics restores the visualizer")
        var originalArtUrl = root.testedService.artUrl
        root.testedService.applyStatus({ connected: true, artUrl: "" })
        root.check(root.testedBackdrop.silhouetteReady && art.blend === 1,
                   "missing metadata between tracks leaves the backdrop visible")
        root.testedService.applyStatus({ connected: true, artUrl: originalArtUrl })
        root.testedService.useOmarchyTheme = true
        var frontCover = root.findVisualChild(root.testedBackdrop.parent, "nowPlayingCover")
        root.check(!root.testedBackdrop.silhouetteReady && frontCover.requestedSource === originalArtUrl,
                   "Omarchy mode removes the cover backdrop and keeps the track cover")
        root.testedPanel.close()
        root.check(!root.testedBackdrop.silhouetteReady, "closing releases the backdrop")
        stop()
        root.testedPanel.destroy()
        root.testedService.destroy()
        var fixture = Quickshell.env("MICRO_PANDORA_NATIVE_FIXTURE")
        root.check(fixture, "no native playback fixture configured")
        root.nativeController = root.component("NativePandoraController", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
          signInUrl: "https://sign-in.example.invalid",
          openBrowser: function(url) {
            root.check(url === "https://www.pandora.com/activate?code=FIXTURE1",
                       "sign-in opens Pandora with the activation code filled in")
            root.pandoraBrowserOpens++
          }
        })
        root.nativeController.activationCodeChanged.connect(function() {
          if (root.nativeController.activationCode === "FIXTURE1") root.sawPairingCode = true
        })
        root.nativeService = root.component("Service", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
          nativeBackend: root.nativeController, manifest: { id: "micro-pandora.native-fixture" }
        })
        root.nativePanel = root.component("Panel", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
          service: root.nativeService
        })
        root.nativeService.lyricsOn = false
        root.nativeService.useOmarchyTheme = false
        nativeTest.start()
      } catch (error) {
        console.error("MICRO_PANDORA_RUNTIME_FAILURE " + error, error.stack)
        Qt.quit()
      }
    }
  }

  Timer {
    id: nativeTest
    interval: 30
    repeat: true
    onTriggered: {
      try {
        var player = root.nativeService
        var controller = root.nativeController
        var panel = root.nativePanel
        var next = root.nativeContent ? root.findVisualChild(root.nativeContent, "playerNextButton") : null
        var playPause = root.nativeContent ? root.findVisualChild(root.nativeContent, "playerPlayButton") : null
        var thumbUp = root.nativeContent ? root.findVisualChild(root.nativeContent, "playerThumbUpButton") : null
        var thumbDown = root.nativeContent ? root.findVisualChild(root.nativeContent, "playerThumbDownButton") : null
        var spectrum = root.nativeContent ? root.findVisualChild(root.nativeContent, "playerVisualizer") : null
        if (controller) root.check(!controller.error, controller.error)
        switch (root.nativeStep) {
        case 0:
          if (!controller.ready || controller.restoring) return
          root.check(!player.account.active && player.pithosPlayer === null, "native mode uses no Pithos account or player")
          panel.open("{}")
          for (var window of panel.data) {
            if (window.contentItem && window.title === "Micro-Pandora") root.nativeContent = window.contentItem
          }
          root.check(root.nativeContent && panel.currentTab === "setup", "native player opens to sign-in")
          var signIn = root.findVisualChild(root.nativeContent, "nativeSignInButton")
          root.check(signIn && signIn.visible && signIn.enabled, "sign-in is available without a client secret entry")
          signIn.clicked()
          root.check(controller.pairing, "the sign-in button starts the device flow")
          break
        case 1:
          if (!player.connected) {
            if (controller.activationCode) {
              var code = root.findVisualChild(root.nativeContent, "pandoraActivationCode")
              var open = root.findVisualChild(root.nativeContent, "openPandoraActivationButton")
              root.check(code && code.visible && code.text.indexOf("FIXTURE1") >= 0 && open && open.visible,
                         "the native sign-in screen shows the code and browser button")
              root.sawActivationControls = true
            }
            return
          }
          root.check(root.sawPairingCode && root.sawActivationControls && controller.activationCode === "" && !controller.pairing,
                     "pairing code and browser controls clear after approval")
          root.check(root.pandoraBrowserOpens === 1, "the browser opens once for the sign-in click")
          root.check(player.stations.length === 1 && player.stations[0].name === "Fixture radio", "paired station collection")
          panel.chooseTab("nowplaying")
          panel.selectVisualizer(0)
          panel.playStation(player.stations[0].path)
          break
        case 2:
          if (!player.playing || !player.volumeSupported) return
          if (!spectrum || spectrum.monitor !== "headphones.monitor 100" || !spectrum.levels.some(level => level > 0.1)) return
          root.check(player.title === "Fixture track" && player.artist === "Fixture artist" && player.stationName === "Fixture radio"
                     && player.positionSeconds === 1.25 && player.lengthSeconds === 2, "station metadata and playback progress")
          root.check(controller.snapshot.stations === undefined && player.stations.length === 1,
                     "progress updates retain the station library without retransmitting it")
          var serialized = JSON.stringify(controller.snapshot)
          root.check(serialized.indexOf("fixture-session") < 0 && serialized.indexOf("p-cdn.us") < 0,
                     "snapshot excludes session and stream details")
          root.check(playPause && next && next.enabled, "native track controls available")
          var slider = root.findVisualChild(root.nativeContent, "playerVolumeSlider")
          root.check(slider.enabled && Math.abs(player.volume - 0.7) < 0.001, "the native slider reads its output stream")
          slider.committed(0.35, true)
          slider.committed(0.45, false)
          break
        case 3:
          if (player.volume !== 0.45) return
          root.findVisualChild(root.nativeContent, "playerMuteButton").clicked()
          break
        case 4:
          if (player.volume !== 0) return
          root.check(player.playing, "muting does not pause playback")
          root.findVisualChild(root.nativeContent, "playerMuteButton").clicked()
          break
        case 5:
          if (player.volume !== 0.45) return
          playPause.clicked()
          break
        case 6:
          if (player.status.status !== "Paused") return
          root.check(!player.playing && player.positionSeconds === 1.25 && !spectrum.shouldCapture && !spectrum.monitor,
                     "pause retains playback position and stops the native visualizer capture")
          playPause.clicked()
          break
        case 7:
          if (!player.playing) return
          next.clicked()
          break
        case 8:
          if (!player.playing || player.title !== "Pandora ad" || !player.volumeSupported) return
          if (spectrum.monitor !== "headphones.monitor 101" || !spectrum.levels.some(level => level > 0.1)) return
          root.check(player.volume === 0.45, "the chosen volume follows the next playback stream")
          root.check(!next.enabled && !thumbUp.enabled && !thumbDown.enabled, "ads cannot be skipped or rated")
          panel.selectVisualizer(3)
          root.check(!spectrum.shouldCapture && !spectrum.monitor, "Off releases the native visualizer capture")
          panel.focusAddStation("discard this search")
          player.clearMusicSearch()
          panel.focusAddStation("expected failure")
          break
        case 9:
          if (player.musicSearching) return
          root.check(player.musicSearchResults.length === 0 && player.musicSearchError === "Pandora rejected this fixture search.",
                     "the newest search reports its own error and drops discarded results")
          root.check(player.stations.length === 1 && player.playing && player.title === "Pandora ad",
                     "searching leaves the station collection and playback alone")
          panel.focusAddStation("fixture jazz")
          break
        case 10:
          if (player.musicSearching) return
          root.check(player.musicSearchError === "" && player.musicSearchResults.length === 2,
                     "a successful retry populates both station results")
          root.check(player.musicSearchResults[0].title === "<b>Fixture station</b>", "station titles survive as plain text")
          var results = root.findVisualChild(root.nativeContent, "discoverResultsList")
          var firstRow = results.itemAtIndex(0)
          if (!firstRow) return
          var add = root.findVisualChild(firstRow, "discoverAddStationButton")
          root.check(add && add.visible && add.enabled, "the search row offers Add station")
          add.clicked()
          root.check(player.creatingStation, "the Add station button requests native station creation")
          break
        case 11:
          if (player.creatingStation || !player.playing || player.title === "Pandora ad") return
          var backdrop = root.findVisualChild(root.nativeContent, "windowAlbumBackdrop")
          if (!player.artUrl || !backdrop.silhouetteReady) return
          root.check(player.createStationError === "" && player.stationPath === "ST:0:451"
                     && player.title === "New fixture track" && player.stationName === "New fixture radio",
                     "the new station starts and refreshes its library name")
          root.check(player.album === "Fixture release" && player.artUrl.startsWith("file://")
                     && player.backdropUrl.startsWith("file://") && player.artPalette.background,
                     "native artwork reaches the player with its album title and local theme assets")
          player.useOmarchyTheme = true
          var cover = root.findVisualChild(root.nativeContent, "nowPlayingCover")
          root.check(!backdrop.silhouetteReady && cover.requestedSource === player.artUrl,
                     "Omarchy theme mode keeps the native album cover while clearing its backdrop")
          root.check(player.stations.length === 2 && player.stations[1].factoryId === "SF:0:451",
                     "the new station reaches the library with its own factory ID")
          root.check(panel.existingStationByName("<b>Fixture station</b>", "SF:0:451").path === "ST:0:451"
                     && panel.existingStationByName("<b>Fixture station</b>", "SF:0:452") === null,
                     "an unrelated factory with the same name remains addable")
          root.check(thumbUp.enabled && thumbDown.enabled, "rateable tracks offer both buttons")
          root.ratedTrackKey = player.status.trackId
          thumbUp.clicked()
          break
        case 12:
          if (!player.loved) return
          root.check(player.playing && player.status.trackId === root.ratedTrackKey,
                     "a thumbs-up updates the rating without restarting the song")
          thumbUp.clicked()
          break
        case 13:
          if (player.loved) return
          thumbDown.clicked()
          break
        case 14:
          if (!player.playing || player.title !== "Follow-on fixture track") return
          root.check(!player.artUrl && !player.backdropUrl && !player.artPalette.background,
                     "a track without artwork clears the previous native cover metadata")
          root.check(player.canRate && player.status.trackId !== root.ratedTrackKey,
                     "thumbs-down follows the next track from the provider")
          controller.rate(root.ratedTrackKey, "UP")
          thumbDown.clicked()
          break
        case 15:
          if (!player.thumbedDown) return
          root.check(player.playing && !player.loved && player.title === "Follow-on fixture track",
                     "a stale click leaves the next track alone and a current rating can succeed")
          thumbDown.clicked()
          break
        case 16:
          if (player.thumbedDown) return
          root.check(player.pinsState === "ok" && player.pinnedStations.length === 0 && player.pinnedRaw.length === 1,
                     "legacy pins are retained without appearing in the native library")
          player.togglePin(player.stations[1])
          root.check(player.isPinned("ST:0:451"), "pinning updates the native library immediately")
          break
        case 17:
          if (player.pinnedRaw.length !== 2) return
          player.stopAndQuit()
          break
        case 18:
          if (player.playing || player.hasMedia) return
          root.check(player.connected && player.stations.length === 2, "stop preserves the paired station collection")
          root.check(!player.volumeSupported, "volume controls require an active native stream")
          panel.close()
          root.nativePanel.destroy()
          root.nativeService.destroy()
          root.nativeContent = null
          break
        case 19:
          root.nativeService = root.component("Service", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
            nativeBackend: controller, manifest: { id: "micro-pandora.native-reload-fixture" }
          })
          break
        case 20:
          if (player.pinsState !== "ok") return
          root.check(player.stations.length === 2 && player.connected,
                     "a service reload restores the cached station library between progress updates")
          root.check(player.pinnedStations.length === 1 && player.isPinned("ST:0:451"),
                     "the native service reloads its pin from disk")
          player.togglePin(player.stations[1])
          break
        case 21:
          if (player.pinnedRaw.length !== 1) return
          root.check(player.pinnedStations.length === 0 && player.pinnedRaw[0] === "/io/github/Pithos/PlaylistId/5",
                     "unpinning a native station leaves a legacy pin untouched")
          root.nativeService.destroy()
          root.nativeController.destroy()
          root.nativeController = null
          break
        case 22:
          root.nativeService = root.component("Service", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
            manifest: JSON.parse(Quickshell.env("MICRO_PANDORA_NATIVE_MANIFEST"))
          })
          break
        case 23:
          if (player.nativeBackend) root.check(!player.nativeBackend.error, player.nativeBackend.error)
          if (!player.nativeBackend || !player.nativeBackend.ready || !player.connected) return
          root.check(!player.account.active && player.nativeBackend.signInUrl === "https://sign-in.example.invalid",
                     "the configured service starts the native helper with Pithos setup disabled")
          root.check(player.nativeBackend.resumeAllowed && player.stations.length === 1,
                     "the restarted native helper restores the saved session and loads stations")
          root.nativePanel = root.component("Panel", "MICRO_PANDORA_NATIVE_UI").createObject(null, { service: player })
          root.nativePanel.open(JSON.stringify({ page: "setup" }))
          for (var setupWindow of root.nativePanel.data) {
            if (setupWindow.contentItem && setupWindow.title === "Micro-Pandora") root.nativeContent = setupWindow.contentItem
          }
          var signOut = root.findVisualChild(root.nativeContent, "nativeSignOutButton")
          root.check(signOut && signOut.visible && signOut.enabled, "a restored session offers Sign out in Settings")
          signOut.clicked()
          break
        case 24:
          if (player.connected || player.nativeBackend.signingOut) return
          root.check(player.stations.length === 0 && !player.nativeBackend.resumeAllowed,
                     "sign-out clears the current account and disables automatic restoration")
          root.nativePanel.close()
          root.nativePanel.destroy()
          root.nativeService.destroy()
          root.nativeContent = null
          break
        case 25:
          root.nativeService = root.component("Service", "MICRO_PANDORA_NATIVE_UI").createObject(null, {
            manifest: JSON.parse(Quickshell.env("MICRO_PANDORA_NATIVE_MANIFEST"))
          })
          break
        case 26:
          if (!player.nativeBackend || !player.nativeBackend.ready) return
          root.check(!player.connected && !player.nativeBackend.resumeAllowed && !player.nativeBackend.restoring,
                     "the player stays signed out after restarting the configured backend")
          stop()
          root.nativeService.destroy()
          console.log("MICRO_PANDORA_RUNTIME_OK")
          Qt.quit()
          break
        }
        root.nativeStep++
      } catch (error) {
        console.error("MICRO_PANDORA_RUNTIME_FAILURE " + error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
