import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "player" as Player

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
    controlSize: 44
    glyphSize: 23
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
    spacing: 8

    RowLayout {
      z: 10
      Layout.fillWidth: true
      spacing: 2
      Action {
        glyphText: phone.page === "player" ? "󰍜" : "󰁍"
        tooltipText: phone.page === "player" ? "Stations" : "Now playing"
        visible: player.connected
        onClicked: phone.openPage(phone.page === "player" ? "stations" : "player")
      }
      Label {
        Layout.fillWidth: true
        font.pixelSize: 21
        font.weight: Font.DemiBold
        text: phone.page === "setup" ? "Settings" : phone.page === "stations" ? "Stations" : ""
      }
      Action {
        visible: phone.page === "player"
        glyphText: "󰎈"
        tooltipText: "Synced lyrics"
        active: player.lyricsOn
        onClicked: player.lyricsOn = !player.lyricsOn
      }
      Player.ModePicker {
        id: mode
        visible: phone.page === "player"
        modes: visualizer.modeNames
        current: visualizer.modeSlot
        foreground: phone.ink
        muted: phone.muted
        accent: phone.accent
        onChosen: slot => player.visualizerMode = visualizer.modeOrder[slot]
      }
      Action {
        visible: phone.page === "stations"
        glyphText: "󰑐"
        tooltipText: "Refresh stations"
        onClicked: player.refreshLibrary()
      }
      Action {
        visible: phone.page !== "setup"
        glyphText: "󰒓"
        tooltipText: "Settings"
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
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        model: {
          if (phone.discover) return player.musicSearchResults
          const terms = query.text.trim().toLowerCase().split(/\s+/)
          return player.pinnedStations.concat(player.unpinnedStations).filter(
            station => terms.every(term => station.name.toLowerCase().includes(term)))
        }
        delegate: RowLayout {
          required property var modelData
          width: ListView.view.width
          height: 50
          Player.StationTile {
            Layout.fillWidth: true
            Layout.fillHeight: true
            text: modelData.name || modelData.title || ""
            foreground: phone.ink
            accent: phone.accent
            currentStation: !!modelData.path && modelData.path === player.stationPath
            playingStation: currentStation && player.playing
            enabled: !player.creatingStation
            onClicked: {
              if (phone.discover) player.createPandoraStation(modelData.musicId, true)
              else {
                player.activateStation(modelData.path)
                if (player.autoHideStations !== false) phone.openPage("player")
              }
            }
          }
          Action {
            visible: !phone.discover
            glyphText: "󰐃"
            active: player.isPinned(modelData.path)
            tooltipText: active ? "Unpin" : "Pin"
            foreground: active ? phone.accent : phone.muted
            onClicked: player.togglePin(modelData)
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
        centerHeight: height * 0.30
        protectedWidth: art.width
        lyricWordIndex: words.current
        lyricSinging: words.singingNow
      }
      Column {
        width: parent.width
        spacing: 5
        y: Math.max(0, (parent.height - height) * 0.24)
        Player.AlbumFrame {
          id: art
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(0, Math.min(parent.width * 0.79, parent.parent.height * 0.59))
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
        Label {
          width: parent.width
          topPadding: 8
          text: player.title || player.stationName || "Choose a station"
          font.pixelSize: 28
          font.weight: Font.Bold
        }
        Label { width: parent.width; text: player.artist; font.pixelSize: 20 }
        Label { width: parent.width; text: player.album; color: phone.muted }
        Label { width: parent.width; text: player.stationName; color: phone.secondary; font.pixelSize: 14 }
      }
    }

    Player.LyricsStage {
      id: words
      visible: phone.page === "player" && player.lyricsOn && player.lyricLines.length > 0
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
