import QtQuick
import Quickshell

// Each stage runs in a fresh Quickshell process. Only the player survives.
ShellRoot {
  id: root
  property var service
  property int step: 0
  readonly property string stage: Quickshell.env("MICRO_PANDORA_RELOAD")
  readonly property string stream: Quickshell.env("MICRO_PANDORA_PREVIOUS_STREAM")

  Component.onCompleted: {
    const type = Qt.createComponent("file://" + Quickshell.env("MICRO_PANDORA_TEST_UI") + "/Service.qml")
    if (type.status !== Component.Ready) throw new Error(type.errorString())
    service = type.createObject(null)
    service.updater.automaticChecks = false
    service.lyricsOn = false
  }

  function check(ok, message) {
    if (!ok) throw new Error(message)
  }

  Timer {
    interval: 50
    running: true
    repeat: true
    onTriggered: {
      try {
        const p = root.service.nativeBackend
        if (!p || !p.ready || p.restoring || p.pairing || p.signingOut) return
        root.check(!p.error, p.error)
        const s = p.snapshot
        if (!s.status) return
        if (root.stage === "start") {
          if (root.step === 0) {
            root.check(p.login("listener@example.invalid", "fixture-password"), "Login failed")
            root.step++
            return
          }
          if (root.step === 1) {
            root.check(p.play(root.service.stations[0].path), "Station unavailable")
            root.step++
            return
          }
          if (s.status !== "Playing" || !s.artUrl || s.positionMs < 250 || !s.volumeSupported) return
          console.log("STREAM", s.audioStream, "POSITION", s.positionMs)
        } else if (root.stage === "paused" && root.step === 2) {
          if (s.status !== "Stopped" || s.trackId) return
        } else if (root.stage === "playing" || root.stage === "paused") {
          root.check(s.connected && s.title === "Fixture song" && s.audioStream === root.stream,
                     "Shell restart replaced the audio stream or lost sign-in")
          if (root.step === 0) {
            root.check(s.artUrl && root.service.stations[0].name === "Fixture radio" && s.volumeSupported,
                       "Reconnect omitted artwork, stations or volume")
            if (root.stage === "playing") {
              root.check(s.status === "Playing" && s.positionMs >= Number(Quickshell.env("MICRO_PANDORA_PREVIOUS_POSITION")) + 3500,
                         "The song did not advance while the shell was down")
              p.pause()
            } else {
              root.check(s.status === "Paused", "Reload resumed a paused song")
              p.resume()
            }
            root.step++
            return
          }
          if (root.stage === "playing") {
            if (s.status !== "Paused") return
          } else {
            if (s.status !== "Playing") return
            p.stop()
            root.step++
            return
          }
        } else if (root.stage === "stopped") {
          if (root.step === 0) {
            root.check(s.connected && s.status === "Stopped" && !s.trackId && s.stationPath === root.service.stations[0].path,
                       "Reload lost the stopped station or restarted playback")
            p.signOut()
            root.step++
            return
          }
          root.check(!s.connected && !s.audioStream, "Sign-out did not release the stream")
        }
        console.log("MICRO_PANDORA_RELOAD_OK", root.stage)
      } catch (error) {
        console.error("MICRO_PANDORA_RELOAD_FAILED", root.stage, error, error.stack)
      }
      stop()
      Qt.quit()
    }
  }
}
