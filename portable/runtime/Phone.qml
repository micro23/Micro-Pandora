import QtQuick
import QtQuick.Layouts
import QtCore as Core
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
  property string page: "loading"
  readonly property bool hasTrack: !!player.title
  onHasTrackChanged: {
    if (!hasTrack && page === "player") openPage("stations")
    else if (hasTrack && page === "stations" && !discover) openPage("player")
  }
  readonly property bool showCards: page === "stations" && !hasTrack && !discover && !query.text.trim()
  QtObject {
    id: library
    readonly property var service: player
    readonly property color foreground: phone.ink
    readonly property color muted: phone.muted
    readonly property color surface: phone.base
    readonly property color selectionAccent: phone.accent
    readonly property color accentAlt: phone.secondary
    readonly property string displayFamily: phone.family
    readonly property string stationFilter: phone.page === "manage" ? "" : query.text
    readonly property var filteredStations: Api.filterStations(player.orderedStations, stationFilter)
    property int stationCursor: -1
    function playStation(path) {
      player.activateStation(path)
    }
  }
  property bool discover: false
  property int fullscreenRestoreVisibility: Window.Windowed
  // A desktop preview can be visible alongside other apps without keyboard focus.
  readonly property bool showingPlayer: visible && page === "player"
    && (Qt.platform.os !== "ios" || Qt.application.state === Qt.ApplicationActive)
  readonly property var paletteColors: player.useOmarchyTheme ? ({}) : player.artPalette
  readonly property color base: paletteColors.background || Commons.Color.background
  readonly property color ink: paletteColors.foreground || Commons.Color.foreground
  readonly property color accent: paletteColors.accent || Commons.Color.accent
  readonly property color secondary: paletteColors.accentAlt || (player.themeMode === "light" ? "#924476" : "#e4b4d6")
  readonly property color muted: paletteColors.muted || Commons.Color.muted
  readonly property string family: "Adwaita Sans"
  readonly property var service: player
  function summon(id, payload) { openPage(JSON.parse(payload).page || "player") }
  function openPage(name) {
    Qt.inputMethod.hide()
    mode.close()
    if (name === "player" && !hasTrack) name = "stations"
    page = player.connected ? name : player.sessionPending ? "loading" : "setup"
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
  Core.Settings {
    id: drive
    location: Qt.resolvedUrl(AppPlatform.stateUrl + "/micro-pandora-view.ini")
    category: "CarPlay"
    property string history: "[]"
    property bool artworkFrame: true
    property bool liveStation: true
  }
  readonly property var recentPaths: {
    try {
      const paths = JSON.parse(drive.history)
      return Array.isArray(paths) ? paths.filter(path => player.stations.some(s => s.path === path)) : []
    } catch (e) { return [] }
  }
  // Wait for playback to start so a failed selection never becomes the default.
  readonly property string listeningTo: player.playing ? player.stationPath : ""
  onListeningToChanged: if (listeningTo) {
    drive.history = JSON.stringify([listeningTo, ...recentPaths.filter(p => p !== listeningTo)].slice(0, 6))
  }
  readonly property bool canPinStation: player.connected && player.currentPins.state === "ok"
    && player.stations.some(s => s.path === player.stationPath)
  readonly property var mediaTheme: ({ background: widgetRGB(base), foreground: widgetRGB(ink), accent: widgetRGB(accent) })
  readonly property string trackArtist: Api.metadataIsDistinct(player.artist, [player.title]) ? player.artist : ""
  readonly property string trackAlbum: Api.metadataIsDistinct(player.album, [player.title, player.artist]) ? player.album : ""
  // One snapshot for the Lock Screen, Control Center and cars without an app
  // scene. MediaPlayer advances its clock between state changes.
  readonly property string phoneMedia: JSON.stringify({
    track: carPlayTrack, title: player.title, artist: trackArtist, album: trackAlbum,
    stationPath: player.stationPath, station: player.stationName,
    duration: player.lengthSeconds, artUrl: player.artUrl, playing: player.playing,
    reconnecting: player.reconnecting, canSkip: player.canGoNext, canRate: player.canRate,
    loved: player.loved, thumbedDown: player.thumbedDown, canPin: canPinStation,
    pinned: player.isPinned(player.stationPath), theme: mediaTheme, frame: drive.artworkFrame
  })
  onPhoneMediaChanged: Qt.callLater(publishPhoneMedia)
  function publishPhoneMedia() {
    const state = JSON.parse(phoneMedia)
    state.elapsed = player.positionSeconds
    AppPlatform.publishPhoneMedia(JSON.stringify(state))
  }

  // Publish only changed rows while a CarPlay scene is attached.
  readonly property string carPlayStations: !AppPlatform.carPlayConnected ? "" :
    JSON.stringify(player.orderedStations.map(station => ({
      name: station.name || "Station", path: station.path,
      thumbnail: station.thumbnail || "", cachedThumbnail: player.savedStationCover(station.thumbnail),
      pinned: player.isPinned(station.path), recent: recentPaths.indexOf(station.path)
    })))
  readonly property var carPlayLyrics: {
    if (!AppPlatform.carPlayConnected || !player.lyricsOn || !player.connected) return []
    const pages = words.score.pages
    const active = words.page ? words.cue.page : -1
    const next = words.nextPage < 0 ? pages.length : words.nextPage
    const first = Math.max(0, (active >= 0 ? active : next) - 2)
    return pages.slice(first, first + 10).map((page, index) =>
      (first + index === active ? "♪  " : "") + page.text)
  }
  readonly property string carPlayTrack: player.status.trackId || ""
  property int completedStationPicks: 0
  readonly property bool carPlayLoading: player.sessionPending || !!player.status.stationsPending
  function widgetRGB(color) {
    return (Math.round(color.r * 255) << 16) | (Math.round(color.g * 255) << 8) | Math.round(color.b * 255)
  }
  // Swift keeps the full index in the app. Only a page of shortcuts and
  // compact now-playing data go to the extension.
  readonly property var widgetStations: player.orderedStations.map(s => ({
    path: s.path, name: s.name || "Station", pinned: player.isPinned(s.path)
  }))
  readonly property string widgetState: !AppPlatform.widgetsEnabled ? "" : JSON.stringify({
    liveStation: drive.liveStation,
    connected: player.connected,
    loading: carPlayLoading,
    track: carPlayTrack,
    title: player.title,
    artist: trackArtist,
    album: trackAlbum,
    duration: player.lengthSeconds,
    station: player.stationName,
    stationPath: player.stationPath,
    playing: player.playing,
    reconnecting: player.reconnecting,
    canSkip: player.canGoNext,
    canRate: player.canRate,
    canSnooze: player.canSnooze,
    canPin: canPinStation,
    pinned: player.isPinned(player.stationPath),
    loved: player.loved,
    thumbedDown: player.thumbedDown,
    theme: mediaTheme,
    lastStation: widgetStations.find(s => s.path === recentPaths[0]),
    recentStations: recentPaths.slice(0, 3).map(path => widgetStations.find(s => s.path === path)).filter(Boolean),
    stations: widgetStations
  })
  readonly property string widgetCover: AppPlatform.widgetsEnabled ? player.artUrl : ""
  onWidgetStateChanged: Qt.callLater(publishWidget)
  onWidgetCoverChanged: Qt.callLater(publishWidget)
  function publishWidget() {
    if (!widgetState) return
    const state = JSON.parse(widgetState)
    state.elapsed = player.positionSeconds
    AppPlatform.publishWidgetState(JSON.stringify(state), widgetCover)
  }
  readonly property string carPlayState: !AppPlatform.carPlayConnected ? "" : JSON.stringify({
    connected: player.connected,
    loading: carPlayLoading,
    track: carPlayTrack,
    title: player.title,
    artist: trackArtist,
    album: trackAlbum,
    duration: player.lengthSeconds,
    artUrl: player.artUrl,
    stationName: Api.metadataIsDistinct(player.stationName, [player.title, player.artist, player.album])
      ? player.stationName : "",
    stationPath: player.stationPath,
    pinned: player.isPinned(player.stationPath),
    canPin: canPinStation,
    theme: mediaTheme,
    frame: drive.artworkFrame,
    playing: player.playing,
    reconnecting: player.reconnecting,
    canToggle: player.canTogglePlayback,
    canSkip: player.canGoNext,
    canRate: player.canRate,
    loved: player.loved,
    thumbedDown: player.thumbedDown,
    canSnooze: player.canSnooze,
    completedStationPicks: phone.completedStationPicks,
    modes: visualizer.modeNames,
    mode: visualizer.modeName,
    effect: visualizer.modeLabels[visualizer.displayMode],
    lyricsEnabled: player.lyricsOn,
    lyricState: player.lyricState,
    lines: carPlayLyrics
  })
  onCarPlayStationsChanged: Qt.callLater(publishCarPlayStations)
  onCarPlayStateChanged: Qt.callLater(publishCarPlayState)
  function publishCarPlayStations() {
    if (carPlayStations) AppPlatform.publishCarPlayStations(carPlayStations)
  }
  function publishCarPlayState() {
    if (!carPlayState) return
    // Take a progress snapshot on player changes, not on every audio tick.
    const state = JSON.parse(carPlayState)
    state.elapsed = player.positionSeconds
    AppPlatform.publishCarPlayState(JSON.stringify(state))
  }

  Connections {
    target: Qt.application
    function onStateChanged() {
      // A widget can begin playback with no foreground scene. ActivityKit
      // can start the Dashboard card when the phone next becomes active.
      if (Qt.application.state === Qt.ApplicationActive) Qt.callLater(phone.publishWidget)
    }
  }

  Connections {
    target: AppPlatform
    function onPlayerRequested(action, value) {
      if (action === "visualizer") {
        const id = visualizer.modeLabels.indexOf(value)
        if (id >= 0) player.visualizerMode = id
        return
      }
      if (!player.connected) return
      if (action === "refresh") { player.refreshLibrary(); return }
      if (action === "play" || action === "pin" || action === "addPin" || action === "removePin") {
        const station = player.stations.find(s => s.path === value)
        if (!station) return
        if (action !== "play") {
          if (phone.canPinStation && player.stationPath === value &&
              (action === "pin" || player.isPinned(value) === (action === "removePin"))) player.togglePin(station)
        } else library.playStation(value)
        return
      }
      if (!value || value !== phone.carPlayTrack) return
      if (action === "toggle") player.togglePlayback()
      else if (action === "stop") player.stopPlayback()
      else if (action === "resume") player.play()
      else if (action === "pause") player.pause()
      else if (action === "next") player.next()
      else if (action === "love") player.toggleLove()
      else if (action === "ban") player.ban()
      else if (action === "snooze") player.snooze()
    }
  }

  Shortcut {
    sequence: "Ctrl+F"
    context: Qt.WindowShortcut
    autoRepeat: false
    onActivated: phone.toggleFullscreen()
  }
  Shortcut {
    sequences: ["F", "/"]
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
    lyricsPanelVisible: phone.showingPlayer || AppPlatform.carPlayConnected
    onSessionPendingChanged: if (!connected && !sessionPending) Qt.callLater(function() {
      if (!player.connected && !player.sessionPending) phone.openPage("setup")
    })
    onConnectedChanged: {
      if (!connected && !nativeBackend.resumeAllowed) drive.history = "[]"
      if (connected && !phone.hasTrack) {
        phone.discover = false
        query.clear()
      }
      phone.openPage(connected ? (phone.hasTrack ? "player" : "stations") : "setup")
    }
    Component.onCompleted: Qt.callLater(function() { if (phone.page === "loading") phone.openPage("stations") })
    onStationPickPlaying: {
      if (AppPlatform.carPlayConnected) phone.completedStationPicks++
      if (phone.page === "stations") phone.openPage("player")
    }
  }

  Player.UpdateNotice {
    updater: player.updater
    surface: phone.base
    ink: phone.ink
    accent: phone.accent
    anchors.topMargin: SafeArea.margins.top + 12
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
    color: Commons.Util.alpha(phone.base, phone.page === "player" ? 0.32 : phone.page === "stations" ? 0.57 : 0.82)
  }

  Player.DeckSurface {
    visible: phone.page === "stations"
    x: phoneLibrary.parent.x + phoneLibrary.x - 6
    y: phoneLibrary.parent.y + phoneLibrary.y - 6
    width: phoneLibrary.width + 12
    height: phoneLibrary.height + 12
    baseColor: phone.base
    accent: phone.accent
    secondaryAccent: phone.secondary
    materialOpacity: 0.72
    themed: true
    litEdge: true
    radius: 16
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
        tooltipText: phone.page === "manage" ? "Back" : phone.page === "player" ? "Stations" : "Now playing"
        visible: player.connected && (phone.page !== "stations" || phone.hasTrack)
        enabled: !editor.busy
        onClicked: {
          if (phone.page === "manage" && editor.target) editor.cancel()
          else phone.openPage(phone.page === "manage" ? "setup" : phone.page === "player" ? "stations" : "player")
        }
      }

      Label {
        anchors.centerIn: parent
        width: parent.width
        visible: phone.page !== "player"
        font.pixelSize: 21
        font.weight: Font.DemiBold
        text: phone.page === "manage" ? "Manage stations" : phone.page === "setup" ? "Preferences" : phone.page === "stations" ? "Stations" : ""
      }

      RowLayout {
        anchors.centerIn: parent
        visible: phone.page === "player"
        spacing: 3

        Action {
          glyphText: "󰎈"
          foreground: player.lyricsOn ? phone.accent : phone.muted
          color: Commons.Util.alpha(phone.ink, hot ? 0.14 : 0.07)
          borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.ink, 0.14), 1)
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
        id: preferencesAction
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: phone.page === "player" || phone.page === "stations"
        glyphText: "󰒓"
        tooltipText: "Preferences"
        onClicked: phone.openPage("setup")
      }
    }

    Label {
      visible: text !== ""
      text: player.reconnecting ? "Waiting for service… Playback will resume automatically." : player.lastError
      wrapMode: Text.Wrap
      Layout.fillWidth: true
      color: player.reconnecting ? phone.ink : Commons.Color.urgent
    }

    Label {
      Layout.fillWidth: true
      Layout.fillHeight: true
      verticalAlignment: Text.AlignVCenter
      visible: phone.page === "loading"
      text: "Loading stations…"
    }

    Player.StationManager {
      id: editor
      panel: library
      visible: phone.page === "manage"
      Layout.fillWidth: true
      Layout.fillHeight: true
    }

    Player.PlayerSettings {
      phoneAppearance: true
      artworkFrame: drive.artworkFrame
      onFrameRequested: enabled => drive.artworkFrame = enabled
      liveStationEnabled: AppPlatform.widgetsEnabled
      liveStation: drive.liveStation
      onLiveStationRequested: enabled => drive.liveStation = enabled
      carPlayStatus: AppPlatform.carPlayConnected ? "CarPlay connected"
        : AppPlatform.carPlayAvailable ? "CarPlay app" : AppPlatform.widgetsEnabled ? "CarPlay widgets" : "Now Playing"
      carPlayHint: (AppPlatform.carPlayAvailable
        ? "Find Micro-Pandora in your car’s Customize list. " : "")
        + (AppPlatform.widgetsEnabled
           ? "Add Player, Drive, Stations or Recents in Settings → General → CarPlay → your car → Widgets. " : "")
        + "Start a station to use Now Playing in the car."
      onManageStations: phone.openPage("manage")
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
      id: phoneLibrary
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
            else if (text.trim() && stationList.rows.length) {
              library.playStation(stationList.rows[0].path)
            } else if (text.trim()) {
              phone.discover = true
              player.searchPandoraMusic(text)
            }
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
             : player.status.stationsPending ? "Loading stations…"
             : !player.stations.length ? "Tap + to add a station"
             : !stationList.rows.length ? "No matches. Press Return to search Pandora." : ""
      }
      Player.StationDeck {
        visible: phone.showCards
        panel: library
        Layout.fillWidth: true
        Layout.fillHeight: true
        touchLayout: true
      }
      Player.StationList {
        visible: !phone.showCards
        id: stationList
        Layout.fillHeight: true
        Layout.fillWidth: true
        service: player
        spacing: 4
        rows: phone.discover ? player.musicSearchResults : Api.filterStations(player.orderedStations, query.text)
        reorderable: !phone.discover && !query.text.trim() && !player.creatingStation
        delegate: Item {
          id: stationRowItem
          required property int index
          required property var station
          readonly property string stationPath: station.path || ""
          readonly property string stationName: station.name || station.title || ""
          width: ListView.view.width
          height: 46

          RowLayout {
            anchors.fill: parent
            Player.StationHandle {
              view: stationList
              rowIndex: stationRowItem.index
              tone: phone.muted
            }
            Player.StationTile {
              Layout.fillWidth: true
              Layout.fillHeight: true
              text: stationName
              stationRow: true
              thumbnail: stationRowItem.station.thumbnail || ""
              cachedThumbnail: !phone.discover ? player.savedStationCover(thumbnail) : ""
              foreground: phone.ink
              accent: phone.accent
              fontSize: 16
              currentStation: !!stationPath && stationPath === player.stationPath
              playingStation: currentStation && player.playing
              enabled: !player.creatingStation
              onClicked: {
                if (phone.discover) player.createPandoraStation(stationRowItem.station.musicId, true)
                else library.playStation(stationPath)
              }
            }
            Action {
              visible: !phone.discover
              glyphText: "󰐃"
              active: player.isPinned(stationPath)
              tooltipText: active ? "Unpin" : "Pin"
              foreground: active ? phone.accent : phone.muted
              onClicked: player.togglePin(stationRowItem.station)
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
        objectName: "playerVisualizer"
        anchors.fill: parent
        active: phone.showingPlayer
        rotationVisible: active || AppPlatform.carPlayConnected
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
        active: visible && phone.showingPlayer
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
          visible: !!player.title && Api.metadataIsDistinct(player.stationName, [player.title, player.artist, player.album])
          text: player.stationName
          color: phone.secondary
          font.pixelSize: 13
        }
      }
    }

    Player.DeckSurface {
      visible: player.connected && phone.page !== "manage" && !Qt.inputMethod.visible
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
            objectName: "playerThumbDownButton"
            Layout.alignment: Qt.AlignHCenter
            glyphText: "󰔒"
            tooltipText: "Thumbs down"
            enabled: player.canRate
            active: player.thumbedDown
            onClicked: player.ban()
          }
          Player.SnoozeButton {
            objectName: "playerSnoozeButton"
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
            glyphText: player.canPause ? "󰏤" : "󰐊"
            tooltipText: player.reconnecting ? "Cancel automatic resume" : player.playing ? "Pause" : "Play"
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
            objectName: "playerThumbUpButton"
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
