pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons

Item {
  id: root
  objectName: "echoVisualizer"

  required property var tones
  required property bool running

  readonly property int bands: 10
  readonly property int depth: 7
  // Cava emits 60 frames/s. Sample every fourth frame for the history.
  readonly property int framesPerSlice: 4
  property int framesToSlice: 0
  property real progress: 1
  property var history: []

  onRunningChanged: {
    advance.stop()
    history = []
    progress = 1
    framesToSlice = 0
  }

  function sample(levels) {
    if (!running || !levels.length) return
    if (framesToSlice > 0) {
      framesToSlice--
      return
    }
    framesToSlice = framesPerSlice - 1
    const slice = []
    let audible = false
    for (let band = 0; band < bands; ++band) {
      const from = Math.floor(band * levels.length / bands)
      const to = Math.max(from + 1, Math.floor((band + 1) * levels.length / bands))
      let peak = 0
      for (let i = from; i < to; ++i)
        peak = Math.max(peak, levels[i])
      const signal = Math.max(0, (peak - 0.07) / 0.93)
      slice.push(signal)
      audible = audible || signal > 0.025
    }

    if (!audible && !history.length) return
    const next = [audible ? slice : null].concat(history.slice(0, depth - 1))
    if (next.some(row => row !== null)) {
      history = next
      advance.stop()
      progress = 0
      advance.start()
    } else {
      history = []
      advance.stop()
      progress = 1
    }
  }

  function tone(band) {
    return tones.length ? tones[Math.min(tones.length - 1, Math.floor(band * tones.length / bands))]
      : Commons.Color.accent
  }

  NumberAnimation {
    id: advance
    target: root
    property: "progress"
    from: 0
    to: 1
    duration: Commons.Style.duration(67)
    easing.type: Easing.Linear
  }

  Repeater {
    model: root.depth

    Item {
      id: trail
      required property int index
      readonly property var slice: root.history[index] || null
      // Near rows spread apart as they move towards the listener.
      readonly property real distance: (index + root.progress) / root.depth
      readonly property real perspective: distance * distance
      readonly property real pitch: width / root.bands
      width: root.width
      height: Math.max(2, root.height * 0.12)
      transform: Scale {
        origin.x: trail.width / 2
        origin.y: trail.height / 2
        xScale: 0.36 + 0.58 * trail.distance
        yScale: 0.46 + 0.54 * trail.distance
      }
      y: root.height * (0.18 + 0.74 * perspective) - height / 2
      opacity: Math.min(1, (1 - distance) * 6)

      Repeater {
        model: root.bands

        Rectangle {
          id: tile
          required property int index
          readonly property real signalLevel: trail.slice ? trail.slice[index] : 0
          readonly property color tint: root.tone(index)
          anchors.verticalCenter: parent.verticalCenter
          x: (index + 0.5) * trail.pitch - width / 2
          width: trail.pitch * 0.78
          height: trail.height * 0.86
          radius: Math.min(3, height / 4)
          transform: Scale {
            origin.x: tile.width / 2
            origin.y: tile.height / 2
            xScale: 0.36 + tile.signalLevel * 0.64
            yScale: 0.24 + tile.signalLevel * 0.76
          }
          opacity: 0.13 + signalLevel * 0.85
          gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(tile.tint, 1.40) }
            GradientStop { position: 0.24; color: tile.tint }
            GradientStop { position: 1; color: Commons.Util.alpha(tile.tint, 0.28) }
          }
        }
      }
    }
  }
}
