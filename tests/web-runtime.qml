import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

ShellRoot {
  id: root
  property var service
  property var panel
  property var playerWindow
  property string firstCover
  readonly property string coverPath: Quickshell.env("MICRO_PANDORA_WEB_COVER")
  property int phase: 0

  function load(name) {
    let component = Qt.createComponent("file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/" + name + ".qml")
    check(component.status === Component.Ready, component.errorString())
    return component
  }
  function check(ok, detail) { if (!ok) throw new Error(detail) }
  function find(item, name) {
    if (item.objectName === name) return item
    for (const child of item.children) {
      const found = find(child, name)
      if (found) return found
    }
    return null
  }
  component BrowserMedia: QtObject {
    property string dbusName
    property string trackTitle
    property string trackArtist: "Fixture artist"
    property string trackAlbum: ""
    property string trackArtUrl: ""
    property bool isPlaying: true
    property bool stopped: false
    property bool canControl: true
    property bool canPlay: true
    property int playbackState: stopped ? MprisPlaybackState.Stopped : isPlaying ? MprisPlaybackState.Playing : MprisPlaybackState.Paused
    property bool canGoNext: false
    property bool canPause: true
    property bool positionSupported: true
    property bool lengthSupported: true
    property real length: 72
    property real position: 16
    property int plays: 0
    property int stops: 0
    property int skips: 0
    property int pauses: 0
    signal postTrackChanged()
    function pause() { pauses++; stopped = false; isPlaying = false }
    function play() { plays++; stopped = false; isPlaying = true }
    function stop() { stops++; stopped = true; isPlaying = false }
    function next() { skips++ }
  }
  BrowserMedia { id: mine; dbusName: "org.mpris.MediaPlayer2.chromium.instance4567"; trackTitle: "Owned window" }
  BrowserMedia { id: other; dbusName: "org.mpris.MediaPlayer2.chromium.instance45670"; trackTitle: "Other window" }

  Timer {
    id: publishPid
    interval: 800
    onTriggered: Quickshell.execDetached(["touch", Quickshell.env("XDG_RUNTIME_DIR") + "/test-web-pid"])
  }
  Timer {
    id: exportCover
    interval: 600
    onTriggered: Quickshell.execDetached(["cp", Quickshell.env("XDG_RUNTIME_DIR") + "/first-cover.png", root.coverPath])
  }
  Process {
    id: replaceCover
    command: ["cp", Quickshell.env("XDG_RUNTIME_DIR") + "/second-cover.png", root.coverPath]
    onExited: function(code) {
      if (code !== 0) return
      mine.trackTitle = "Second song"
      mine.trackArtist = "Second artist"
      mine.trackAlbum = "Second album"
      mine.position = 0
      mine.postTrackChanged()
    }
  }
  Timer {
    interval: 14000
    running: true
    onTriggered: {
      console.error("MICRO_PANDORA_WEB_RUNTIME_FAILURE timed out in phase " + root.phase)
      Qt.quit()
    }
  }

  Timer {
    interval: 90
    repeat: true
    running: true
    onTriggered: {
      try {
        if (root.phase === 0) {
          root.service = root.load("Service").createObject(null, {players: [other]})
          root.phase++
        } else if (root.phase === 1 && root.service.browserAvailable) {
          root.check(root.service.backendPreference === "auto" && root.service.pithosInstalled && root.service.webMode && !root.service.legacyActive && !root.service.connected,
                     "Automatic uses Pandora even with Pithos installed and ignores unrelated browser audio")
          root.panel = root.load("Panel").createObject(null, {service: root.service})
          root.panel.open("{}")
          root.playerWindow = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem)
          const openButton = root.find(root.playerWindow.contentItem, "connectPlayerButton")
          root.check(openButton && openButton.visible && openButton.enabled, "Fresh player offers Open Pandora")
          openButton.clicked()
          root.service.players = [other, mine]
          publishPid.start()
          root.phase++
        } else if (root.phase === 2 && root.service.webPlayer) {
          mine.trackAlbum = "Fixture album"
          root.check(root.service.webPlayer === mine && root.service.title === mine.trackTitle
                     && root.service.artist === mine.trackArtist && root.service.album === mine.trackAlbum
                     && root.service.positionSeconds === 16 && root.service.lengthSeconds === 72, "Owned metadata")
          const nextButton = root.find(root.playerWindow.contentItem, "playerNextButton")
          root.check(nextButton.visible && !nextButton.enabled, "Skip stays in place while unavailable")
          const volumeSlider = root.find(root.playerWindow.contentItem, "playerVolumeSlider")
          root.check(volumeSlider.visible && !volumeSlider.enabled, "Volume stays in place while no stream is available")
          const playButton = root.find(root.playerWindow.contentItem, "playerPlayButton")
          const stopButton = root.find(root.playerWindow.contentItem, "playerStopButton")
          root.check(playButton.enabled && playButton.tooltipText === "Pause" && stopButton.enabled && stopButton.visible,
                     "Full player offers Pause and Stop during playback")
          playButton.clicked()
          root.check(!mine.isPlaying && mine.pauses === 1 && other.pauses === 0 && playButton.tooltipText === "Play",
                     "Pause affects only the dedicated player and updates its label")
          playButton.clicked()
          stopButton.clicked()
          root.check(mine.plays === 1 && !mine.isPlaying && mine.pauses === 2 && mine.stops === 0 &&
                     other.pauses === 0 && other.stops === 0 && !stopButton.enabled,
                     "Stop silences the owned browser and retains a resumable media session")
          root.service.stopPlayback()
          root.check(mine.pauses === 2 && mine.stops === 0, "Repeated Stop is idempotent")
          playButton.clicked()
          root.check(mine.isPlaying && mine.plays === 2 && other.plays === 0, "Play restarts the stopped player")
          root.service.next()
          root.check(mine.skips === 0, "Skip respects Pandora's current track permission")
          mine.canGoNext = true
          nextButton.clicked()
          root.check(mine.skips === 1 && other.skips === 0, "Site-advertised skip")
          root.service.love()
          root.service.searchPandoraMusic("artist")
          root.check(!root.service.canRate && !root.service.musicSearching && !root.service.account.ready,
                     "No legacy helper on the stock install")
          mine.canPause = false
          root.service.togglePlayback()
          root.check(!root.service.launching && mine.pauses === 2 &&
                     !root.find(root.playerWindow.contentItem, "playerPlayButton").enabled,
                     "Unsupported transport leaves Pandora in the background")
          mine.trackArtUrl = "file://" + encodeURI(root.coverPath)
          exportCover.start()
          root.phase++
        } else if (root.phase === 3 && root.service.artUrl) {
          root.check(root.service.artPalette.accent && root.service.backdropUrl.startsWith("file:"),
                     "Browser artwork provides the same cover, backdrop and palette as native playback")
          const hero = root.find(root.playerWindow.contentItem, "nowPlayingCover")
          if (!hero.hasArtwork) return
          root.check(hero.requestedSource === root.service.artUrl &&
                     root.find(root.playerWindow.contentItem, "windowAlbumBackdrop").backdropSource === root.service.backdropUrl,
                     "The full player renders the cover and backdrop")
          root.firstCover = root.service.artUrl
          replaceCover.running = true
          root.phase++
        } else if (root.phase === 4 && root.service.artUrl && root.service.artUrl !== root.firstCover) {
          root.check(root.service.title === "Second song" && root.service.artist === "Second artist" &&
                     root.service.album === "Second album" && root.service.positionSeconds === 0,
                     "The next track can reuse the exported artwork path")
          root.service.players = [other]
          root.check(!root.service.connected && root.service.title === "" && !root.service.artist &&
                     !root.service.album && !root.service.artUrl && !root.service.backdropUrl,
                     "Browser exit clears metadata and artwork")
          root.service.players = [other, mine]
          mine.isPlaying = true
          mine.canPause = true
          root.service.manifest = {nativeSignInUrl: "https://publisher.example.invalid"}
          root.check(root.service.nativeMode && mine.pauses === 3 && !mine.isPlaying && other.pauses === 0,
                     "Auto pauses only its own playing browser when a native publisher is configured")
          root.panel.close()
          console.log("MICRO_PANDORA_WEB_RUNTIME_OK")
          stop()
          Qt.quit()
        }
      } catch (error) {
        console.error("MICRO_PANDORA_WEB_RUNTIME_FAILURE " + error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
