import QtQuick
import QtTest
import Quickshell

ShellRoot {
  id: root
  property var widget
  property var realPlayer
  TestEvent { id: pointer }

  QtObject {
    id: service
    property bool connected: true
    property bool canRate: true
    property var status: ({})
    property bool loved: false
    property bool thumbedDown: false
    property string lastError: ""
    function toggleLove() { loved = !loved }
    function ban() { thumbedDown = !thumbedDown }
    function openFullPlayer(screen, page) { actions += (page || "full") + " " }
    function stopAndQuit() { actions += "quit " }
    property bool playing: true
    property bool hasMedia: true
    property bool canTogglePlayback: true
    property bool canStop: hasMedia
    property bool canSnooze: hasMedia
    property bool canGoNext: hasMedia
    property bool volumeSupported: true
    property real volume: 0.65
    property bool deferVolume: false
    property string actions: ""
    property var orderedStations: [{name: "Jazz", path: "ST:1"}, {name: "Soul", path: "ST:2"}]
    property int pinCount: 1
    function activateStation(path) { actions += path; title = "Picked track"; playing = true }
    property string title: "Mini fixture"
    property string artist: "Fixture artist"
    property string album: "Fixture album"
    property string stationName: "Fixture station"
    property string artUrl: ""
    property int maxBarTextWidth: 240
    property bool scrollBarText: false
    property real lengthSeconds: 120
    property real positionSeconds: 25
    function togglePlayback() { actions += "toggle "; playing = !playing; hasMedia = true }
    function play() { actions += "play "; playing = true; hasMedia = true }
    function pause() { actions += "pause "; playing = false }
    function adjustVolume(delta) { setVolume(volume + delta) }
    function next() { actions += "next " }
    function snooze() { actions += "snooze " }
    function stopPlayback() { actions += "stop "; playing = false; hasMedia = false }
    function setVolume(value) { if (!deferVolume) volume = value }
    function applySettings(settings) {}
    function registerPlayerSurface(surface) {}
    function unregisterPlayerSurface(surface) {}
  }

  QtObject {
    id: bar
    property QtObject shell: QtObject {
      property bool directAccess: true
      property string page: ""
      function serviceFor(name) { return directAccess ? service : null }
      function summon(name, payload) { page = JSON.parse(payload).page || "nowplaying" }
    }
    property bool vertical: false
    property int barSize: 32
    property string position: "top"
    property color foreground: "white"
    property color barForeground: foreground
    property color background: "#202020"
    property bool foregroundAnimationEnabled: false
    property string fontFamily: "Sans"
    property var activePopout: null
    function requestPopout(owner) { activePopout = owner }
    function releasePopout(owner) { activePopout = null }
    function showTooltip(owner, text) {}
    function hideTooltip(owner) {}
  }

  FloatingWindow {
    id: barWindow
    implicitWidth: 640
    implicitHeight: 32
    visible: true
  }

  function check(ok, message) { if (!ok) throw new Error(message) }
  function createPlayer() {
    const ui = Quickshell.env("MICRO_PANDORA_SERVICE_UI") || Quickshell.env("MICRO_PANDORA_TEST_UI")
    const type = Qt.createComponent("file://" + ui + "/Service.qml")
    check(type.status === Component.Ready, type.errorString())
    realPlayer = type.createObject(null, {shell: bar.shell})
    check(realPlayer && realPlayer.miniSurface("") === widget, "Attach the existing widget")
    realPlayer.updater.automaticChecks = false
  }
  function find(item, predicate) {
    if (predicate(item)) return item
    for (const child of item.children) {
      const match = find(child, predicate)
      if (match) return match
    }
    return null
  }
  function click(item, button = Qt.LeftButton) {
    check(pointer.mouseClick(item, item.width / 2, item.height / 2, button, Qt.NoModifier, 0),
          "Could not send pointer click to " + item.objectName)
  }

  Component.onCompleted: {
    const ui = Quickshell.env("MICRO_PANDORA_BAR_UI") || Quickshell.env("MICRO_PANDORA_TEST_UI")
    const component = Qt.createComponent("file://" + ui + "/BarWidget.qml")
    check(component.status === Component.Ready, component.errorString())
    widget = component.createObject(barWindow.contentItem, {bar: bar, width: 180, height: 32})
    check(widget !== null, component.errorString())
    widget.open()
  }

  Timer {
    running: true
    interval: 500
    onTriggered: {
      try {
        const panel = Array.from(root.widget.data).find(child => child.owner === root.widget && child.focusTarget)
        root.check(panel && panel.open && panel.visible, "The bar widget did not open its KeyboardPanel")
        const content = panel.focusTarget
        const [play, snooze, next] = ["miniPlayButton", "miniSnoozeButton", "miniNextButton"].map(
          name => root.find(content, item => item.objectName === name))
        const mute = root.find(content, item => item.tooltipText === "Mute")
        const volume = root.find(content, item => item.Accessible.name === "Volume")
        const love = root.find(content, item => item.tooltipText && item.tooltipText.indexOf("Thumbs up") === 0)
        const ban = root.find(content, item => item.tooltipText && item.tooltipText.startsWith("Thumbs down"))
        const settings = root.find(content, item => item.tooltipText === "Pandora preferences")
        const expand = root.find(content, item => item.tooltipText && item.tooltipText.startsWith("Open full player"))
        const close = root.find(content, item => item.objectName === "miniQuitPlayer")
        for (const button of [play, snooze, next, love, ban, mute, volume, settings, expand, close])
          root.check(button && button.visible && button.enabled && button.width > 0 && button.height > 0,
                     "Missing or hidden mini player control")
        root.check(Math.abs(play.mapToItem(content, play.width / 2, 0).x - content.width / 2) < 1,
                   "Mini play button is centered horizontally inside the mini player")
        root.check(love.mapToItem(content, love.width, 0).x <= content.width,
                   "Right-side mini transport controls fit inside the card")
        root.check(ban.mapToItem(snooze, ban.width, 0).x <= 0 && snooze.mapToItem(play, snooze.width, 0).x <= 0
                   && play.mapToItem(next, play.width, 0).x <= 0 && next.mapToItem(love, next.width, 0).x <= 0,
                   "Transport buttons overlap or have changed order")
        root.check(play.tooltipText === "Pause", "Playing track should offer Pause")
        root.check(snooze.tooltipText === "Snooze (Tired of this song)" && next.tooltipText === "Skip forward",
                   "Name Snooze separately from ratings and skipping")
        root.check(!root.find(content, item => /^(miniPrev|miniPrevious)/i.test(item.objectName)),
                   "Pandora does not expose Previous")
        if (!content.activeFocus && interval === 500) {
          content.Window.window.requestActivate()
          content.forceActiveFocus()
          interval = 100
          restart()
          return
        }
        root.check(content.activeFocus, "Mini player did not receive keyboard focus")
        for (const key of [Qt.Key_MediaPause, Qt.Key_MediaPlay, Qt.Key_MediaTogglePlayPause,
                           Qt.Key_MediaNext, Qt.Key_MediaStop, Qt.Key_MediaNext, Qt.Key_MediaPlay])
          root.check(pointer.keyClick(key, Qt.NoModifier, 0), "Could not send media key " + key)
        root.check(service.actions === "pause play toggle next stop play " && service.playing,
                   "Mini media controls or disabled Next failed: " + service.actions)
        service.actions = ""
        service.canRate = false
        service.canGoNext = false
        root.check(!ban.enabled && !love.enabled && !next.enabled && snooze.enabled && play.enabled,
                   "Ratings and skip must be gated independently from Snooze")
        for (const button of [ban, love, next, snooze]) root.click(button)
        root.check(service.actions === "snooze " && !service.loved && !service.thumbedDown,
                   "Only the enabled Snooze may dispatch; it must not send a rating or skip")
        service.actions = ""
        service.canRate = true
        service.canGoNext = Qt.binding(() => service.hasMedia)
        service.canSnooze = false
        root.check(!snooze.enabled && ban.enabled && love.enabled && next.enabled,
                   "An unsupported Snooze does not disable ratings or next")
        root.click(snooze)
        root.check(service.actions === "" && !service.thumbedDown, "Disabled Snooze must do nothing")
        service.canSnooze = Qt.binding(() => service.hasMedia)
        pointer.keyClick(Qt.Key_VolumeUp, Qt.NoModifier, 0)
        root.check(Math.abs(service.volume - 0.7) < 0.001, "Mini volume key should move one step")
        pointer.keyClick(Qt.Key_VolumeDown, Qt.NoModifier, 0)
        pointer.keyClick(Qt.Key_VolumeMute, Qt.NoModifier, 0)
        root.check(service.volume === 0, "Mini volume key did not mute")
        pointer.keyClick(Qt.Key_VolumeMute, Qt.NoModifier, 0)
        root.check(service.volume === 0.65, "Mini volume key did not restore volume")
        root.click(love)
        root.check(service.loved && love.tooltipText === "Remove thumbs up", "Mini thumbs up")
        root.click(love)
        root.click(ban)
        root.check(!service.loved && service.thumbedDown, "Mini thumbs down")
        root.click(ban)
        root.check(!service.thumbedDown, "Remove mini thumbs down")
        root.click(play)
        root.check(play.tooltipText === "Play", "Paused track should offer Play")
        root.click(next)
        root.click(snooze)
        pointer.keyClick(Qt.Key_MediaStop, Qt.NoModifier, 0)
        root.check(service.actions === "toggle next snooze stop " && root.widget.opened, "Incorrect mini transport action")
        root.check(play.enabled && !snooze.enabled && !next.enabled, "Stopped transport capabilities")
        root.click(snooze)
        root.click(next)
        root.click(play)
        service.canTogglePlayback = false
        root.check(!play.enabled, "Play capability should disable its button")
        root.click(play)
        root.check(service.actions === "toggle next snooze stop toggle ", "Disabled controls dispatched an action")
        root.click(mute)
        root.check(service.volume === 0 && mute.tooltipText === "Unmute", "Mute did not silence the stream")
        root.click(mute)
        root.check(service.volume === 0.65, "Unmute did not restore the previous level")
        root.click(volume)
        root.check(Math.abs(service.volume - 0.5) < 0.05, "Volume slider did not set the stream level")
        const level = service.volume
        root.click(mute)
        root.check(service.volume === 0 && volume.value === 0 && mute.tooltipText === "Unmute",
                   "Muting immediately after a slider adjustment must clear the old level")
        root.click(mute)
        root.check(volume.value === level, "Unmute must restore the adjusted level")
        root.check(volume.Accessible.role === Accessible.Slider, "Volume must expose a slider")
        volume.Accessible.increaseAction()
        root.check(Math.abs(service.volume - (level + volume.step)) < 0.001,
                   "Accessible volume increase must use one slider step")
        volume.Accessible.decreaseAction()
        root.check(Math.abs(service.volume - level) < 0.001, "Accessible volume decrease did not restore level")
        service.deferVolume = true
        volume.released(0.623)
        root.check(volume.awaitingFeedback && volume.value === 0.623, "Missing preview before audio acknowledgement")
        service.volume = 0.62
        root.check(!volume.awaitingFeedback, "Rounded audio acknowledgement should end the preview")
        service.volume = level
        volume.released(0.72)
        service.volumeSupported = false
        service.deferVolume = false
        root.check(!volume.awaitingFeedback && volume.value === level, "Disconnected slider kept a stale preview")
        root.check(!mute.enabled && !volume.enabled, "Unsupported volume must disable both controls")
        volume.Accessible.increaseAction()
        root.check(Math.abs(service.volume - level) < 0.001, "Disabled slider changed the volume")
        service.actions = ""
        root.click(settings)
        root.click(expand)
        root.widget.wheelNext(120)
        root.widget.wheelNext(-120)
        root.check(pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0), "Could not send Escape")
        root.check(service.actions === "setup full next " && !root.widget.opened,
                   "Escape must dismiss the mini player without quitting")
        root.widget.open()
        root.click(close)
        root.check(service.actions === "setup full next quit " && !root.widget.opened,
                   "The mini player X must quit, not just dismiss")
        service.actions = ""
        service.canTogglePlayback = true
        root.click(root.widget, Qt.MiddleButton)
        root.click(root.widget, Qt.RightButton)
        root.check(service.actions === "toggle full ", "Middle and right bar clicks")
        root.click(root.widget)
        root.check(root.widget.opened, "Left click opens mini player")
        root.click(root.widget)
        root.check(!root.widget.opened, "Left click dismisses mini player")
        root.widget.settings = {showMiniPlayer: "Off"}
        root.click(root.widget)
        root.check(!root.widget.opened && service.actions === "toggle full full ", "Mini player opt-out")
        root.widget.settings = {}
        service.title = ""
        service.actions = ""
        root.widget.open()
        stationTest.start()
        return
      } catch (error) {
        console.error("MICRO_PANDORA_MINI_TRANSPORT_FAILURE", error, error.stack)
        Qt.quit()
      }
    }
  }

  Timer {
    id: stationTest
    interval: 250
    onTriggered: {
      try {
        const panel = Array.from(root.widget.data).find(child => child.owner === root.widget && child.focusTarget)
        const grid = root.find(panel.focusTarget, item => item.objectName === "miniStations")
        const play = root.find(panel.focusTarget, item => item.objectName === "miniPlayButton")
        root.check(grid.visible && grid.count === 2 && !play.visible, "Idle mini shows station choices")
        root.click(grid.itemAtIndex(1))
        root.check(service.actions === "ST:2" && play.visible && !grid.visible && root.widget.opened,
                   "Select a station without leaving the mini player")
        root.widget.close()
        bar.shell.directAccess = false
        root.widget.settings = {}
        root.widget.open()
        scopedBarTest.start()
        return
      } catch (error) {
        console.error("MICRO_PANDORA_MINI_TRANSPORT_FAILURE", error, error.stack)
      }
      Qt.quit()
    }
  }

  Timer {
    id: scopedBarTest
    interval: 250
    repeat: true
    property int step: 0
    onTriggered: {
      try {
        const popup = Array.from(root.widget.data).find(child => child.owner === root.widget && child.focusTarget)
        const signIn = root.find(popup.focusTarget, item => item.objectName === "miniConnectButton")
        const gear = root.find(popup.focusTarget, item => item.tooltipText === "Pandora preferences")
        if (step === 0) {
          root.check(!root.widget.pandora, "Replacement bar starts before the playback service")
          root.check(signIn.visible && !popup.sessionPending
                     && signIn.text === "Open full player",
                     "A missing player offers the full player without a false connection state")
          root.click(gear)
          root.check(bar.shell.page === "setup" && !root.widget.opened, "Open settings during service startup")
          root.createPlayer()
          root.widget.open()
        } else if (step === 1) {
          if (!root.realPlayer.nativeBackend.ready || root.realPlayer.nativeBackend.restoring) return
          root.check(signIn.visible && signIn.enabled, "Offer sign-in while disconnected")
          bar.shell.page = ""
          root.click(signIn)
          root.check(bar.shell.page === "setup" && !root.widget.opened, "Sign-in opens the account panel")
          root.realPlayer.applyStatus({connected: true, status: "Playing", title: "Shared track", artist: "Shared artist"})
          root.widget.open()
        } else if (step === 2) {
          const play = root.find(popup.focusTarget, item => item.objectName === "miniPlayButton")
          root.check(!signIn.visible && play.tooltipText === "Pause" && root.widget.barText === "Shared track",
                     "Show the active track on a bar without service lookup")
          root.realPlayer.applyStatus({connected: true, status: "Paused", title: "Next track"})
          root.check(play.tooltipText === "Play" && root.widget.barText === "Next track", "Follow full-player changes")
          const host = bar.shell
          bar.shell = null
          root.check(root.widget.barText === "Next track" && !signIn.visible, "Keep the track during bar reinjection")
          bar.shell = host
          root.realPlayer.destroy()
        } else if (step === 3) {
          root.check(!root.widget.pandora && !popup.sessionPending && signIn.visible
                     && signIn.text === "Open full player",
                     "A missing player offers a useful fallback during service reload")
          root.createPlayer()
        } else {
          if (!root.realPlayer.nativeBackend.ready || root.realPlayer.nativeBackend.restoring) return
          root.realPlayer.applyStatus({connected: true, status: "Playing", title: "Restored track"})
          root.check(!signIn.visible && popup.connected && root.widget.barText === "Restored track",
                     "Reconnect the open mini player after service reload")
          bar.shell.page = ""
          root.click(gear)
          root.check(bar.shell.page === "setup" && !root.widget.opened, "Open settings while signed in")
          console.log("MICRO_PANDORA_MINI_TRANSPORT_OK")
          stop()
          Qt.quit()
        }
        step++
      } catch (error) {
        console.error("MICRO_PANDORA_MINI_TRANSPORT_FAILURE", error, error.stack)
        stop()
        Qt.quit()
      }
    }
  }
}
