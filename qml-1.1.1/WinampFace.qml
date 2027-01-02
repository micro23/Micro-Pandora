import QtQuick
import qs.Commons
import QtQuick.Controls as Controls

// Render the skin's ordered parts directly in player coordinates. No skin code runs.
Item {
  id: face
  required property var skin
  required property var player
  required property var bands
  property bool compact: false
  property bool preview: false
  enabled: !preview
  property int skinIndex: player && player.winampSkin || 0
  property int meterMode: 0
  property int meterColor: 0
  property bool thinBands: false
  property var peaks: []
  property bool desktop: false
  property real zoom: 0
  readonly property real drawnWidth: canvas.width
  readonly property real drawnHeight: canvas.height
  property bool eqAvailable: false
  signal equalizerRequested()
  property bool remaining: false
  property bool scrollTitle: true
  signal desktopCommand(string action, Item source)
  signal transportMenuRequested()
  signal infoRequested()
  signal minimizeRequested()
  signal closeRequested()
  signal menuRequested()
  signal shadeRequested()
  readonly property var layoutData: compact ? skin[16] : [skin[1],skin[5],skin[6]]
  property bool previousAvailable: false
  signal previousRequested()
  signal stationsRequested()
  signal settingsRequested()
  signal visualizerRequested()
  signal expandRequested()
  readonly property bool playing: !!player && player.playing
  readonly property real progress: player && player.lengthSeconds > 0
    ? Math.min(1, player.positionSeconds / player.lengthSeconds) : 0
  property real lastVolume: 0.5
  function stamp(s) {
    const n = Math.max(0, Math.floor(s || 0))
    return Math.floor(n / 60) + ":" + ("0" + n % 60).slice(-2)
  }
  readonly property string songTitle: player ? (player.radioTitle || player.title || "") : ""
  readonly property string details: {
    if (!player) return ""
    const fields = [songTitle, player.radioArtist || player.artist, player.album, player.stationName]
    return fields.filter((field,i) => i > 0 && field && fields.indexOf(field) === i).join("   •   ")
  }
  function label(value) {
    if (!player) return ""
    switch (value) {
      case "{title}": return songTitle
      case "{song}": return [songTitle, details].filter(Boolean).join("   •   ")
      case "{artist}": return details
      case "{elapsed}": return remaining && player.lengthSeconds > 0
        ? "−" + stamp(Math.max(0, player.lengthSeconds-player.positionSeconds)) : stamp(player.positionSeconds)
      case "{duration}": return stamp(player.lengthSeconds)
      case "{remaining}": return stamp(player.lengthSeconds - player.positionSeconds)
      default: return value
    }
  }
  function command(name, source) {
    if (preview) return
    if (desktop && ["skins","menuFile","menuView","menuOptions","menuPlay","playMenu","menuPlaylist","jump",
                    "library","bookmark","time","mute","menu"].includes(name)) {
      desktopCommand(name, source || face)
      return
    }
    switch (name) {
      case "play": if (!playing && player.canTogglePlayback) player.play(); break
      case "pause": if (playing && player.canTogglePlayback) player.pause(); break
      case "stop": if (player.canStop) player.stopPlayback(); break
      case "next": if (player.canGoNext) player.next(); break
      case "previous": if (previousAvailable) previousRequested(); break
      case "playlist": case "menuPlaylist": case "library": case "open": stationsRequested(); break
      case "minimize": if (desktop) minimizeRequested(); else shadeRequested(); break
      case "shade": shadeRequested(); break
      case "menuPlay": case "playMenu": transportMenuRequested(); break
      case "about": case "menuHelp": case "info": infoRequested(); break
      case "eq": case "drawer": if (eqAvailable) equalizerRequested(); break
      case "config": if (eqAvailable) equalizerRequested(); else settingsRequested(); break
      case "jump": stationsRequested(); break
      case "video": if (desktop) visualizerRequested(); else expandRequested(); break
      case "cover": expandRequested(); break
      case "spectrum":
        if (desktop && source && source.meter) desktopCommand("cycleMeter",source)
        else visualizerRequested()
        break
      case "quit": case "close": closeRequested(); break
      case "menuFile": case "menuView": case "menu": menuRequested(); break
      case "mute":
        if (player.volumeSupported) {
          if (player.volume > 0) { lastVolume = player.volume; player.setVolume(0) }
          else player.setVolume(lastVolume)
        }
        break
      case "louder": case "quieter":
        if (player.volumeSupported) player.setVolume(Math.max(0,Math.min(1,player.volume + (name === "louder" ? .05 : -.05))))
        break
      case "skins": case "menuOptions": settingsRequested(); break
    }
  }
  Item {
    id: canvas
    anchors.centerIn: parent
    objectName: "skinCanvas"
    readonly property real base: Math.max(1, Math.min(parent.width, parent.height * face.layoutData[0],
                                                     face.zoom > 0 ? 354 * face.zoom : Infinity))
    readonly property real extra: face.skinIndex > 40 && !face.compact
      ? Math.max(0, Math.min(parent.width-base,base*1.3)) : 0
    width: base + extra
    height: base / face.layoutData[0]
    Repeater {
      model: face.layoutData[2]
      Item {
        id: skinPart
        required property var modelData
        readonly property string action: {
          if (face.desktop && face.skinIndex > 40) {
            if (modelData[5].endsWith("-menuPlay.webp")) return "playMenu"
            if (modelData[5].endsWith("-menuFile.webp")) return "menuFile"
            if (modelData[5].endsWith("-menuView.webp")) return "menuView"
            if (modelData[5].endsWith("-menuOptions.webp")) return "menuOptions"
            if (modelData[5].endsWith("-caption.webp")) return ""
          }
          return modelData[0]
        }
        // Modern also has a separate VIS key with its own artwork.
        readonly property bool meter: action === "spectrum" && !modelData[5]
        readonly property var control: modelData.length > 10 ? modelData[10] : null
        x: modelData[1] * canvas.base + (modelData[9] === "right" ? canvas.extra : 0)
        y: modelData[2] * canvas.height
        width: modelData[3] * canvas.base + (modelData[9] === "stretch" ? canvas.extra : 0)
        height: modelData[4] * canvas.height
        visible: modelData[7] === "playing" ? face.playing : modelData[7] !== "!playing" || !face.playing
        transformOrigin: Item.Center
        rotation: modelData[8] && face.player ? (face.player.positionSeconds * modelData[8]) % 360 : 0
        Image {
          anchors.fill: parent
          opacity: skinPart.action === "previous" && !face.preview && !face.previousAvailable ? .55 : 1
          readonly property string file: pointer.pressed && skinPart.modelData[6] ? skinPart.modelData[6] : skinPart.modelData[5]
          source: file ? Qt.resolvedUrl("winamp/" + file) : ""
          asynchronous: true
          smooth: true
          mipmap: true
        }
        Image {
          anchors.fill: parent
          source: skinPart.action === "cover" && face.player ? face.player.artUrl || "" : ""
          sourceSize: Qt.size(256,256)
          asynchronous: true
          fillMode: Image.PreserveAspectFit
        }
        Loader {
          active: skinPart.meter && skinPart.visible && face.meterMode !== 2
          anchors.fill: parent
          sourceComponent: Item {
            id: meterDisplay
            objectName: "liveSkinMeter"
            clip: true
            readonly property real step: width / Math.max(1,face.bands?.length || 0)
            readonly property real stroke: Math.max(1,height*.045)
            function bandY(i) {
              return (height-stroke)*(1-Math.max(0,Math.min(1,face.bands[i] || 0)))
            }
            Repeater {
              model: face.bands?.length || 0
              Item {
                id: band
                required property int index
                readonly property real levelY: meterDisplay.bandY(index)
                readonly property bool trace: face.meterMode === 1
                x: index * meterDisplay.step
                width: meterDisplay.step
                height: meterDisplay.height
                Rectangle {
                  x: band.trace ? 0 : (parent.width-width)/2
                  y: band.levelY
                  readonly property real dy: band.trace && band.index+1 < face.bands.length
                    ? meterDisplay.bandY(band.index+1)-y : 0
                  width: band.trace ? Math.sqrt(parent.width*parent.width+dy*dy)+.5
                                    : parent.width*(face.thinBands ? .48 : .8)
                  height: band.trace || face.meterColor === 2 ? meterDisplay.stroke : parent.height-y
                  transformOrigin: Item.Left
                  rotation: band.trace ? Math.atan2(dy,parent.width)*180/Math.PI : 0
                  color: !band.trace && face.meterColor === 1
                    ? Qt.hsla(.14*band.levelY/Math.max(1,band.height),1,.54,1) : face.skin[3]
                }
                Rectangle {
                  visible: !band.trace && face.peaks.length > band.index
                  width: parent.width*.9
                  height: meterDisplay.stroke
                  y: visible ? (parent.height-height)*(1-face.peaks[band.index]) : 0
                  color: face.skin[4]
                }
              }
            }
          }
        }
        Loader {
          active: !!skinPart.control
          anchors.fill: parent
          sourceComponent: Item {
            id: dial
            readonly property var spec: skinPart.modelData[10]
            readonly property real amount: skinPart.action === "seek" ? face.progress
              : pointer.pressed ? pointer.dragLevel : face.player?.volumeSupported ? face.player.volume : .5
            readonly property real fraction: spec.reverse ? 1-amount : amount
            opacity: spec.opacity
            Item {
              id: groove
              anchors.centerIn: parent
              width: parent.width * dial.spec.trackW
              height: parent.height * dial.spec.trackH
              clip: true
              readonly property int frame: Math.round(dial.fraction * (dial.spec.frames-1))
              Image {
                source: dial.spec.track ? Qt.resolvedUrl("winamp/" + dial.spec.track) : ""
                asynchronous: true
                x: -(groove.frame % dial.spec.columns) * parent.width
                y: -Math.floor(groove.frame / dial.spec.columns) * parent.height
                width: parent.width * dial.spec.columns
                height: parent.height * Math.ceil(dial.spec.frames / dial.spec.columns)
              }
            }
            Image {
              objectName: "winampThumb-" + skinPart.action
              readonly property string file: pointer.pressed && dial.spec.pressed ? dial.spec.pressed : dial.spec.thumb
              source: file ? Qt.resolvedUrl("winamp/" + file) : ""
              asynchronous: true
              width: skinPart.modelData[3] * canvas.base * dial.spec.thumbW
              height: parent.height * dial.spec.thumbH
              x: (parent.width-width) * (dial.spec.vertical ? .5 : dial.fraction)
              y: (parent.height-height) * (dial.spec.vertical ? 1-dial.fraction : .5)
              rotation: dial.spec.knob ? (dial.fraction-.5)*270 : 0
            }
          }
        }
        MouseArea {
          id: pointer
          objectName: skinPart.meter && face.desktop ? "skinMeterControl" : "skinAction-" + skinPart.action
          acceptedButtons: skinPart.meter && face.desktop ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
          anchors.fill: parent
          enabled: !face.preview && ((skinPart.action === "previous" && face.previousAvailable)
                    || ["play","pause","stop","next","minimize","library","playlist","menuPlaylist","open","video","shade",
                    "cover","spectrum","close","eq","drawer","mute","louder","quieter","menu","config","skins","menuOptions"].includes(skinPart.action)
                    || (face.desktop && ["playMenu","info","menuPlay","menuFile","menuView","menuHelp","about","jump","quit","bookmark","time"].includes(skinPart.action))
                    || (skinPart.action === "volume" && !!face.player.volumeSupported))
          hoverEnabled: enabled
          readonly property bool noEq: !face.eqAvailable && (skinPart.action === "eq" || skinPart.action === "drawer")
          cursorShape: noEq ? Qt.ForbiddenCursor : Qt.PointingHandCursor
          Accessible.ignored: face.preview
          readonly property bool volumeControl: skinPart.action === "volume"
          property real dragLevel: 0
          property point previous
          preventStealing: volumeControl
          Accessible.role: volumeControl ? Accessible.Slider : Accessible.Button
          readonly property string actionLabel: skinPart.action === "previous" ? "Previous station" : skinPart.action
          Accessible.name: noEq ? "Equalizer unavailable on this player" : actionLabel
          Accessible.onPressAction: face.command(skinPart.action, skinPart)
          Accessible.onIncreaseAction: if (enabled && volumeControl) face.command("louder")
          Accessible.onDecreaseAction: if (enabled && volumeControl) face.command("quieter")
          function adjust(mx, my) {
            const spec = skinPart.control
            let value
            if (spec.knob) {
              const ax = previous.x-width/2, ay = previous.y-height/2
              const bx = mx-width/2, by = my-height/2
              previous = Qt.point(mx,my)
              if (Math.min(ax*ax+ay*ay,bx*bx+by*by) < width*width*.01) return
              const delta = Math.atan2(ax*by-ay*bx,ax*bx+ay*by) / (1.5*Math.PI)
              value = dragLevel + (spec.reverse ? -delta : delta)
            } else {
              const travel = spec.vertical ? height*(1-spec.thumbH) : width*(1-spec.thumbW)
              value = .5 + (spec.vertical ? height/2-my : mx-width/2)/Math.max(1,travel)
              if (spec.reverse) value = 1-value
            }
            dragLevel = Math.min(1,Math.max(0,value))
            face.player.setVolume(dragLevel)
          }
          onClicked: mouse => {
            if (mouse.button === Qt.RightButton) face.desktopCommand("analyzer",skinPart)
            else if (!volumeControl) face.command(skinPart.action, skinPart)
          }
          onPressed: mouse => {
            if (!volumeControl) return
            dragLevel = face.player.volume
            previous = Qt.point(mouse.x,mouse.y)
            if (!skinPart.control.knob) adjust(mouse.x,mouse.y)
          }
          onPositionChanged: mouse => {
            if (pressed && volumeControl) adjust(mouse.x,mouse.y)
          }
          onWheel: wheel => {
            wheel.accepted = volumeControl && wheel.angleDelta.y !== 0
            if (wheel.accepted) face.command(wheel.angleDelta.y > 0 ? "louder" : "quieter")
          }
          Controls.ToolTip.visible: containsMouse && (!pressed || volumeControl)
          Controls.ToolTip.delay: 500
          Controls.ToolTip.text: skinPart.meter && face.desktop
            ? "Click to switch display · Right-click for analyzer options" : noEq ? "Equalizer unavailable on this player" : volumeControl && enabled ? Math.round((pressed ? dragLevel : face.player.volume)*100) + "%" : actionLabel
        }
      }
    }
    // The Modern title strip and grip sit above the housing, outside the
    // transport hit regions. Drive the existing host window on every desktop.
    Item {
      objectName: "modernTitle"
      visible: face.desktop && face.skinIndex > 40 && !face.compact && !face.preview
      x: canvas.base*25/425
      width: Math.max(0, canvas.width-canvas.base*78/425)
      height: canvas.height*21/194
      TapHandler { onDoubleTapped: face.shadeRequested() }
      DragHandler {
        target: null
        onActiveChanged: if (active && face.Window.window.visibility !== Window.FullScreen)
          face.Window.window.startSystemMove()
      }
    }
    Item {
      objectName: "modernResize"
      visible: face.desktop && face.skinIndex > 40 && !face.preview
        && face.Window.window && face.Window.window.visibility === Window.Windowed
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      width: Math.min(canvas.height*.7, Math.max(15,canvas.base*17/425))
      height: width
      Repeater {
        model: 3
        Rectangle {
          required property int index
          width: parent.width*(.35+index*.32)
          height: Math.max(1,parent.height*.07)
          x: parent.width-width*.86-2
          y: parent.height-width*.36-2
          rotation: -45
          color: "#526078"
        }
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.SizeFDiagCursor
        onPressed: face.Window.window.startSystemResize(Qt.BottomEdge | Qt.RightEdge)
      }
    }
    Repeater {
      model: face.layoutData[1]
      FullLabel {
        id: displayField
        objectName: "skinField-" + modelData[0]
        required property var modelData
        x: canvas.base * modelData[1]
        y: parent.height * modelData[2]
        width: canvas.base * modelData[3] + (modelData[7] === "stretch" ? canvas.extra : 0)
        height: parent.height * modelData[4]
        text: face.label(modelData[0])
        autoScroll: face.scrollTitle && !Style.reduceMotion
        TapHandler {
          enabled: face.desktop && !face.preview && displayField.modelData[0] === "{elapsed}" && face.player.lengthSeconds > 0
          onTapped: face.desktopCommand("time",parent)
        }
        textFormat: Text.PlainText
        color: modelData[5]
        font.pixelSize: Math.max(1, height * .83)
        horizontalAlignment: modelData[6] ? Text.AlignHCenter : Text.AlignLeft
      }
    }
  }
}
