pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "WinampMenus.js" as Menus
import QtQuick.Controls as Controls

// The only persistent chrome outside the player, playlist and visualizer.
Rectangle {
  id: bar
  objectName: "winampBar"
  required property var skin
  required property var service
  required property var modes
  property bool desktop: false
  property bool canStayAbove: false
  property bool onTop: false
  signal toggleOnTop()
  property bool integrated: false
  property bool docked: false
  property bool shaded: false
  property bool eqOpen: false
  property int meterMode: 0 // bars, spectrum trace, off
  property int meterColor: 0 // normal, fire, line
  property bool thinBands: false
  property bool showPeaks: false
  property bool remaining: false
  property bool scrollTitle: true
  property bool playlistVisible: false
  property bool playlistShaded: false
  property int playlistOrder: 0
  property bool rowSelected: false
  signal playSelection()
  signal playlistHelp()
  signal sortPlaylist(int order)
  readonly property string playlistArt: Menus.shades[skin[0]] || ""
  function editorMenu(index, source) {
    const menu = [editorFile, editorList, editorSort, editorHelp][index]
    menu.popup(source,0,source.height)
  }
  property bool fullScreen: false
  property bool personal: false
  // Pandora history contains station picks, not replayable tracks.
  property var stationHistory: service?.recentPaths || []
  readonly property bool canPickPrevious: visible && !!service?.connected && !service.personalActive && !service.pendingStationPick
    && !service.status.switchingStation && !service.nativeBackend.signingOut
  readonly property string previousPath: {
    if (!canPickPrevious || !stationHistory.length) return ""
    const available = new Set(service.orderedStations.map(row => row.path))
    return stationHistory.find(path => path !== service.stationPath && available.has(path)
      && (service.radioAvailable || !path.startsWith("FM:"))) || ""
  }
  function previousStation() {
    if (previousPath) service.activateStation(previousPath)
  }
  signal findStation()
  signal addStation()
  signal pinStation()
  signal muteRequested()
  readonly property bool menuActive: editorFile.visible || editorList.visible || editorSort.visible || editorHelp.visible ||
    analyzer.visible || actions.visible || transport.visible || files.visible ||
    viewMenu.visible || options.visible || effects.visible || scaling.visible || info.visible
  function desktopAction(action, source) {
    switch (action) {
      case "cycleMeter": meterMode = meterMode === 0 ? 1 : 0; return
      case "jump": case "library": findStation(); return
      case "skins": skinsRequested(); return
      case "bookmark": pinStation(); return
      case "mute": muteRequested(); return
      case "time": remaining = !remaining; return
    }
    const menu = {analyzer:analyzer, menuFile:files, menuPlaylist:files, menuView:viewMenu, menuOptions:options,
                  menuPlay:transport, playMenu:transport, menu:actions}[action]
    if (!menu) return
    const point = source.mapToItem(bar,0,source.height)
    menu.popup(point.x,point.y)
  }
  property bool eqAvailable: false
  function toggleEq() {
    shaded = false
    eqOpen = !eqOpen
  }
  signal stationsRequested()
  signal skinsRequested()
  signal settingsRequested()
  signal expandRequested()
  signal lyricsRequested()
  signal closeRequested()
  signal chosen(int slot)
  property real zoom: 0
  property real priorZoom: 0
  readonly property string commandHint: Qt.platform.os === "osx" ? "⌘" : "Ctrl+"
  readonly property string altHint: Qt.platform.os === "osx" ? "⌥" : "Alt+"
  function handlePlayerKey(event) {
    if (canStayAbove && event.key === Qt.Key_A && (event.modifiers === Qt.ControlModifier
        || event.modifiers === (Qt.ControlModifier | Qt.AltModifier))) {
      if (!event.isAutoRepeat) toggleOnTop()
      return true
    }
    if (event.modifiers === Qt.ControlModifier) {
      if (event.key === Qt.Key_D) {
        if (!event.isAutoRepeat) {
          if (zoom === 2) zoom = priorZoom
          else { priorZoom = zoom; zoom = 2 }
        }
      } else if (event.key === Qt.Key_T && service?.lengthSeconds > 0) {
        if (!event.isAutoRepeat) remaining = !remaining
      } else return false
    } else if (event.modifiers === Qt.AltModifier) {
      switch (event.key) {
        case Qt.Key_W:
          if (!desktop || !playlistVisible) return false
          if (!event.isAutoRepeat) playlistShaded = !playlistShaded
          break
        case Qt.Key_F: if (!event.isAutoRepeat) showMenu(); break
        case Qt.Key_O: if (!event.isAutoRepeat) options.open(); break
        case Qt.Key_3: if (!event.isAutoRepeat) showInfo(); break
        default: return false
      }
    } else return false
    return true
  }
  function showMenu() { actions.open() }
  function showEffects() { effects.open() }
  function showTransport() { transport.open() }
  function showInfo() { info.open() }
  color: integrated ? "transparent" : skin[2]
  border.color: integrated ? "transparent" : skin[13]
  Column {
    visible: !bar.integrated
    anchors.centerIn: parent
    width: Math.max(0,parent.width-102)
    spacing: 2
    Repeater {
      model: 5
      Rectangle { width: Math.max(0,bar.width-102); height: 2; color: bar.skin[4] }
    }
  }
  Rectangle {
    visible: !bar.integrated
    anchors.centerIn: parent
    width: Math.max(0,Math.min(bar.width-106,caption.implicitWidth+26))
    height: parent.height-6
    color: bar.skin[9]
    Text {
      textFormat: Text.PlainText
      id: caption
      anchors.fill: parent
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      font.bold: true
      font.pixelSize: 15
      fontSizeMode: Text.HorizontalFit
      color: bar.skin[10]
      text: bar.docked ? "PLAYLIST EDITOR" : bar.skin[0].toUpperCase()
    }
    TapHandler { onTapped: bar.desktop && !bar.docked ? bar.skinsRequested() : bar.settingsRequested() }
  }
  component Key: Controls.Button {
    visible: !bar.integrated
    width: 42
    height: bar.height-4
    anchors.verticalCenter: parent.verticalCenter
    background: Rectangle {
      color: parent.down || parent.hovered ? bar.skin[11] : bar.skin[13]
      border.color: bar.skin[14]
    }
    contentItem: Text {
      textFormat: Text.PlainText
      text: parent.text
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      color: parent.down || parent.hovered ? bar.skin[12] : bar.skin[14]
      font.bold: true
      font.pixelSize: 17
    }
  }
  Key {
    objectName: "winampMenuButton"
    x: 2
    text: "☰"
    Accessible.name: "Winamp menu"
    onClicked: actions.open()
  }
  Key {
    x: bar.width-width-2
    text: bar.docked ? "☷" : "PL"
    Accessible.name: "Stations"
    onClicked: bar.stationsRequested()
  }
  readonly property var menuColors: (desktop && Menus.palettes[skin[0]]) || [skin[9],skin[9],skin[9],skin[10]]
  component SkinMenu: Controls.Menu {
    y: bar.height
    width: Math.min(285,bar.Window.width-16)
    topMargin: 8
    bottomMargin: 8
    padding: 4
    background: Rectangle {
      border.color: bar.desktop ? bar.skin[2] : bar.skin[13]
      border.width: bar.desktop ? 1 : 3
      gradient: Gradient {
        GradientStop { position: 0; color: bar.menuColors[0] }
        GradientStop { position: .5; color: bar.menuColors[1] }
        GradientStop { position: 1; color: bar.menuColors[2] }
      }
    }
  }
  component Entry: Controls.MenuItem {
    id: entry
    property string keyHint: ""
    implicitHeight: bar.desktop ? 30 : 40
    background: Rectangle { color: entry.highlighted ? bar.skin[11] : "transparent" }
    contentItem: Item {
      opacity: entry.enabled ? 1 : .5
      readonly property color ink: entry.highlighted ? bar.skin[12] : bar.menuColors[3]
      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        x: 2
        text: entry.text.startsWith("✓  ") ? "✓" : ""
        color: parent.ink
      }
      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        x: bar.desktop ? 22 : 10
        text: entry.text.replace(/^✓  /,"")
        color: parent.ink
        font.pixelSize: bar.desktop ? 14 : 15
      }
      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 9
        text: entry.keyHint
        color: parent.ink
        font.pixelSize: 13
      }
    }
  }
  SkinMenu {
    id: editorFile
    Entry { text: "Find station…"; onTriggered: bar.findStation() }
    Entry { text: bar.personal ? "Add audio…" : "Add station…"; onTriggered: bar.addStation() }
    Entry { text: "Hide Playlist Editor"; onTriggered: bar.stationsRequested() }
  }
  SkinMenu {
    id: editorList
    Entry { text: "Play selection"; enabled: bar.rowSelected; onTriggered: bar.playSelection() }
    Entry {
      objectName: "editorShade"
      text: "Playlist Windowshade"
      keyHint: bar.altHint + "W"
      onTriggered: bar.playlistShaded = true
    }
  }
  SkinMenu {
    id: editorSort
    Entry { objectName: "orderDefault"; text: (bar.playlistOrder === 0 ? "✓  " : "") + "Station order"; onTriggered: bar.sortPlaylist(0) }
    Entry { objectName: "orderAZ"; text: (bar.playlistOrder === 1 ? "✓  " : "") + "Name A–Z"; onTriggered: bar.sortPlaylist(1) }
    Entry { objectName: "orderZA"; text: (bar.playlistOrder === -1 ? "✓  " : "") + "Name Z–A"; onTriggered: bar.sortPlaylist(-1) }
  }
  SkinMenu {
    id: editorHelp
    Entry { text: "Keyboard shortcuts…"; onTriggered: bar.playlistHelp() }
    Entry { text: "Track information…"; onTriggered: bar.showInfo() }
  }
  SkinMenu {
    id: actions
    objectName: "winampActions"
    Entry {
      objectName: "playerSkins"
      visible: bar.desktop
      height: visible ? implicitHeight : 0
      text: "Skins…"
      keyHint: Qt.platform.os === "osx" ? "⌘K" : "Ctrl+K"
      onTriggered: bar.skinsRequested()
    }
    Entry { text: bar.desktop ? "Settings…" : "Skins and settings"; onTriggered: bar.settingsRequested() }
    Entry {
      objectName: "windowshadeAction"
      text: bar.shaded ? "Restore player" : "Windowshade"
      onTriggered: bar.shaded = !bar.shaded
    }
    Entry {
      visible: bar.desktop
      height: visible ? implicitHeight : 0
      text: "Scaling   ·   " + (bar.zoom ? Math.round(bar.zoom*100) + "%" : "Fit")
      onTriggered: scaling.open()
    }
    Entry { objectName: "winampEffects"; text: "Visualizer"; onTriggered: bar.showEffects() }
    Entry {
      objectName: "winampEqAction"
      visible: bar.eqAvailable
      height: visible ? implicitHeight : 0
      text: bar.eqOpen ? "Hide equalizer" : "Equalizer"
      onTriggered: bar.toggleEq()
    }
    Entry { objectName: "winampFullscreen"; text: "Full screen"; onTriggered: bar.expandRequested() }
    Entry { text: "Lyrics"; onTriggered: bar.lyricsRequested() }
    Entry { text: bar.service?.loved ? "Undo thumbs up" : "Thumbs up"; enabled: !!bar.service?.canRate; onTriggered: bar.service.toggleLove() }
    Entry { text: bar.service?.thumbedDown ? "Undo thumbs down" : "Thumbs down"; enabled: !!bar.service?.canRate; onTriggered: bar.service.ban() }
    Entry { text: "Snooze"; enabled: !!bar.service?.canSnooze; onTriggered: bar.service.snooze() }
    Entry { text: "Close window"; visible: bar.desktop; height: visible ? implicitHeight : 0; onTriggered: bar.closeRequested() }
  }
  SkinMenu {
    id: files
    Entry { objectName: "fileFind"; text: "Find station…"; keyHint: "F"; onTriggered: bar.findStation() }
    Entry {
      objectName: "fileAdd"
      text: bar.personal ? "Add music…" : "Add station…"
      onTriggered: bar.addStation()
    }
    Entry {
      objectName: "filePin"
      text: bar.service?.isPinned(bar.service.stationPath) ? "Unpin current station" : "Pin current station"
      enabled: !!bar.service?.connected && !!bar.service.stationPath
      onTriggered: bar.pinStation()
    }
    Entry { text: "Track information…"; keyHint: bar.altHint + "3"; onTriggered: bar.showInfo() }
    Entry { text: "Close window"; onTriggered: bar.closeRequested() }
  }
  SkinMenu {
    id: viewMenu
    Entry { text: "Media Library"; onTriggered: bar.findStation() }
    Entry {
      objectName: "viewPlaylist"
      text: (bar.playlistVisible ? "✓  " : "") + "Playlist Editor"
      onTriggered: bar.stationsRequested()
    }
    Entry { text: "Visualization"; onTriggered: bar.showEffects() }
    Entry {
      objectName: "viewDrawer"
      text: (bar.eqOpen ? "✓  " : "") + "Configuration Drawer"
      enabled: bar.eqAvailable
      onTriggered: bar.toggleEq()
    }
    Entry { text: (bar.shaded ? "✓  " : "") + "Windowshade"; onTriggered: bar.shaded = !bar.shaded }
    Entry { text: (bar.fullScreen ? "✓  " : "") + "Fullscreen"; onTriggered: bar.expandRequested() }
    Entry { text: "Lyrics"; onTriggered: bar.lyricsRequested() }
    Entry { text: "Track information…"; keyHint: bar.altHint + "3"; onTriggered: bar.showInfo() }
  }
  SkinMenu {
    id: options
    Entry {
      objectName: "optionOnTop"
      visible: bar.canStayAbove
      height: visible ? implicitHeight : 0
      text: (bar.onTop ? "✓  " : "") + "Always on Top"
      keyHint: bar.commandHint + "A"
      onTriggered: bar.toggleOnTop()
    }
    Entry {
      objectName: "optionTicker"
      text: (bar.scrollTitle ? "✓  " : "") + "Autoscroll Title"
      enabled: !Style.reduceMotion
      onTriggered: bar.scrollTitle = !bar.scrollTitle
    }
    Entry {
      objectName: "optionTime"
      keyHint: bar.commandHint + "T"
      text: (bar.remaining ? "✓  " : "") + "Time Remaining"
      enabled: bar.service?.lengthSeconds > 0
      onTriggered: bar.remaining = !bar.remaining
    }
    Entry {
      objectName: "optionSkins"
      text: "Skins…"
      keyHint: Qt.platform.os === "osx" ? "⌘K" : "Ctrl+K"
      onTriggered: bar.skinsRequested()
    }
    Entry { text: "Settings…"; onTriggered: bar.settingsRequested() }
    Entry { text: "Scaling"; onTriggered: scaling.open() }
    Entry { text: "Visualization"; onTriggered: bar.showEffects() }
    Entry { text: "Equalizer"; enabled: bar.eqAvailable; onTriggered: bar.toggleEq() }
  }
  SkinMenu {
    id: transport
    Entry {
      objectName: "winampPreviousStation"
      visible: bar.desktop
      height: visible ? implicitHeight : 0
      text: "Previous station"
      keyHint: "Z"
      enabled: !!bar.previousPath
      onTriggered: bar.previousStation()
    }
    Entry {
      objectName: "winampPlayToggle"
      text: bar.service?.playing ? "Pause" : "Play"
      keyHint: bar.service?.playing ? "C" : "X"
      enabled: !!bar.service?.canTogglePlayback
      onTriggered: bar.service.togglePlayback()
    }
    Entry { text: "Stop"; keyHint: "V"; enabled: !!bar.service?.canStop; onTriggered: bar.service.stopPlayback() }
    Entry { text: "Next"; keyHint: "B"; enabled: !!bar.service?.canGoNext; onTriggered: bar.service.next() }
    Entry { text: "Jump to station…"; keyHint: "J"; onTriggered: bar.findStation() }
    Entry {
      keyHint: "M"
      text: (bar.service?.volume === 0 ? "✓  " : "") + "Mute"
      enabled: !!bar.service?.volumeSupported
      onTriggered: bar.muteRequested()
    }
  }
  Controls.Popup {
    id: info
    objectName: "winampTrackInfo"
    focus: true
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(460,bar.Window.width-32)
    height: Math.min(270,bar.Window.height-32)
    padding: 12
    background: Rectangle {
      border.color: bar.desktop ? bar.skin[2] : bar.skin[13]
      border.width: bar.desktop ? 1 : 3
      gradient: Gradient {
        GradientStop { position: 0; color: bar.menuColors[0] }
        GradientStop { position: .5; color: bar.menuColors[1] }
        GradientStop { position: 1; color: bar.menuColors[2] }
      }
    }
    contentItem: Column {
      spacing: 8
      Controls.Button {
        objectName: "closeTrackInfo"
        width: parent.width
        height: 34
        onClicked: info.close()
        background: Rectangle { color: bar.skin[13] }
        Accessible.name: "Close track information"
        contentItem: Item {
          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: "TRACK INFO"
            color: bar.skin[14]
            font.bold: true
          }
          Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "×"
            font.pixelSize: 22
            color: bar.skin[14]
          }
        }
      }
      Repeater {
        model: info.visible ? [bar.service.radioTitle || bar.service.title, bar.service.radioArtist || bar.service.artist, bar.service.album, bar.service.stationName] : []
        FullLabel {
          required property var modelData
          required property int index
          width: parent.width
          height: 41
          text: modelData || ""
          textFormat: Text.PlainText
          color: bar.skin[10]
          font.pixelSize: index === 0 ? 20 : 16
          font.bold: index === 0
        }
      }
    }
  }
  SkinMenu {
    id: scaling
    Repeater {
      model: [0, 1, 1.25, 1.5, 2, 2.5, 3]
      Entry {
        required property real modelData
        text: (bar.zoom === modelData ? "✓  " : "    ") + (modelData ? modelData*100 + "%" : "Fit to window")
        keyHint: modelData === 2 ? bar.commandHint + "D" : ""
        onTriggered: bar.zoom = modelData
      }
    }
  }
  SkinMenu {
    id: analyzer
    Repeater {
      model: ["Spectrum analyzer", "Spectrum trace", "Off", "Normal", "Fire", "Line", "Thin bands", "Peaks"]
      Entry {
        required property int index
        required property string modelData
        objectName: "meterChoice-" + index
        readonly property bool selected: index < 3 ? bar.meterMode === index
          : index < 6 ? bar.meterColor === index-3 : index === 6 ? bar.thinBands : bar.showPeaks
        text: (selected ? "✓  " : "") + modelData
        enabled: index < 3 || bar.meterMode === 0
        onTriggered: {
          if (index < 3) bar.meterMode = index
          else if (index < 6) bar.meterColor = index-3
          else if (index === 6) bar.thinBands = !bar.thinBands
          else bar.showPeaks = !bar.showPeaks
        }
      }
    }
  }
  SkinMenu {
    id: effects
    Entry {
      visible: bar.desktop
      height: visible ? implicitHeight : 0
      text: "Analyzer options…"
      onTriggered: analyzer.open()
    }
    Repeater {
      model: bar.modes
      Entry {
        required property int index
        required property string modelData
        objectName: "winampEffect-" + index
        text: modelData
        onTriggered: bar.chosen(index)
      }
    }
  }
}
