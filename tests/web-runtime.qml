import QtQuick
import Quickshell

ShellRoot {
  id: root
  property var service
  property var panel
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
    property bool canTogglePlaying: true
    property bool canGoNext: false
    property bool canPause: true
    property bool positionSupported: true
    property bool lengthSupported: true
    property real length: 72
    property real position: 16
    property int toggles: 0
    property int skips: 0
    property int pauses: 0
    function pause() { pauses++; isPlaying = false }
    function togglePlaying() { toggles++; isPlaying = !isPlaying }
    function next() { skips++ }
  }
  BrowserMedia { id: mine; dbusName: "org.mpris.MediaPlayer2.chromium.instance4567"; trackTitle: "Owned window" }
  BrowserMedia { id: other; dbusName: "org.mpris.MediaPlayer2.chromium.instance45670"; trackTitle: "Other window" }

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
          root.check(root.service.webMode && !root.service.legacyActive && !root.service.connected,
                     "Fresh install chose web and ignored another browser")
          root.panel = root.load("Panel").createObject(null, {service: root.service})
          root.panel.open("{}")
          const window = Array.from(root.panel.data).find(item => item.title === "Micro-Pandora" && item.contentItem)
          const openButton = root.find(window.contentItem, "connectPlayerButton")
          root.check(openButton && openButton.visible && openButton.enabled, "Fresh player offers Open Pandora")
          openButton.clicked()
          root.phase++
        } else if (root.phase === 2 && root.service.webPid === 4567) {
          root.service.players = [other, mine]
          root.check(root.service.webPlayer === mine && root.service.title === mine.trackTitle
                     && root.service.positionSeconds === 16 && root.service.lengthSeconds === 72, "Owned metadata")
          root.service.togglePlayback()
          root.service.next()
          root.check(mine.toggles === 1 && mine.skips === 0 && other.toggles === 0, "Scoped transport")
          mine.canGoNext = true
          root.service.next()
          root.check(mine.skips === 1 && other.skips === 0, "Site-advertised skip")
          root.service.love()
          root.service.searchPandoraMusic("artist")
          root.check(!root.service.canRate && !root.service.musicSearching && !root.service.account.ready,
                     "No legacy helper on the stock install")
          root.service.players = [other]
          root.check(!root.service.connected && root.service.title === "", "Browser exit clears metadata")
          root.service.players = [other, mine]
          mine.isPlaying = true
          root.service.manifest = {nativeSignInUrl: "https://publisher.example.invalid"}
          root.check(root.service.nativeMode && mine.pauses === 1 && !mine.isPlaying && other.pauses === 0,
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
