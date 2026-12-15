import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "player" as Player
import "player/Api.js" as Api

Window {
  id: phone
  objectName: "phoneWindow"
  visible: true
  title: "Micro-Pandora"
  width: 393
  height: 852
  color: base
  property string page: "setup"
  property bool discover: false
  property bool stationReordering: false
  property real stationDragStartY: 0
  property int fullscreenRestoreVisibility: Window.Windowed
  // A desktop preview can be visible alongside other apps without keyboard focus.
  readonly property bool showingPlayer: visible && page === "player"
    && (Qt.platform.os !== "ios" || Qt.application.state === Qt.ApplicationActive)
  readonly property var paletteColors: player.useOmarchyTheme ? ({}) : player.artPalette
  readonly property color base: paletteColors.background || Commons.Color.background
  readonly property color ink: paletteColors.foreground || Commons.Color.foreground
  readonly property color accent: paletteColors.accent || Commons.Color.accent
  readonly property color secondary: paletteColors.accentAlt || "#e4b4d6"
  readonly property color muted: paletteColors.muted || Commons.Color.muted
  readonly property string family: "Adwaita Sans"
  readonly property var service: player
  function summon(id, payload) { page = JSON.parse(payload).page || "player" }
  function openPage(name) {
    Qt.inputMethod.hide()
    mode.close()
    page = name
  }
  function textEntryFocused() {
    var item = activeFocusItem
    while (item) {
      if (item instanceof TextInput || item instanceof TextEdit) return true
      item = item.parent
    }
    return false
  }
  function focusFind() {
    discover = false
    openPage("stations")
    Qt.callLater(function() {
      query.forceActiveFocus()
      query.selectAll()
    })
  }
  function toggleFullscreen() {
    if (Qt.platform.os === "ios" || AppPlatform.tv) return
    if (visibility === Window.FullScreen) {
      if (fullscreenRestoreVisibility === Window.Maximized) showMaximized()
      else showNormal()
    } else {
      fullscreenRestoreVisibility = visibility
      showFullScreen()
    }
  }
  function refreshStationRows() {
    if (stationReordering) return
    var terms = query.text.trim().toLowerCase().split(/\s+/)
    var source = discover ? player.musicSearchResults : player.orderedStations
    var rows = discover ? source : source.filter(
      station => terms.every(term => String(station.name || "").toLowerCase().includes(term)))
    stationRowsModel.clear()
    for (var i = 0; i < rows.length; i++) {
      var station = rows[i]
      stationRowsModel.append({
        stationPath: String(station.path || ""),
        stationName: String(station.name || station.title || ""),
        musicId: String(station.musicId || "")
      })
    }
  }
  function beginStationReorder(row) {
    stationReordering = true
    stationDragStartY = row.mapToItem(stationList.contentItem, 0, 0).y + row.height / 2
  }
  function updateStationReorder(row, offsetY) {
    if (!stationReordering || stationRowsModel.count < 2) return
    var stride = row.height + stationList.spacing
    var target = Math.max(0, Math.min(stationRowsModel.count - 1,
      Math.floor((stationDragStartY + offsetY) / stride)))
    if (target !== row.index) stationRowsModel.move(row.index, target, 1)
  }
  function finishStationReorder() {
    if (!stationReordering) return
    var order = []
    for (var i = 0; i < stationRowsModel.count; i++)
      order.push(stationRowsModel.get(i).stationPath)
    player.setStationOrder(order)
    stationReordering = false
    refreshStationRows()
  }

  ListModel { id: stationRowsModel }

  Connections {
    target: player
    function onOrderedStationsChanged() { phone.refreshStationRows() }
    function onMusicSearchResultsChanged() { phone.refreshStationRows() }
    function onConnectedChanged() { phone.refreshStationRows() }
  }
  Component.onCompleted: Qt.callLater(refreshStationRows)
  onDiscoverChanged: Qt.callLater(refreshStationRows)

  Shortcut {
    sequence: "Ctrl+F"
    context: Qt.WindowShortcut
    autoRepeat: false
    onActivated: phone.toggleFullscreen()
  }
  Shortcut {
    sequence: "F"
    context: Qt.WindowShortcut
    autoRepeat: false
    enabled: !phone.textEntryFocused()
    onActivated: phone.focusFind()
  }
  Shortcut {
    sequence: "P"
    context: Qt.WindowShortcut
    autoRepeat: false
    enabled: !phone.textEntryFocused()
    onActivated: phone.openPage("setup")
  }

  Player.Service {
    id: player
    shell: phone
    manifest: AppManifest
    lyricsPanelVisible: phone.showingPlayer
    onConnectedChanged: phone.openPage(connected ? "stations" : "setup")
    onStationCreated: if (player.autoHideStations !== false) phone.openPage("player")
  }

  Player.AlbumBackdrop {
    anchors.fill: parent
    fullWindow: true
    baseColor: phone.base
    secondaryColor: phone.paletteColors.backgroundAlt || "#261d2f"
    artSource: player.artUrl
    backdropSource: player.backdropUrl
    showArtwork: !player.useOmarchyTheme && player.connected
  }
  Rectangle {
    anchors.fill: parent
    color: Commons.Util.alpha(phone.base, phone.page === "player" ? 0.32 : 0.82)
  }

  component Action: Player.TransportButton {
    // Keep the full touch target compact so the visualizer has more room.
    controlSize: 40
    glyphSize: 20
    foreground: phone.ink
    accent: phone.accent
    accentAlt: phone.secondary
  }
  component Label: Text {
    font.family: phone.family
    font.pixelSize: 17
    color: phone.ink
    textFormat: Text.PlainText
    elide: Text.ElideRight
    horizontalAlignment: Text.AlignHCenter
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.topMargin: SafeArea.margins.top + 7
    anchors.leftMargin: SafeArea.margins.left + 12
    anchors.rightMargin: SafeArea.margins.right + 12
    anchors.bottomMargin: Math.max(SafeArea.margins.bottom + 8,
      Qt.inputMethod.visible && phone.page !== "player" ? Qt.inputMethod.keyboardRectangle.height : 0)
    spacing: 5

    Item {
      z: 10
      Layout.fillWidth: true
      Layout.preferredHeight: 40

      Action {
        id: pageAction
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        glyphText: phone.page === "player" ? "󰍜" : "󰁍"
        tooltipText: phone.page === "player" ? "Stations" : "Now playing"
        visible: player.connected
        onClicked: phone.openPage(phone.page === "player" ? "stations" : "player")
      }

      Label {
        anchors.centerIn: parent
        width: parent.width
        visible: phone.page !== "player"
        font.pixelSize: 21
        font.weight: Font.DemiBold
        text: phone.page === "setup" ? "Preferences" : phone.page === "stations" ? "Stations" : ""
      }

      RowLayout {
        anchors.centerIn: parent
        visible: phone.page === "player"
        spacing: 3

        Action {
          glyphText: "󰎈"
          tooltipText: "Synced lyrics"
          active: player.lyricsOn
          onClicked: player.lyricsOn = !player.lyricsOn
        }

        Player.ModePicker {
          id: mode
          modes: visualizer.modeNames
          current: visualizer.modeSlot
          foreground: phone.ink
          muted: phone.muted
          accent: phone.accent
          controlSurface: phone.base
          compactStyle: true
          Layout.preferredWidth: Math.min(142, phone.width * 0.38)
          Layout.preferredHeight: 40
          onChosen: slot => player.visualizerMode = visualizer.modeOrder[slot]
        }
      }

      Action {
        id: refreshAction
        anchors.right: preferencesAction.left
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        visible: phone.page === "stations"
        glyphText: "󰑐"
        tooltipText: "Refresh stations"
        onClicked: player.refreshLibrary()
      }

      Action {
        id: preferencesAction
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: phone.page !== "setup"
        glyphText: "󰒓"
        tooltipText: "Preferences"
        onClicked: phone.openPage("setup")
      }
    }

    Label {
      visible: text !== ""
      text: player.lastError
      wrapMode: Text.Wrap
      Layout.fillWidth: true
      color: Commons.Color.urgent
    }

    Player.PlayerSettings {
      id: settings
      visible: phone.page === "setup"
      Layout.fillWidth: true
      Layout.fillHeight: true
      account: player.account
      service: player
      updater: player.updater
      foreground: phone.ink
      muted: phone.muted
      background: phone.base
      accent: phone.accent
      accentAlt: phone.secondary
      function revealField() {
        const field = phone.activeFocusItem
        if (!field || !visible || !(field instanceof TextInput)) return
        const top = field.mapToItem(contentItem, 0, 0).y
        contentY = Math.max(0, Math.min(top - 28, contentHeight - height))
      }
      onHeightChanged: Qt.callLater(revealField)
      Connections {
        target: phone
        function onActiveFocusItemChanged() { Qt.callLater(settings.revealField) }
      }
    }

    ColumnLayout {
      visible: phone.page === "stations"
      Layout.fillHeight: true
      Layout.fillWidth: true
      RowLayout {
        Layout.fillWidth: true
        Ui.TextField {
          id: query
          Layout.fillWidth: true
          Layout.preferredHeight: 46
          placeholderText: phone.discover ? "Artists, songs, or genres" : "Search stations"
          foreground: phone.ink
          accent: phone.accent
          font.family: phone.family
          font.pixelSize: 17
          maximumLength: 128
          onTextChanged: Qt.callLater(phone.refreshStationRows)
          onAccepted: {
            if (phone.discover) player.searchPandoraMusic(text)
            Qt.inputMethod.hide()
          }
        }
        Action {
          glyphText: phone.discover ? "󰅖" : "󰐕"
          tooltipText: phone.discover ? "Your stations" : "Add station"
          onClicked: {
            phone.discover = !phone.discover
            player.clearMusicSearch()
            if (!phone.discover) query.clear()
            query.forceActiveFocus()
          }
        }
      }
      Player.PlayerButton {
        visible: phone.discover
        text: player.musicSearching ? "Searching…" : "Search Pandora"
        enabled: !!query.text.trim() && !player.musicSearching
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        fontFamily: phone.family
        fontSize: 17
        bordered: true
        foreground: phone.ink
        onClicked: query.accepted()
      }
      Label {
        visible: !!text
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: phone.discover ? player.musicSearchError || player.createStationError || player.musicSearchMessage
                             : !player.stations.length ? "Tap + to add a station" : ""
      }
      ListView {
        id: stationList
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        model: stationRowsModel
        move: Transition {
          NumberAnimation { properties: "y"; duration: 130; easing.type: Easing.OutCubic }
        }
        delegate: Item {
          id: stationRow
          required property int index
          required property string stationPath
          required property string stationName
          required property string musicId
          width: ListView.view.width
          height: 46

          RowLayout {
            anchors.fill: parent
            Item {
              Layout.preferredWidth: 28
              Layout.fillHeight: true
              Accessible.role: Accessible.Button
              Accessible.name: "Reorder station"
              opacity: phone.discover || query.text.trim() !== "" ? 0 : stationDrag.active ? 0.58 : 0.72
              Text {
                anchors.centerIn: parent
                text: "⠿"
                color: phone.muted
                font.pixelSize: 19
              }
              DragHandler {
                id: stationDrag
                enabled: !phone.discover && query.text.trim() === "" && !player.creatingStation
                target: null
                acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Mouse
                acceptedButtons: Qt.LeftButton
                onActiveChanged: {
                  if (active) phone.beginStationReorder(stationRow)
                  else phone.finishStationReorder()
                }
                onTranslationChanged: phone.updateStationReorder(stationRow, translation.y)
              }
            }
            Player.StationTile {
              Layout.fillWidth: true
              Layout.fillHeight: true
              text: stationName
              foreground: phone.ink
              accent: phone.accent
              fontSize: 19
              currentStation: !!stationPath && stationPath === player.stationPath
              playingStation: currentStation && player.playing
              enabled: !player.creatingStation
              onClicked: {
                if (phone.discover) player.createPandoraStation(musicId, true)
                else {
                  player.activateStation(stationPath)
                  if (player.autoHideStations !== false) phone.openPage("player")
                }
              }
            }
            Action {
              visible: !phone.discover
              glyphText: "󰐃"
              active: player.isPinned(stationPath)
              tooltipText: active ? "Unpin" : "Pin"
              foreground: active ? phone.accent : phone.muted
              onClicked: player.togglePin({ path: stationPath, name: stationName })
            }
          }
        }
      }
    }

    Item {
      visible: phone.page === "player"
      Layout.fillWidth: true
      Layout.fillHeight: true
      Player.Visualizer {
        id: visualizer
        anchors.fill: parent
        active: phone.showingPlayer
        playing: player.playing
        streamName: player.nativeAudioStream
        modeIndex: player.visualizerMode
        swatches: phone.paletteColors.swatches || [{color: phone.accent, weight: 1}, {color: phone.secondary, weight: 1}]
        backdropColor: phone.base
        lyricsBelow: words.visible
        centerHeight: height * (words.visible ? 0.41 : 0.42)
        protectedWidth: art.width
        lyricWordIndex: words.current
        lyricSinging: words.singingNow
      }
      Player.AlbumFrame {
          id: art
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.top: parent.top
          anchors.topMargin: 2
          width: Math.max(0, Math.min(parent.width * 0.78, parent.height * 0.52))
          height: width
          radius: 14
          tinted: true
          glow: cover.hasArtwork
          foreground: phone.ink
          accent: phone.accent
          accentAlt: phone.secondary
          color: phone.base
          Player.FallbackCover {
            anchors.fill: parent
            visible: !cover.hasArtwork
            baseColor: phone.base
            accent: phone.accent
            accentAlt: phone.secondary
          }
          Player.CoverTransition {
            id: cover
            anchors.fill: parent
            anchors.margins: 2
            cornerRadius: 12
            decodeSize: 800
            requestedSource: player.artUrl
          }
      }
    }

    ColumnLayout {
      visible: phone.page === "player"
      Layout.fillWidth: true
      spacing: 1
      Player.LyricsStage {
        id: words
        visible: player.lyricsOn && player.lyricLines.length > 0
        Layout.fillWidth: true
        timedLines: player.lyricLines
        position: player.lyricPositionSeconds
        trackDuration: player.lengthSeconds
        playing: player.playing
        fontFamily: phone.family
        foreground: phone.ink
        background: phone.base
        accent: phone.accent
        accentAlt: phone.secondary
        syncOffset: player.lyricsOffsetSeconds
        onNudgeRequested: delta => player.nudgeLyricsOffset(delta)
        onResetRequested: player.resetLyricsOffset()
      }
      Column {
        id: trackDetails
        Layout.fillWidth: true
        spacing: 1
        Label {
          width: parent.width
          text: player.title || player.stationName || "Choose a station"
          font.pixelSize: 23
          font.weight: Font.Bold
        }
        Label {
          width: parent.width
          visible: Api.metadataIsDistinct(player.artist, [player.title || player.stationName])
          text: player.artist
          font.pixelSize: 17
        }
        Label {
          width: parent.width
          visible: Api.metadataIsDistinct(player.album, [player.title, player.artist])
          text: player.album
          color: phone.muted
          font.pixelSize: 14
        }
        Label {
          width: parent.width
          visible: Api.metadataIsDistinct(player.stationName, [player.title, player.artist, player.album])
          text: player.stationName
          color: phone.secondary
          font.pixelSize: 13
        }
      }
    }

    Player.DeckSurface {
      visible: player.connected && !Qt.inputMethod.visible
      Layout.fillWidth: true
      Layout.preferredHeight: phone.page === "player" ? 135 : 72
      baseColor: phone.base
      accent: phone.accent
      secondaryAccent: phone.secondary
      themed: true
      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 9
        spacing: 2
        Player.ProgressTrack {
          visible: phone.page === "player"
          Layout.fillWidth: true
          Layout.preferredHeight: 22
          position: player.positionSeconds
          duration: player.lengthSeconds
          foreground: phone.ink
          muted: phone.muted
          accent: phone.accent
          accentAlt: phone.secondary
        }
        RowLayout {
          Layout.alignment: Qt.AlignHCenter
          spacing: Math.max(4, Math.min(16, (phone.width - 300) / 4))
          Action {
            Layout.alignment: Qt.AlignHCenter
            glyphText: "󰔒"
            tooltipText: "Thumbs down"
            enabled: player.canRate
            active: player.thumbedDown
            onClicked: player.ban()
          }
          Player.SnoozeButton {
            Layout.alignment: Qt.AlignHCenter
            player: phone.service
            controlSize: 44
            glyphSize: 25
            foreground: phone.ink
          }
          Action {
            Layout.alignment: Qt.AlignHCenter
            controlSize: 54
            primary: true
            glyphText: player.playing ? "󰏤" : "󰐊"
            tooltipText: player.playing ? "Pause" : "Play"
            onClicked: player.togglePlayback()
          }
          Action {
            Layout.alignment: Qt.AlignHCenter
            glyphText: "󰒭"
            tooltipText: "Skip"
            enabled: player.canGoNext
            onClicked: player.next()
          }
          Action {
            Layout.alignment: Qt.AlignHCenter
            glyphText: "󰔔"
            tooltipText: "Thumbs up"
            enabled: player.canRate
            active: player.loved
            onClicked: player.toggleLove()
          }
        }
        Player.PlaybackSlider {
          visible: phone.page === "player"
          Layout.fillWidth: true
          Layout.preferredHeight: 32
          enabled: player.volumeSupported
          sourceValue: player.volume
          liveCommit: true
          fillColor: phone.secondary
          knobColor: phone.ink
          onCommitted: value => player.setVolume(value)
        }
      }
    }
  }
}
