import QtQuick
import Quickshell
import Quickshell.Services.Mpris

ShellRoot {
  id: root
  property var service
  property var panel
  property int phase: 0
  readonly property bool expectPithos: Quickshell.env("MICRO_PANDORA_EXPECT_PITHOS") === "1"

  component Player: QtObject {
    property string dbusName
    property string trackTitle
    property string trackArtist: "Fixture artist"
    property string trackAlbum: "Fixture album"
    property string trackArtUrl: ""
    property bool isPlaying: true
    property bool canPlay: true
    property bool canPause: true
    property bool canGoNext: true
    property bool canControl: true
    property bool positionSupported: false
    property bool volumeSupported: false
    property int playbackState: isPlaying ? MprisPlaybackState.Playing : MprisPlaybackState.Paused
    property string commands: ""
    signal postTrackChanged()
    function play() { commands += "play "; isPlaying = true }
    function pause() { commands += "pause "; isPlaying = false }
    function stop() { commands += "stop "; isPlaying = false }
    function next() { commands += "next " }
  }
  Player { id: browser; dbusName: "org.mpris.MediaPlayer2.chromium.instance12"; trackTitle: "Browser audio" }
  Player { id: pithos; dbusName: "org.mpris.MediaPlayer2.io.github.Pithos"; trackTitle: "Fixture radio track" }

  function exercisePithos() {
    check(service.legacyActive && service.pithosPlayer === pithos &&
          service.resolveBackend("auto") === "web", "Only an explicit Pithos choice should use Pithos")
    check(panel.currentTab === "stations", "Preserve the requested page while checking playback sources: " + panel.currentTab)
    service.applyStatus({connected: true})
    check(service.title === pithos.trackTitle && service.artist === pithos.trackArtist, "Read Pithos metadata")
    const ipc = Array.from(service.data).find(object => object.target === service.pluginId + ".player")
    check(ipc.pause() === "ok" && ipc.play() === "ok" && ipc.next() === "ok" && ipc.stop() === "ok",
          "Playback IPC accepts controls after migration")
    check(pithos.commands === "pause play next stop " && browser.commands === "",
          "Play, pause, skip and stop must target only Pithos")
    panel.focusAddStation("")
    check(panel.currentTab === "stations" && panel.stationMode === "discover", "Use the local station page")
  }

  function load(name, properties) {
    const type = Qt.createComponent("file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/" + name + ".qml")
    check(type.status === Component.Ready, type.errorString())
    return type.createObject(null, properties)
  }
  function check(ok, detail) { if (!ok) throw new Error(detail) }

  Timer {
    interval: 120
    running: true
    repeat: true
    onTriggered: {
      try {
        if (root.phase === 0) {
          root.service = root.load("Service", {backendPreference: root.expectPithos ? "pithos" : "web", players: root.expectPithos ? [browser, pithos] : [browser]})
          root.panel = root.load("Panel", {service: root.service})
          root.panel.open(root.expectPithos ? JSON.stringify({page: "stations"}) : "{}")
        } else if (root.phase === 1) {
          if (!root.service.backendProbeComplete) return
          if (root.expectPithos) {
            root.exercisePithos()
            root.phase++
            return
          }
          root.check(!root.service.nativeAvailable && !root.service.pithosInstalled &&
                     root.service.unavailableMode, "A desktop without a supported player stays in setup")
          root.check(root.panel.currentTab === "setup", "Opening the player should explain the missing playback source")
          root.panel.focusSearch()
          root.panel.focusAddStation("Fixture radio")
          root.service.togglePlayback()
          root.service.next()
          root.service.stopPlayback()
          root.service.searchPandoraMusic("fixture")
          root.service.createPandoraStation("SF:fixture", true)
          root.service.toggleLove()
          root.service.setVolume(0.4)
          const ipc = Array.from(root.service.data).find(object => object.target === root.service.pluginId + ".player")
          root.check(!!ipc, "The installed player IPC target should exist")
          ipc.openFromLauncher()
          ipc.openSettings()
          ipc.playPause()
          ipc.next()
          ipc.love()
          root.check(root.panel.currentTab === "setup", "Search and station setup should stay inside the player")
          root.check(!root.service.playing && !root.service.musicSearching && !root.service.creatingStation,
                     "Unavailable player actions must not start playback or station jobs")
        } else {
          root.panel.close()
          console.log("MICRO_PANDORA_SETUP_RUNTIME_OK")
          stop()
          Qt.quit()
          return
        }
        root.phase++
      } catch (error) {
        console.error("MICRO_PANDORA_SETUP_RUNTIME_FAILURE", error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
