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
  property bool expandedVisualizer: false
  onPageChanged: if (page !== "player") expandedVisualizer = false
  readonly property bool hasTrack: player.playerAvailable
  onHasTrackChanged: {
    if (!hasTrack && page === "player") openPage("stations")
    else if (hasTrack && page === "stations" && player.autoHideStations) openPage("player")
  }
  readonly property bool showCards: page === "stations" && !hasTrack && !query.text.trim()
  QtObject {
    id: library
    readonly property var service: player
    readonly property color foreground: phone.ink
    readonly property color muted: phone.muted
    readonly property color surface: phone.surface
    readonly property color selectionAccent: phone.selectionAccent
    readonly property color accentAlt: phone.secondary
    readonly property string displayFamily: phone.family
    readonly property string stationFilter: phone.page === "manage" ? "" : query.text
    readonly property var filteredStations: Api.filterStations(player.orderedStations, stationFilter)
    readonly property var resumeStation: player.orderedStations.find(s => s.path === phone.recentPaths[0])
        || player.orderedStations[0]
    property int stationCursor: -1
    function playStation(path) {
      if (player.pendingStationPick !== path) player.activateStation(path)
    }
  }
  Player.PandoraStationHelp {
    id: stationHelp
    onStationAdded: message => notice.showMessage(message)
    service: player
    ink: phone.ink
    surface: phone.base
    accent: phone.accent
    fontFamily: phone.family
  }
  readonly property bool pandoraStationHelpOpen: stationHelp.visible
  function showPandoraStationHelp() {
    stationHelp.present(activeFocusItem, library.filteredStations.length ? "" : query.text)
  }

  property string manageReturn: "setup"
  property int fullscreenRestoreVisibility: Window.Windowed
  // A desktop preview can be visible alongside other apps without keyboard focus.
  readonly property bool showingPlayer: visible && page === "player"
    && (Qt.platform.os !== "ios" || Qt.application.state === Qt.ApplicationActive)
  // Give playback and the wake transition priority over optional effects.
  Timer {
    id: visualizerWarmup
    interval: 250
  }
  onShowingPlayerChanged: if (showingPlayer && Qt.platform.os === "ios") visualizerWarmup.restart()
  readonly property var paletteColors: player.useOmarchyTheme ? ({}) : player.artPalette
  readonly property color base: paletteColors.background || Commons.Color.background
  readonly property color ink: paletteColors.foreground || Commons.Color.foreground
  readonly property color accent: paletteColors.accent || Commons.Color.accent
  readonly property color secondary: paletteColors.accentAlt || Qt.tint(accent, Commons.Util.alpha(ink, 0.36))
  readonly property color selectionAccent: player.useOmarchyTheme ? accent : paletteColors.volumeAccent || secondary
  readonly property color detailAccent: paletteColors.detailAccent || accent
  readonly property color muted: paletteColors.muted
    ? Qt.tint(paletteColors.muted, Commons.Util.alpha(ink, 0.27))
    : Qt.tint(ink, Commons.Util.alpha(base, 0.23))
  readonly property color surface: player.useOmarchyTheme ? base : Qt.tint(base, Qt.rgba(0, 0, 0, 0.35))
  readonly property color controlSurface: player.useOmarchyTheme ? base : "#05070a"
  readonly property bool compact: width < 375
  readonly property string family: "Adwaita Sans"
  readonly property var service: player
  function summon(id, payload) { openPage(JSON.parse(payload).page || "player") }
  function openPage(name) {
    Qt.inputMethod.hide()
    mode.close()
    if (name === "player" && !hasTrack) name = "stations"
    if (name === "manage" && page !== "manage") manageReturn = page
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
    property bool liveStation: false
    property string stationCardSize: "Wide"
    property bool keepCards: false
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
  readonly property var currentStation: player.stations.find(s => s.path === player.stationPath)
  // Keep the artwork and palette paired even if the station photo arrives
  // before the album. Only local files cross into the native renderer.
  readonly property var playerArt: ({
    fallback: !player.artUrl && currentStation?.thumbnail ? player.savedStationCover(currentStation.thumbnail) : "",
    backdrop: player.useOmarchyTheme ? "" : player.backdropUrl,
    secondary: widgetRGB(secondary),
    style: player.visualizerMode,
    display: visualizer.displayMode
  })
  // One snapshot for the Lock Screen, Control Center and cars without an app
  // scene. MediaPlayer advances its clock between state changes.
  readonly property string phoneMedia: JSON.stringify({
    track: carPlayTrack, title: player.title, artist: trackArtist, album: trackAlbum,
    stream: player.status.isAd ? "" : player.nativeAudioStream,
    stationPath: player.stationPath, station: player.stationName,
    duration: player.lengthSeconds, artUrl: player.artUrl, playing: player.playing,
    reconnecting: player.reconnecting, canSkip: player.canGoNext, canRate: player.canRate,
    loved: player.loved, thumbedDown: player.thumbedDown, canPin: canPinStation,
    pinned: player.isPinned(player.stationPath), theme: mediaTheme, frame: drive.artworkFrame, art: playerArt
  })
  onPhoneMediaChanged: Qt.callLater(publishPhoneMedia)
  function publishPhoneMedia() {
    const state = JSON.parse(phoneMedia)
    state.elapsed = player.positionSeconds
    AppPlatform.publishPhoneMedia(JSON.stringify(state))
  }

  // Publish only changed rows while a CarPlay scene is attached.
  // Match StationDeck's resting surface and the selected StationTile wash.
  readonly property var stationPalette: ({
    card: widgetRGB(Qt.tint(surface, Commons.Util.alpha(selectionAccent, 0.055))),
    selected: widgetRGB(Qt.tint(surface, Commons.Util.alpha(selectionAccent, 0.30))),
    pin: widgetRGB(selectionAccent), text: widgetRGB(ink)
  })
  readonly property string carPlayStations: !AppPlatform.carPlayConnected ? "" :
    JSON.stringify(player.orderedStations.map(station => ({
      name: station.name || "Station", path: station.path,
      radio: /.+ Radio$/i.test(station.name || ""),
      thumbnail: station.thumbnail || "", cachedThumbnail: player.savedStationCover(station.thumbnail),
      pinned: player.isPinned(station.path), recent: recentPaths.indexOf(station.path)
    })))
  readonly property string carPlayTrack: player.status.trackId || ""
  readonly property bool starting: !!carPlayTrack && player.status.status === "Stopped"
  property bool skipping: false
  onCarPlayTrackChanged: skipping = false
  Timer {
    interval: 12000
    running: phone.skipping
    onTriggered: phone.skipping = false
  }
  property int completedStationPicks: 0
  readonly property bool carPlayLoading: player.sessionPending || !!player.status.stationsPending
  function widgetRGB(color) {
    return (Math.round(color.r * 255) << 16) | (Math.round(color.g * 255) << 8) | Math.round(color.b * 255)
  }
  // Playback and album art come directly from the audio worker, including
  // while the phone sleeps. Swift pages the library into compact shortcuts.
  // Only the app can browse a preview. Keep extensions on their existing
  // loading state until Pandora has confirmed the full library.
  readonly property bool previewingStations: player.status.stationPreview === true
  readonly property var widgetStations: previewingStations ? [] : player.orderedStations.map(s => ({
    path: s.path, name: s.name || "Station", pinned: player.isPinned(s.path)
  }))
  readonly property string widgetState: !AppPlatform.widgetsEnabled ? "" : JSON.stringify({
    restoring: player.sessionPending || previewingStations,
    liveStation: drive.liveStation,
    canEditPins: !previewingStations && player.connected && player.currentPins.state === "ok",
    theme: mediaTheme,
    recentStations: recentPaths.slice(0, 3).map(path => widgetStations.find(s => s.path === path)).filter(Boolean),
    stations: widgetStations,
    idleCover: !previewingStations && !carPlayTrack && player.connected && library.resumeStation?.thumbnail
      ? player.savedStationCover(library.resumeStation.thumbnail) : ""
  })
  onWidgetStateChanged: Qt.callLater(publishWidget)
  function publishWidget() {
    if (widgetState) AppPlatform.publishWidgetPreferences(widgetState)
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
    stationPalette: stationPalette,
    cardSize: drive.stationCardSize,
    keepCards: drive.keepCards,
    canEditPins: !previewingStations && player.connected && player.currentPins.state === "ok",
    frame: drive.artworkFrame,
    art: playerArt,
    styles: visualizer.modeOrder.map(id => ({ id: id, name: visualizer.modeLabels[id] })),
    stream: player.status.isAd ? "" : player.nativeAudioStream,
    playing: player.playing,
    reconnecting: player.reconnecting,
    starting: phone.starting,
    canToggle: phone.starting || player.canTogglePlayback,
    canSkip: player.canGoNext,
    canRate: player.canRate,
    loved: player.loved,
    thumbedDown: player.thumbedDown,
    canSnooze: player.canSnooze,
    completedStationPicks: phone.completedStationPicks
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
    function onWidgetStationPicked(path) {
      // Navigation only. The widget has already queued the station.
      player.pendingStationPick = path
      player.finishStationPickIfPlaying()
    }
    function onPlayerRequested(action, value) {
      if (!player.connected) return
      if ((action === "style" || action === "visualizer") && AppPlatform.carPlayConnected) {
        const id = visualizer.modeOrder.find(i => action === "style" ? String(i) === value : visualizer.modeLabels[i] === value)
        if (id === visualizer.randomId && player.visualizerMode === id) visualizer.advanceRandom()
        else if (id !== undefined) player.visualizerMode = id
        return
      }
      if (action === "refresh") { player.refreshLibrary(); return }
      if (action === "cardSize" && AppPlatform.carPlayConnected) {
        if (["Wide", "Square", "Compact"].includes(value)) drive.stationCardSize = value
        return
      }
      if (action === "keepCards" && AppPlatform.carPlayConnected) {
        if (value === "yes" || value === "no") drive.keepCards = value === "yes"
        return
      }
      if ((action === "pinStation" || action === "unpinStation") && AppPlatform.carPlayConnected) {
        const station = player.stations.find(s => s.path === value)
        if (station && player.currentPins.state === "ok" && player.isPinned(value) === (action === "unpinStation"))
          player.togglePin(station)
        return
      }
      if (action === "play" || action === "pin" || action === "addPin" || action === "removePin") {
        const station = player.stations.find(s => s.path === value)
        if (!station) return
        if (action !== "play") {
          if (phone.canPinStation && player.stationPath === value &&
              (action === "pin" || player.isPinned(value) === (action === "removePin"))) player.togglePin(station)
        } else library.playStation(value)
        return
      }
    }
  }

  Shortcut {
    sequence: "Ctrl+F"
    context: Qt.WindowShortcut
    autoRepeat: false
    enabled: !stationHelp.visible
    onActivated: phone.toggleFullscreen()
  }
  Shortcut {
    sequences: ["F", "/"]
    context: Qt.WindowShortcut
    autoRepeat: false
    enabled: !stationHelp.visible && !phone.textEntryFocused()
    onActivated: phone.focusFind()
  }
  Shortcut {
    sequence: "P"
    context: Qt.WindowShortcut
    autoRepeat: false
    enabled: !stationHelp.visible && !phone.textEntryFocused()
    onActivated: phone.openPage("setup")
  }

  Player.Service {
    id: player
    shell: phone
    manifest: AppManifest
    lyricsPanelVisible: phone.showingPlayer
    onLastErrorChanged: if (lastError) phone.skipping = false
    onReconnectingChanged: if (reconnecting) phone.skipping = false
    onSessionPendingChanged: if (!connected && !sessionPending) Qt.callLater(function() {
      if (!player.connected && !player.sessionPending) phone.openPage("setup")
    })
    onConnectedChanged: {
      if (!connected && !nativeBackend.resumeAllowed) drive.history = "[]"
      if (connected && !phone.hasTrack) {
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
    id: notice
    updater: player.updater
    surface: phone.base
    ink: phone.ink
    accent: phone.accent
    anchors.topMargin: SafeArea.margins.top + 12
  }

  Player.AlbumBackdrop {
    id: backdrop
    anchors.fill: parent
    fullWindow: true
    holdArtworkDuringGap: false
    baseColor: phone.base
    secondaryColor: phone.paletteColors.backgroundAlt || phone.base
    artSource: player.artUrl
    backdropSource: player.backdropUrl
    showArtwork: !player.useOmarchyTheme && player.connected
  }
  Rectangle {
    anchors.fill: parent
    color: Commons.Util.alpha(phone.surface, phone.page === "player" ? 0.16 : phone.page === "stations" ? 0.57 : 0.82)
  }

  component Action: Player.TransportButton {
    // Keep the full touch target compact so the visualizer has more room.
    controlSize: 44
    glyphSize: 20
    foreground: phone.ink
    accent: phone.accent
    accentAlt: phone.secondary
  }
  component HeaderButton: Player.PlayerButton {
    Layout.preferredHeight: 44
    fontFamily: phone.family
    fontSize: 14
    iconSize: 16
    horizontalPadding: 9
    radius: 11
    foreground: phone.ink
    accent: phone.secondary
    color: Qt.tint(Commons.Util.alpha(phone.controlSurface, 0.78),
                   Commons.Util.alpha(phone.secondary, hot ? 0.18 : active ? 0.12 : 0))
    borderSpec: Commons.Border.flat(Commons.Util.alpha(active ? phone.secondary : phone.ink, active ? 0.4 : 0.18), 1)
  }
  component LibraryTab: Player.PlayerButton {
    Layout.fillWidth: true
    Layout.preferredHeight: 42
    horizontalPadding: 4
    verticalPadding: 0
    radius: 8
    fontFamily: phone.family
    fontSize: phone.compact ? 13 : 14
    iconSize: 14
    foreground: active ? phone.ink : phone.muted
    accent: phone.secondary
    color: Commons.Util.alpha(accent, active ? 0.22 : hot ? 0.11 : 0)
    borderSpec: active ? Commons.Border.flat(Commons.Util.alpha(accent, 0.38), 1) : Commons.Border.none()
    Accessible.checkable: true
    Accessible.checked: active
  }
  // The compact transport and immersive header keep fixed-height rows.
  // The main player can also wrap before it needs to scroll.
  component TrackLabel: Player.FullLabel {
    font.family: phone.family
    color: phone.ink
    horizontalAlignment: Text.AlignHCenter
    autoScroll: !Commons.Style.reduceMotion
  }
  component Label: Text {
    font.family: phone.family
    font.pixelSize: 17
    color: phone.ink
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignHCenter
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.topMargin: SafeArea.margins.top + 7
    anchors.leftMargin: SafeArea.margins.left + (phone.page === "stations" ? 6 : 12)
    anchors.rightMargin: SafeArea.margins.right + (phone.page === "stations" ? 6 : 12)
    anchors.bottomMargin: Math.max(SafeArea.margins.bottom + 8,
      Qt.inputMethod.visible && phone.page !== "player" ? Qt.inputMethod.keyboardRectangle.height : 0)
    spacing: 9

    RowLayout {
      z: 10
      Layout.fillWidth: true
      Layout.preferredHeight: 44
      spacing: phone.compact ? 4 : 7

      HeaderButton {
        id: pageAction
        objectName: "phonePageAction"
        readonly property bool libraryButton: phone.page === "player"
        visible: player.connected && (phone.page !== "stations" || phone.hasTrack)
        enabled: !editor.busy
        iconText: libraryButton ? "" : "󰁍"
        horizontalPadding: libraryButton ? 11 : 9
        leftAlign: true
        leftPadding: libraryButton ? 32 : horizontalPadding
        Layout.preferredWidth: libraryButton ? 99 : implicitWidth
        Rectangle {
          visible: pageAction.libraryButton
          anchors.left: parent.left
          anchors.leftMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          width: 16
          height: 13
          radius: 2
          color: "transparent"
          border.color: phone.secondary
          Rectangle {
            x: 2
            y: 2
            width: 4
            height: 9
            color: Commons.Util.alpha(phone.secondary, 0.52)
          }
        }
        text: libraryButton ? "Stations" : phone.page === "manage" ? "Back"
              : phone.hasTrack ? "Now playing" : "Stations"
        onClicked: {
          if (phone.page === "manage" && editor.target) editor.cancel()
          else phone.openPage(phone.page === "manage" ? phone.manageReturn
                              : libraryButton || !phone.hasTrack ? "stations" : "player")
        }
      }
      Label {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        horizontalAlignment: Text.AlignLeft
        leftPadding: 4
        visible: phone.page !== "player"
        font.pixelSize: phone.compact ? 19 : 22
        font.weight: Font.DemiBold
        text: phone.page === "manage" ? "Manage stations" : phone.page === "setup" ? "Preferences"
              : phone.page === "stations" ? (player.pendingStationPick ? "Starting station…" : "Stations") : ""
      }
      Player.ModePicker {
        id: mode
        objectName: "phoneVisualizerPicker"
        touchLayout: true
        effectName: visualizer.modeLabels[visualizer.displayMode] || ""
        visible: phone.page === "player"
        modes: visualizer.modeNames
        current: visualizer.modeSlot
        foreground: phone.ink
        muted: phone.muted
        accent: phone.accent
        controlSurface: phone.controlSurface
        Layout.fillWidth: true
        Layout.minimumWidth: 108
        Layout.preferredHeight: 44
        onChosen: slot => player.visualizerMode = visualizer.modeOrder[slot]
      }
      HeaderButton {
        objectName: "lyricsTogglePill"
        visible: phone.page === "player"
        Layout.minimumWidth: 44
        text: phone.compact ? "" : "Lyrics"
        iconText: "󰎈"
        foreground: player.lyricsOn ? phone.ink : phone.muted
        tooltipText: "Synced lyrics"
        active: player.lyricsOn
        Accessible.checkable: true
        Accessible.checked: active
        onClicked: player.lyricsOn = !player.lyricsOn
      }
      Ui.BorderSurface {
        objectName: "headerActionsPill"
        visible: phone.page === "player" || phone.page === "stations"
        Layout.preferredWidth: toolbar.implicitWidth + 2
        Layout.preferredHeight: 44
        radius: 12
        color: Commons.Util.alpha(phone.controlSurface, 0.78)
        borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.ink, 0.16), 1)
        Row {
          id: toolbar
          anchors.centerIn: parent
          Action {
            id: preferencesAction
            objectName: "headerPreferencesButton"
            glyphText: "󰒓"
            tooltipText: "Preferences"
            onClicked: phone.openPage("setup")
          }
          Action {
            visible: phone.page === "stations"
            objectName: "phoneRefreshStations"
            glyphText: "󰑐"
            tooltipText: "Refresh stations"
            enabled: player.connected && !phone.carPlayLoading
            onClicked: player.refreshLibrary()
          }
        }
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
           ? "In Settings → General → CarPlay → your car → Widgets → Add Widgets, choose Micro-Pandora. Try Station Dial to switch stations. " : "")
        + (AppPlatform.carPlayAvailable
          ? "Tap the waveform in Now Playing for visualizers. Compatible cars also offer video while parked."
          : "Start a station to use Now Playing in the car.")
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
      spacing: 9

      RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Ui.TextField {
          id: query
          Layout.fillWidth: true
          Layout.minimumWidth: 1
          Layout.preferredHeight: 46
          objectName: "phoneStationFilter"
          placeholderText: "Filter your stations by any words…"
          Accessible.name: "Search stations"
          foreground: phone.ink
          accent: phone.selectionAccent
          font.family: phone.family
          font.pixelSize: 16
          rightPadding: clearQuery.visible ? 44 : horizontalPadding
          maximumLength: 128
          background: Ui.BorderSurface {
            radius: 10
            color: Qt.tint(phone.surface, Commons.Util.alpha(phone.selectionAccent, 0.065))
            borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.selectionAccent, query.activeFocus ? 0.6 : 0.28), 1)
          }
          Action {
            id: clearQuery
            visible: !!query.text.length
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            glyphText: "󰅖"
            glyphSize: 17
            foreground: phone.muted
            tooltipText: "Clear search"
            onClicked: {
              query.clear()
              query.forceActiveFocus()
            }
          }
          onAccepted: {
            if (text.trim() && stationList.rows.length)
              library.playStation(stationList.rows[0].path)
            else if (text.trim() && !player.status.stationsPending) {
              phone.showPandoraStationHelp()
              return
            }
            Qt.inputMethod.hide()
          }
        }
      }
      Player.DeckSurface {
        objectName: "stationsDeck"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        baseColor: Qt.tint(phone.surface, Commons.Util.alpha(phone.selectionAccent, 0.08))
        accent: phone.secondary
        secondaryAccent: phone.detailAccent
        themed: true
        litEdge: true
        radius: 16
        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 5
          spacing: 6
          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Ui.BorderSurface {
              Layout.fillWidth: true
              Layout.preferredHeight: 48
              radius: 11
              color: Commons.Util.alpha(phone.controlSurface, 0.52)
              borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.ink, 0.14), 1)
              RowLayout {
                anchors.fill: parent
                anchors.margins: 3
                spacing: 2
                LibraryTab {
                  objectName: "yourStationsTab"
                  text: "Your stations"
                  iconText: phone.compact ? "" : "󰐹"
                  active: true
                  onClicked: { query.clear(); Qt.inputMethod.hide() }
                }
                LibraryTab {
                  objectName: "phoneAddStationButton"
                  text: "Add station"
                  iconText: phone.compact ? "" : "󰐕"
                  active: stationHelp.visible
                  accent: phone.accent
                  onClicked: phone.showPandoraStationHelp()
                }
                LibraryTab {
                  objectName: "manageStations"
                  text: "Manage"
                  onClicked: phone.openPage("manage")
                }
              }
            }
            Label {
              visible: !phone.compact
              Layout.rightMargin: 4
              text: String(library.filteredStations.length)
              font.pixelSize: 13
              font.family: Commons.Style.font.family
              color: phone.secondary
              Accessible.name: text + " stations"
            }
          }
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Commons.Util.alpha(phone.ink, 0.10)
          }
          Label {
            visible: !!text
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: player.status.stationsPending && !library.filteredStations.length ? "Loading stations…"
                 : !player.stations.length ? "Choose Add station to get started"
                 : !library.filteredStations.length ? "No saved stations match your search. Choose Add station for help." : ""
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
            rows: library.filteredStations
            reorderable: !query.text.trim()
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
                  rowTitle: stationName
                  stationRow: true
                  thumbnail: stationRowItem.station.thumbnail || ""
                  cachedThumbnail: player.savedStationCover(thumbnail, true)
                  foreground: phone.ink
                  accent: phone.accent
                  fontSize: 16
                  currentStation: !!stationPath && stationPath === player.stationPath
                  playingStation: currentStation && player.playing
                  onClicked: library.playStation(stationPath)
                }
                Action {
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
      }
    }

    Ui.BorderSurface {
      id: stage
      objectName: "phonePlayerStage"
      visible: phone.page === "player"
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.minimumHeight: 0
      radius: 18
      color: "transparent"
      borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.secondary, 0.26), 1)
      readonly property bool shortStage: height < 490
      Player.StageAtmosphere {
        orbitGlow: visualizer.orbitGlow
        anchors.fill: parent
        anchors.margins: 2
        baseColor: phone.base
        primary: phone.accent
        secondary: phone.secondary
        bounceLight: phone.detailAccent
        artworkVisible: backdrop.silhouetteReady
        horizon: 0.69
        mode: visualizer.displayMode
        cornerRadius: 16
      }

      // Keep the Mac player's title, artist and station together over the album backdrop.
      Canvas {
        x: (stage.width - width) / 2
        y: stageStack.y + trackDetails.y + (trackDetails.height - height) / 2
        width: trackDetails.width * 1.28
        height: trackDetails.height * 1.6
        visible: backdrop.silhouetteReady && !phone.expandedVisualizer
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
          if (width <= 0 || height <= 0) return
          const ctx = getContext("2d")
          ctx.reset()
          ctx.scale(width, height)
          const shade = ctx.createRadialGradient(0.5, 0.5, 0, 0.5, 0.5, 0.5)
          shade.addColorStop(0, "#b005070a")
          shade.addColorStop(0.54, "#8205070a")
          shade.addColorStop(1, "#0005070a")
          ctx.fillStyle = shade
          ctx.fillRect(0, 0, 1, 1)
        }
      }
      ColumnLayout {
        id: stageStack
        anchors.fill: parent
        anchors.leftMargin: 9
        anchors.rightMargin: 9
        anchors.topMargin: stage.shortStage ? 9 : 18
        anchors.bottomMargin: 7
        spacing: stage.shortStage ? 3 : 7
        Item {
          visible: !phone.expandedVisualizer
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.minimumHeight: 0
          Layout.preferredHeight: 280
          Player.AlbumFrame {
            id: art
            anchors.centerIn: parent
            width: Math.floor(Math.max(0, Math.min(parent.width * 0.85, parent.height)))
            height: width
            radius: 14
            tinted: true
            glow: cover.hasArtwork && visible
            foreground: phone.ink
            accent: phone.accent
            accentAlt: phone.paletteColors.artAccent || phone.secondary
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

        Column {
          id: trackDetails
          visible: !phone.expandedVisualizer
          Layout.fillWidth: true
          Layout.minimumHeight: implicitHeight
          spacing: stage.shortStage ? 1 : 3
          TrackLabel {
            staticLines: stage.shortStage ? 1 : 2
            objectName: "nowPlayingTitle"
            width: parent.width
            text: player.title || player.stationName
            font.pixelSize: stage.shortStage ? 24 : 31
            font.weight: Font.Bold
            style: backdrop.silhouetteReady ? Text.Raised : Text.Normal
            styleColor: "#72000000"
          }
          TrackLabel {
            objectName: "nowPlayingArtist"
            staticLines: stage.shortStage ? 1 : 2
            width: parent.width
            visible: !!text
            text: phone.trackArtist
            font.pixelSize: stage.shortStage ? 17 : 20
            font.weight: Font.Medium
          }
          TrackLabel {
            objectName: "nowPlayingAlbum"
            staticLines: stage.shortStage ? 1 : 2
            width: parent.width
            visible: !!text
            text: phone.trackAlbum
            font.pixelSize: stage.shortStage ? 14 : 16
            color: phone.muted
          }
          Player.PlayerButton {
            id: stationBadge
            objectName: "phoneStationBadge"
            visible: !!player.title && Api.metadataIsDistinct(player.stationName,
              [player.title, player.artist, player.album])
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, stationCaption.implicitWidth + 70)
            height: 40
            radius: 20
            enabled: phone.canPinStation
            active: player.isPinned(player.stationPath)
            tooltipText: (active ? "Unpin " : "Pin ") + player.stationName
            Accessible.checkable: true
            Accessible.checked: active
            color: Qt.tint(Commons.Util.alpha(phone.controlSurface, 0.72), Commons.Util.alpha(phone.secondary, 0.16))
            borderSpec: Commons.Border.flat(Commons.Util.alpha(phone.secondary, 0.32), 1)
            onClicked: player.togglePin(player.stations.find(s => s.path === player.stationPath))
            Player.PlaybackIndicator {
              anchors.left: parent.left
              anchors.leftMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              width: 14
              height: 16
              playing: player.playing
              active: phone.showingPlayer && visible
              tone: phone.secondary
            }
            TrackLabel {
              id: stationCaption
              anchors.centerIn: parent
              width: parent.width - 66
              text: phone.skipping ? "Loading next song…" : phone.starting ? "Starting playback…" : player.stationName
              font.pixelSize: 14
              font.weight: Font.DemiBold
            }
            Label {
              anchors.right: parent.right
              anchors.rightMargin: 11
              anchors.verticalCenter: parent.verticalCenter
              text: stationBadge.active ? "󰐃" : "󰤱"
              font.family: Commons.Style.font.family
              color: phone.secondary
              font.pixelSize: 16
            }
          }
        }
        Player.Visualizer {
          id: visualizer
          orbitSwatches: player.artPalette?.swatches || []
          objectName: "playerVisualizer"
          visible: visualizing
          Layout.fillWidth: true
          Layout.fillHeight: phone.expandedVisualizer
          Layout.preferredHeight: Math.min(width * 0.52, stage.height * (words.visible ? 0.19 : 0.28))
          Layout.minimumHeight: 0
          active: phone.showingPlayer && !visualizerWarmup.running
          rotationVisible: active || AppPlatform.carPlayConnected
          playing: player.playing
          streamName: player.nativeAudioStream
          modeIndex: player.visualizerMode
          favoriteEffects: player.listening?.preferences.favoriteEffects || ""
          intensity: player.listening?.preferences.visualIntensity || 1
          visualizerMotion: player.motionChoice || "full"
          swatches: phone.paletteColors.swatches || [{color: phone.accent, weight: 1}, {color: phone.secondary, weight: 1}]
          backdropColor: phone.base
          lyricsBelow: words.visible
          centerHeight: phone.expandedVisualizer ? Math.min(height * 0.86, width * 0.93) : height * 0.82
          protectedWidth: phone.expandedVisualizer ? 0 : art.width
          onVisualizingChanged: if (!visualizing) phone.expandedVisualizer = false
          Accessible.role: Accessible.Button
          Accessible.name: phone.expandedVisualizer ? "Show album and song" : "Expand visualizer"
          Accessible.onPressAction: phone.expandedVisualizer = !phone.expandedVisualizer
          TapHandler { onTapped: phone.expandedVisualizer = !phone.expandedVisualizer }
          DragHandler {
            enabled: visualizer.visible && phone.showingPlayer
            target: null
            yAxis.enabled: false
            property point start
            onGrabChanged: (transition, point) => {
              if (transition === PointerDevice.GrabPassive) start = point.scenePosition
              if (transition !== PointerDevice.UngrabExclusive) return
              const dx = point.scenePosition.x - start.x
              const dy = point.scenePosition.y - start.y
              if (Math.abs(dx) < 36 || Math.abs(dx) < Math.abs(dy) * 1.5) return
              // Off removes this surface, so keep Off in the picker rather
              // than trapping the user at either end of the swipe cycle.
              const modes = visualizer.modeOrder.filter(id => id !== 3)
              const current = modes.indexOf(player.visualizerMode)
              const step = dx < 0 ? 1 : -1
              player.visualizerMode = modes[(current + step + modes.length) % modes.length]
            }
          }
          lyricWordIndex: words.current
          lyricSinging: words.singingNow
        }
        Player.LyricsStage {
          id: words
          active: visible && phone.showingPlayer
          touchLayout: true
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
      }
    }

    Player.DeckSurface {
      id: footer
      objectName: "phonePlayerFooter"
      visible: player.connected && phone.page !== "manage" && !Qt.inputMethod.visible
      Layout.fillWidth: true
      Layout.preferredHeight: !phone.hasTrack ? 76 : phone.page === "player"
          ? (player.volumeSupported ? 130 : 100) : 126
      baseColor: phone.surface
      accent: phone.secondary
      secondaryAccent: phone.detailAccent
      themed: true
      litEdge: true
      radius: 16
      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 2
        RowLayout {
          visible: phone.page !== "player"
          Layout.fillWidth: true
          spacing: 10
          Player.AlbumFrame {
            Layout.preferredWidth: phone.hasTrack ? 42 : 54
            Layout.preferredHeight: Layout.preferredWidth
            radius: 8
            color: phone.surface
            tinted: true
            foreground: phone.ink
            accent: phone.accent
            accentAlt: phone.secondary
            Player.FallbackCover {
              anchors.fill: parent
              anchors.margins: 2
              visible: !smallCover.hasArtwork
              baseColor: phone.base
              accent: phone.accent
              accentAlt: phone.secondary
            }
            Player.CoverTransition {
              id: smallCover
              anchors.fill: parent
              anchors.margins: 2
              requestedSource: phone.hasTrack ? player.artUrl : phone.recentPaths.length && library.resumeStation
                ? player.savedStationCover(library.resumeStation.thumbnail) : ""
              decodeSize: 160
            }
          }
          Column {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 2
            TrackLabel {
              width: parent.width
              horizontalAlignment: Text.AlignLeft
              text: phone.hasTrack ? player.title : phone.recentPaths.length && library.resumeStation
                ? library.resumeStation.name : "Nothing playing"
              font.pixelSize: 16
              font.weight: Font.DemiBold
            }
            TrackLabel {
              width: parent.width
              horizontalAlignment: Text.AlignLeft
              text: phone.hasTrack ? phone.trackArtist || phone.trackAlbum || player.stationName
                  : phone.recentPaths.length ? "Resume station" : "Choose a station to play"
              font.pixelSize: 13
              color: phone.muted
            }
          }
          Action {
            objectName: "phoneMiniPlayerAction"
            primary: !phone.hasTrack
            controlSize: phone.hasTrack ? 44 : 50
            glyphText: phone.hasTrack ? "" : "󰐊"
            Label {
              anchors.centerIn: parent
              visible: phone.hasTrack
              text: "›"
              color: phone.secondary
              font.pixelSize: 28
            }
            tooltipText: phone.hasTrack ? "Now playing" : "Play " + (library.resumeStation?.name || "station")
            enabled: phone.hasTrack || !!library.resumeStation
            onClicked: {
              if (phone.hasTrack) phone.openPage("player")
              else if (library.resumeStation) library.playStation(library.resumeStation.path)
            }
          }
        }
        RowLayout {
          // As on Android: ratings flank the strip; Snooze is a different
          // station-feedback operation from either thumb.
          objectName: "phoneRadioTransport"
          visible: phone.hasTrack
          Layout.alignment: Qt.AlignHCenter
          spacing: Math.max(4, Math.min(16, (phone.width - 300) / 4))
          Action {
            objectName: "playerThumbDownButton"
            Layout.alignment: Qt.AlignHCenter
            glyphText: player.thumbedDown ? "󰔑" : "󰔒"
            tooltipText: player.thumbedDown ? "Undo thumbs down" : "Thumbs down"
            enabled: player.canRate
            active: player.thumbedDown
            foreground: active ? Commons.Color.urgent : phone.ink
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
            objectName: "playerPlayButton"
            controlSize: phone.compact ? 52 : 58
            primary: true
            enabled: phone.starting || player.canTogglePlayback
            glyphText: player.canPause || phone.starting ? "󰏤" : "󰐊"
            tooltipText: player.reconnecting ? "Cancel automatic resume" : player.playing || phone.starting ? "Pause" : "Play"
            onClicked: {
              if (phone.starting) player.nativeBackend.pause()
              else player.togglePlayback()
            }
          }
          Action {
            objectName: "phoneSkip"
            Layout.alignment: Qt.AlignHCenter
            glyphText: "󰒭"
            tooltipText: "Skip forward"
            enabled: player.canGoNext && !phone.skipping
            onClicked: {
              phone.skipping = true
              player.next()
            }
          }
          Action {
            objectName: "playerThumbUpButton"
            Layout.alignment: Qt.AlignHCenter
            glyphText: player.loved ? "󰔓" : "󰔔"
            tooltipText: player.loved ? "Undo thumbs up" : "Thumbs up"
            enabled: player.canRate
            active: player.loved
            foreground: active ? Commons.Color.urgent : phone.ink
            onClicked: player.toggleLove()
          }
        }
        Player.ProgressTrack {
          visible: phone.page === "player"
          Layout.fillWidth: true
          Layout.preferredHeight: 19
          position: player.positionSeconds
          duration: player.lengthSeconds
          foreground: phone.ink
          muted: phone.muted
          accent: phone.accent
          accentAlt: phone.secondary
        }
        RowLayout {
          visible: phone.page === "player" && player.volumeSupported
          Layout.fillWidth: true
          Layout.preferredHeight: 28
          spacing: 7
          Label {
            text: player.volume > 0 ? "󰕾" : "󰝟"
            font.family: Commons.Style.font.family
            font.pixelSize: 17
            color: phone.selectionAccent
          }
          Player.PlaybackSlider {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            enabled: player.volumeSupported
            sourceValue: player.volume
            liveCommit: true
            fillColor: phone.selectionAccent
            knobColor: phone.ink
            onCommitted: value => player.setVolume(value)
          }
          Label {
            Layout.preferredWidth: 38
            text: Math.round(player.volume * 100) + "%"
            font.pixelSize: 12
            color: phone.muted
          }
        }
      }
    }
  }
}
