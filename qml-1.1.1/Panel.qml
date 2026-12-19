import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Api.js" as Api

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var service: null
  readonly property alias playerWindow: window
  property bool opened: false
  property bool closingFromHost: false
  property string currentTab: "nowplaying"
  property string stationMode: "library" // library, discover or manage
  property string stationFilter: ""
  property string discoverQuery: ""
  property real volumeBeforeMute: 0.5
  property int stationCursor: 0
  property int pinCursor: -1
  property string browseTarget: "nowplaying"
  property bool shortcutHelpOpen: false
  property Item shortcutReturnFocus: null
  property point shortcutSelection: Qt.point(-1, -1)

  function openShortcutHelp() {
    shortcutReturnFocus = keyRoot.Window.window ? keyRoot.Window.window.activeFocusItem : null
    shortcutSelection = shortcutReturnFocus && typeof shortcutReturnFocus.select === "function"
      ? Qt.point(shortcutReturnFocus.selectionStart, shortcutReturnFocus.selectionEnd) : Qt.point(-1, -1)
    shortcutHelpOpen = true
  }

  function dismissShortcutHelp() {
    shortcutHelpOpen = false
    if (shortcutReturnFocus && shortcutReturnFocus.visible && shortcutReturnFocus.enabled) {
      shortcutReturnFocus.forceActiveFocus()
      if (shortcutSelection.x >= 0 && shortcutSelection.y > shortcutSelection.x)
        shortcutReturnFocus.select(shortcutSelection.x, shortcutSelection.y)
    } else keyRoot.forceActiveFocus()
    shortcutReturnFocus = null
  }
  property bool localLyricsOn: true
  property bool lyricsOn: service && service.lyricsOn !== undefined ? service.lyricsOn : localLyricsOn
  property bool localSidebarCollapsed: false
  Connections {
    target: root.service
    function onVisualizerModeChanged() {
      if (root.service && root.service.visualizerMode !== undefined)
        visualizer.selectMode(root.service.visualizerMode)
    }
    function onStationPickPlaying() {
      root.closedAfterStationPick = true
      if (root.currentTab === "setup" || root.stationMode === "manage" && root.currentTab === "stations") return
      if (root.opened) root.closeSearch()
      else root.currentTab = "nowplaying"
    }
  }
  property bool returnAfterNativeSignIn: false
  // A remembered station can outlive its track. Pausing keeps the title.
  readonly property bool hasTrack: !!(service && service.title)
  readonly property bool launchStations: !hasTrack
  readonly property bool personalStations: !!(service && service.personalActive === true)
  onHasTrackChanged: {
    if (!opened || currentTab === "setup") return
    if (!hasTrack && currentTab === "nowplaying") focusSearch()
    else if (hasTrack && currentTab === "stations" && stationMode === "library") closeSearch()
  }
  property bool closedAfterStationPick: false
  readonly property bool tv: typeof AppPlatform !== "undefined" && AppPlatform.tv
  property int tvColumn: 2
  readonly property var tvButtons: [playerThumbDownButton, playerSnoozeButton, playerPlayButton,
                                    playerNextButton, playerThumbUpButton]
  readonly property bool sidebarCollapsed: launchStations || closedAfterStationPick || (service && service.stationSidebarCollapsed !== undefined
    ? service.stationSidebarCollapsed : localSidebarCollapsed)
  // True while the window is being moved to another monitor. Quickshell
  // hides and re-shows the window for that; the hide is not a close.
  property bool movingScreen: false
  // Quickshell wraps the Qt window in a FloatingWindow.
  readonly property bool fullscreen: keyRoot.Window.visibility === Window.FullScreen
  property int fullscreenRestoreVisibility: Window.Windowed

  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "io.github.micro23.micro-pandora"
  readonly property bool useOmarchyTheme: !!(service && service.useOmarchyTheme)
  readonly property var artPalette: (!useOmarchyTheme && service && service.artPalette) || ({})
  readonly property bool lightTheme: Commons.Color.background.hslLightness > 0.55
  property color foreground: artPalette.foreground
    || (!useOmarchyTheme && lightTheme ? "#f4f4f6" : Commons.Color.foreground)
  property color background: artPalette.background
    || (!useOmarchyTheme && lightTheme ? Qt.tint("#15171d", Util.alpha(Commons.Color.background, 0.08)) : Commons.Color.background)
  property color alternateSurface: artPalette.backgroundAlt || background
  property color accent: artPalette.accent
    || (!useOmarchyTheme && lightTheme ? Qt.tint(Commons.Color.accent, Qt.rgba(1, 1, 1, 0.55)) : Commons.Color.accent)
  property color accentAlt: artPalette.accentAlt || Qt.tint(accent, Util.alpha(foreground, 0.36))
  readonly property color selectionAccent: useOmarchyTheme ? accent : volumeAccent
  property color volumeAccent: artPalette.volumeAccent || accentAlt
  property color artAccent: artPalette.artAccent || accentAlt
  property color detailAccent: artPalette.detailAccent || accent
  property color muted: artPalette.muted
    ? Qt.tint(artPalette.muted, Util.alpha(foreground, 0.27))
    : Qt.tint(foreground, Util.alpha(background, 0.23))
  FileView {
    id: themeFile
    path: Commons.Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    property string contents: ""
    onFileChanged: reload()
    onLoaded: contents = text()
    onLoadFailed: contents = ""
  }
  Connections {
    target: Commons.Color
    function onAccentChanged() { themeFile.reload() }
    function onShellValuesChanged() { themeFile.reload() }
  }
  readonly property var themeSwatches: Api.themeSwatches(themeFile.contents,
    [Commons.Color.accent, Commons.Color.urgent, Commons.Color.warning ?? Commons.Color.urgent,
     Commons.Color.foreground, Commons.Color.muted, Commons.Color.background])
  // A cover can arrive after playback starts. Keep the stage neutral until
  // its swatches arrive, including when a song has no artwork.
  readonly property var visualizerSwatches: useOmarchyTheme ? themeSwatches
    : artPalette.swatches && artPalette.swatches.length ? artPalette.swatches : [{color: "#808080", weight: 1}]
  WindowLook { id: windowLook }
  readonly property color surface: useOmarchyTheme
    ? Util.alpha(background, windowLook.opaque ? 1 : 0.94)
    : Qt.tint(Util.alpha(background, windowLook.opaque ? 1 : 0.8), Qt.rgba(0, 0, 0, 0.35))
  readonly property color controlSurface: useOmarchyTheme ? background : "#05070a"

  Behavior on foreground { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on background { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on accent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on alternateSurface { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on volumeAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on artAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on detailAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on accentAlt { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  Behavior on muted { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
  readonly property string fontFamily: Style.font.family
  readonly property string displayFamily: "Adwaita Sans"
  readonly property bool sessionPending: !!(service && service.sessionPending)
  readonly property bool loadingStations: sessionPending || !!(service && service.nativeBackend
    && service.nativeBackend.snapshot.stationsPending && !playbackError)
  onSessionPendingChanged: {
    if (sessionPending) return
    maybeOpenSetup()
  }
  readonly property bool connected: service && service.connected
  readonly property var account: service && service.account ? service.account : null
  readonly property var updater: service ? service.updater : null
  readonly property string playbackError: service && service.reconnecting
    ? "Waiting for service… Playback will resume automatically." : service ? service.lastError || "" : ""
  // Fold only the local filter. Pandora gets the original spelling for catalog searches.
  readonly property var filteredStations: Api.filterStations(
    service ? service.orderedStations || service.stations || [] : [], stationFilter)
  readonly property var pinnedStations: copyStations(service ? service.pinnedStations : null)
  readonly property var unpinnedStations: copyStations(service ? service.unpinnedStations : null)
  readonly property var keyboardStations: currentTab === "stations" ? filteredStations : unpinnedStations

  function applyPreferredScreen() {
    if (!service || typeof service.screenByName !== "function") return
    var name = service.preferredScreenName || service.focusedScreenName()
    var scr = service.screenByName(name)
    if (!scr || (window.screen && window.screen.name === scr.name)) return
    movingScreen = true
    window.screen = scr
    screenMoveSettle.restart()
  }

  function open(payloadJson) {
    closingFromHost = false
    preferencesReturnTab = "nowplaying"
    applyPreferredScreen()
    var options = Api.parseStatus(payloadJson)
    var showStations = !hasTrack || !!(options && options.page === "stations")
    shortcutHelpOpen = false
    opened = true
    browseTarget = sidebarCollapsed ? "player" : "nowplaying"
    if (service && service.visualizerMode !== undefined) visualizer.selectMode(service.visualizerMode)
    returnAfterNativeSignIn = false
    currentTab = options && options.page === "setup" ? "setup" : showStations ? "stations" : "nowplaying"
    if (showStations) {
      browseTarget = "stations"
      stationMode = "library"
    }
    maybeOpenSetup()
    pinCursor = pinnedStations.length ? 0 : -1
    var list = keyboardStations
    var playingAt = service ? stationIndex(list, service.stationPath) : -1
    stationCursor = playingAt >= 0 ? playingAt : 0
    Qt.callLater(function() {
      if (!root.opened) return
      root.applyPreferredScreen()
      if (root.service && typeof root.service.pinWindowToPreferredScreen === "function")
        root.service.pinWindowToPreferredScreen()
      if (showStations && root.currentTab === "stations") {
        if (root.tv) keyRoot.forceActiveFocus()
        else stationSearch.forceActiveFocus()
      }
      else keyRoot.forceActiveFocus()
    })
  }

  function close() {
    closingFromHost = true
    opened = false
    closingFromHost = false
  }

  function requestClose() {
    if (shell && typeof shell.hide === "function")
      shell.hide(pluginId)
    else close()
  }

  function toggleFullscreen() {
    const target = keyRoot.Window.window
    if (!target) return
    if (fullscreen) {
      if (fullscreenRestoreVisibility === Window.Maximized) target.showMaximized()
      else target.showNormal()
    } else {
      fullscreenRestoreVisibility = target.visibility
      target.showFullScreen()
    }
  }

  function stopAndClose() {
    if (service) service.stopAndQuit()
    requestClose()
  }

  component ElidedLabel: Text {
    id: label
    textFormat: Text.PlainText
    HoverHandler { id: labelHover }
    PanelToolTip {
      visible: label.truncated && labelHover.hovered
      text: label.text
      fontFamily: Style.font.family
    }
  }

  function pageTitle() {
    if (currentTab === "stations") return "Stations"
    if (currentTab === "setup") return "Preferences"
    return ""
  }

  property string preferencesReturnTab: "nowplaying"
  function chooseTab(id) {
    if (id === "setup" && currentTab !== "setup") preferencesReturnTab = currentTab
    currentTab = id
  }

  // Each Escape consumes just the frontmost layer. Hiding leaves the session alive.
  function windowsBack() {
    if (shortcutHelpOpen) dismissShortcutHelp()
    else if (visualizerPicker.popupOpen) {
      visualizerPicker.close()
      keyRoot.forceActiveFocus()
    } else if (fullscreen) toggleFullscreen()
    else if (currentTab === "setup") {
      chooseTab(preferencesReturnTab)
      keyRoot.forceActiveFocus()
    } else if (currentTab === "stations") {
      if (stationMode === "manage" && editor.target) editor.cancel()
      else if (stationMode === "discover" && discoverQuery) {
        discoverQuery = ""
        if (service) service.clearMusicSearch()
      } else if (stationMode !== "discover" && stationFilter) stationFilter = ""
      else if (stationMode !== "library") focusSearch()
      else closeSearch()
    } else if (!sidebarCollapsed) toggleSidebar()
    else if (shell && typeof shell.hideToTray === "function") shell.hideToTray()
    else close()
  }

  function toggleLyrics() {
    if (service && service.lyricsOn !== undefined) service.lyricsOn = !service.lyricsOn
    else localLyricsOn = !localLyricsOn
  }

  function stationWithId(path, name) {
    var key = String(path || "")
    var list = service && service.stations instanceof Array ? service.stations : []
    for (var i = 0; i < list.length; i++) {
      if (String(list[i].path || "") === key)
        return { path: key, name: list[i].name || name || "", id: list[i].id || "" }
    }
    return { path: key, name: name || "", id: "" }
  }

  function toggleSidebar() {
    if (launchStations) return
    var next = !sidebarCollapsed
    closedAfterStationPick = false
    if (service && service.stationSidebarCollapsed !== undefined)
      service.stationSidebarCollapsed = next
    else localSidebarCollapsed = next
    if (next && currentTab !== "stations") browseTarget = "player"
    if (!next && currentTab === "nowplaying") browseTarget = "nowplaying"
  }

  function selectVisualizer(index) {
    visualizer.selectMode(index)
    if (service && service.visualizerMode !== undefined)
      service.visualizerMode = visualizer.modeIndex
  }

  function nextVisualizer() {
    selectVisualizer(visualizer.nextModeId())
  }

  function maybeOpenSetup() {
    if (!opened || !service || service.sessionPending || service.connected || currentTab === "setup") return
    returnAfterNativeSignIn = true
    currentTab = "setup"
  }

  function copyStations(src) {
    var out = []
    if (!src) return out
    for (var i = 0; i < src.length; i++) out.push(src[i])
    return out
  }

  function stationIndex(list, path) {
    var key = String(path || "")
    for (var i = 0; i < list.length; i++)
      if (String(list[i].path) === key) return i
    return -1
  }

  function cursorPath() {
    var list = keyboardStations
    if (!list.length) return ""
    var index = Math.max(0, Math.min(stationCursor, list.length - 1))
    return String(list[index].path || "")
  }

  function isCursor(path) {
    return browseTarget === "stations"
      && String(path || "") !== "" && String(path) === cursorPath()
  }

  function isPinnedCursor(index) {
    return browseTarget === "nowplaying" && Number(pinCursor) === Number(index)
  }

  function pinnedList() {
    var src = service && service.pinnedStations
    var out = []
    if (!src) return out
    for (var i = 0; i < src.length; i++) out.push(src[i])
    return out
  }

  function wrapIndex(index, length, delta) {
    if (length <= 0) return 0
    var pos = Math.round(Number(index) || 0) + delta
    while (pos < 0) pos += length
    while (pos >= length) pos -= length
    return pos
  }

  function moveStation(delta) {
    if (browseTarget === "player") {
      setVolumeValue((service ? service.volume : 0) + (delta > 0 ? -0.05 : 0.05))
      return
    }
    if (browseTarget === "nowplaying") {
      var pins = pinnedList()
      if (!pins.length) return
      pinCursor = wrapIndex(pinCursor, pins.length, delta)
      scrollTileIntoView(pinnedFlick, pinnedRepeater.itemAt(pinCursor))
      Qt.callLater(function() { keyRoot.forceActiveFocus() })
      return
    }
    var list = keyboardStations
    if (!list.length) return
    stationCursor = wrapIndex(stationCursor, list.length, delta)
    if (launchStations)
      Qt.callLater(function() { launchGrid.positionViewAtIndex(stationCursor, GridView.Contain) })
    else if (currentTab === "stations")
      Qt.callLater(function() { searchFlick.positionViewAtIndex(stationCursor, ListView.Contain) })
    else Qt.callLater(scrollSidebarToCursor)
  }

  function scrollSidebarToCursor() {
    if (stationFlick.count) stationFlick.positionViewAtIndex(stationCursor, ListView.Contain)
  }

  function scrollTileIntoView(flick, item) {
    if (!item) return
    var maxY = Math.max(0, flick.contentHeight - flick.height)
    var y = item.y - Math.max(0, (flick.height - item.height) / 2)
    flick.contentY = Math.max(0, Math.min(maxY, y))
  }

  function activateCursorStation() {
    if (!service) return
    if (browseTarget === "player") {
      service.togglePlayback()
      return
    }
    if (browseTarget === "nowplaying") {
      var pins = pinnedList()
      if (pinCursor >= 0 && pinCursor < pins.length)
        playStation(pins[pinCursor].path)
      return
    }
    var list = keyboardStations
    if (!list.length) return
    var index = Math.max(0, Math.min(stationCursor, list.length - 1))
    playStation(list[index].path)
  }

  function playStation(path) {
    if (!service || !path) return
    service.activateStation(path)
  }

  function focusStationField() {
    if (!opened || currentTab !== "stations") return
    if (tv && launchStations && stationMode === "library") {
      keyRoot.forceActiveFocus()
      return
    }
    stationSearch.forceActiveFocus()
    stationSearch.selectAll()
  }

  function focusSearch() {
    browseTarget = "stations"
    currentTab = "stations"
    stationMode = "library"
    stationCursor = 0
    Qt.callLater(focusStationField)
  }

  function focusAddStation(initialQuery) {
    if (personalStations && typeof service.openMusicSources === "function") {
      service.openMusicSources()
      return
    }
    browseTarget = "stations"
    currentTab = "stations"
    stationMode = "discover"
    var q = String(initialQuery || "").trim()
    if (q) {
      discoverQuery = ""
      stationFilter = ""
      if (service) service.searchPandoraMusic(q)
    }
    Qt.callLater(focusStationField)
  }

  function submitDiscoverSearch() {
    if (!service || !connected) return
    var submitted = discoverQuery.trim()
    if (!submitted) return
    discoverQuery = ""
    service.searchPandoraMusic(submitted)
  }

  function existingStationByName(name, factoryId) {
    var needle = String(name || "").trim().toLowerCase()
    if (!needle || !service || !(service.stations instanceof Array)) return null
    var radioNeedle = needle + " radio"
    for (var i = 0; i < service.stations.length; i++) {
      var st = service.stations[i]
      if (factoryId) {
        if (st && st.factoryId === factoryId) return st
        continue
      }
      var sname = String(st && st.name || "").trim().toLowerCase()
      if (sname === needle || sname === radioNeedle) return st
    }
    return null
  }

  function closeSearch() {
    if (!hasTrack) {
      focusSearch()
      return
    }
    currentTab = "nowplaying"
    if (sidebarCollapsed) browseTarget = "player"
    keyRoot.forceActiveFocus()
  }

  function focusDrawerRows() {
    if (pinnedStations.length) {
      browseTarget = "nowplaying"
      pinCursor = Math.max(0, pinCursor)
      scrollTileIntoView(pinnedFlick, pinnedRepeater.itemAt(pinCursor))
    } else {
      browseTarget = "stations"
      stationCursor = Math.max(0, stationCursor)
      scrollSidebarToCursor()
    }
    keyRoot.forceActiveFocus()
  }

  function closeDrawerTemporarily() {
    closedAfterStationPick = true
    browseTarget = "player"
    keyRoot.forceActiveFocus()
  }

  function cycleRegion() {
    if (sidebarCollapsed) {
      if (currentTab === "stations") closeSearch()
      else if (currentTab === "setup") chooseTab("nowplaying")
      browseTarget = "player"
      keyRoot.forceActiveFocus()
      return
    }
    var order = ["nowplaying", "stations", "player"]
    var at = order.indexOf(browseTarget)
    if (at < 0) at = 0
    browseTarget = order[(at + 1) % order.length]
    if (browseTarget === "nowplaying")
      pinCursor = pinnedStations.length ? 0 : -1
    if (currentTab === "stations" || currentTab === "setup")
      currentTab = "nowplaying"
    Qt.callLater(function() {
      keyRoot.forceActiveFocus()
      if (root.browseTarget === "stations") root.scrollSidebarToCursor()
    })
  }

  function toggleMute() {
    if (!service || !service.volumeSupported) return
    if (service.volume > 0.001) {
      volumeBeforeMute = service.volume
      service.setVolume(0)
    } else service.setVolume(volumeBeforeMute || 0.5)
  }

  function pinCursorStation() {
    if (!service) return
    if (browseTarget === "nowplaying" && pinCursor >= 0
        && pinCursor < pinnedStations.length) {
      service.togglePin(pinnedStations[pinCursor])
      pinCursor = Math.min(pinCursor, pinnedStations.length - 1)
      return
    }
    if (browseTarget === "stations") {
      var list = keyboardStations
      if (list.length) {
        var index = Math.max(0, Math.min(stationCursor, list.length - 1))
        service.togglePin(list[index])
        return
      }
    }
    if (service.stationPath)
      service.togglePin({ path: service.stationPath, name: service.stationName })
  }

  function setVolumeValue(value) {
    if (!service) return
    if (value > 0.001) volumeBeforeMute = value
    service.setVolume(value)
  }

  onServiceChanged: {
    if (service && opened) service.lyricsPanelVisible = true
  }
  onOpenedChanged: if (service) service.lyricsPanelVisible = opened
  onCurrentTabChanged: {
    if (!hasTrack && currentTab === "nowplaying") {
      focusSearch()
      return
    }
    tvColumn = 2
    if (currentTab !== "stations") {
      stationSearch.focus = false
    }
    if (currentTab !== "setup") returnAfterNativeSignIn = false
  }
  onConnectedChanged: {
    if (!connected) Qt.callLater(maybeOpenSetup)
    else if (currentTab === "setup" && returnAfterNativeSignIn) {
      if (!opened) return
      if (hasTrack) chooseTab("nowplaying")
      else {
        stationFilter = ""
        focusSearch()
        launchGrid.positionViewAtBeginning()
      }
    }
  }
  Component.onDestruction: if (service) service.lyricsPanelVisible = false
  onKeyboardStationsChanged: {
    if (stationCursor >= keyboardStations.length)
      stationCursor = Math.max(0, keyboardStations.length - 1)
  }
  onStationFilterChanged: if (currentTab === "stations") {
    stationCursor = 0
    if (launchGrid) launchGrid.positionViewAtBeginning()
    if (searchFlick) searchFlick.positionViewAtBeginning()
  }

  Timer {
    id: screenMoveSettle
    interval: 400
    onTriggered: {
      root.movingScreen = false
      if (root.opened && !window.visible) window.visible = true
    }
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: "Micro-Pandora"
    color: root.surface
    implicitWidth: 1440
    implicitHeight: 900
    minimumSize: Qt.size(850, 600)

    onVisibleChanged: {
      if (!visible && root.opened && !root.closingFromHost && !root.movingScreen)
        root.requestClose()
    }

    FocusScope {
      id: keyRoot
      anchors.fill: parent
      focus: true
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      UpdateNotice {
        updater: root.updater
        surface: root.surface
        ink: root.foreground
        accent: root.accent
      }

      AlbumBackdrop {
        id: windowBackdrop
        objectName: "windowAlbumBackdrop"
        anchors.fill: parent
        visible: root.opened
        fullWindow: true
        showArtwork: !root.useOmarchyTheme && root.connected
        baseColor: root.surface
        secondaryColor: Qt.tint(root.surface, Util.alpha(root.alternateSurface, 0.52))
        artSource: root.opened && root.service ? String(root.service.artUrl || "") : ""
        // The running shell can retain an older keepLoaded Service after an
        // upgrade. Its status already carries the new helper's backdrop URL.
        backdropSource: root.opened && root.service
          ? String(root.service.backdropUrl || (root.service.status && root.service.status.backdropUrl) || "")
          : ""
      }

      // Give utility pages a quiet reading surface while retaining the album glow in the chrome.
      Rectangle {
        anchors.fill: parent
        visible: root.currentTab !== "nowplaying"
        readonly property color readingSurface: root.useOmarchyTheme ? root.background : Qt.darker(root.background, 1.55)
        id: readingBackdrop
        gradient: Gradient {
          GradientStop { position: 0; color: Util.alpha(readingBackdrop.readingSurface, root.useOmarchyTheme ? 0.20 : 0.31) }
          GradientStop { position: 0.38; color: Util.alpha(readingBackdrop.readingSurface, 0.74) }
          GradientStop { position: 1; color: Util.alpha(readingBackdrop.readingSurface, 0.90) }
        }
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: pageHeader.height + Style.space(36)
        visible: windowBackdrop.silhouetteReady
        gradient: Gradient {
          GradientStop { position: 0; color: Util.alpha(root.controlSurface, 0.58) }
          GradientStop { position: 0.53; color: Util.alpha(root.controlSurface, 0.40) }
          GradientStop { position: 1; color: Util.alpha(root.controlSurface, 0) }
        }
      }

      Shortcut {
        sequence: "V"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.opened && !root.shortcutHelpOpen
          && root.currentTab !== "setup"
          && !(stationSearch.visible && stationSearch.activeFocus)
        onActivated: {
          root.chooseTab("nowplaying")
          root.nextVisualizer()
        }
      }

      Shortcut {
        sequence: "Ctrl+F"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.opened && !root.shortcutHelpOpen
        onActivated: root.toggleFullscreen()
      }

      Shortcut {
        sequence: "L"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.opened && !root.shortcutHelpOpen
          && root.currentTab !== "setup"
          && !(stationSearch.visible && stationSearch.activeFocus)
        onActivated: root.toggleLyrics()
      }

      Shortcut {
        sequence: "S"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.opened && !root.shortcutHelpOpen
          && !(keyRoot.Window.window && (keyRoot.Window.window.activeFocusItem instanceof TextInput
            || keyRoot.Window.window.activeFocusItem instanceof TextEdit))
        onActivated: root.toggleSidebar()
      }

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (Api.handleMediaKey(event, root.service, root.toggleMute)) {
          event.accepted = true
          return
        }
        var ctrl = !!(event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))
        var activeItem = keyRoot.Window.window ? keyRoot.Window.window.activeFocusItem : null
        var typing = activeItem instanceof TextInput || activeItem instanceof TextEdit

        var back = event.key === Qt.Key_Escape || (root.tv && event.key === Qt.Key_Back)
        if (event.key === Qt.Key_Escape && Qt.platform.os === "windows") {
          if (!event.isAutoRepeat) root.windowsBack()
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Escape && root.fullscreen
            && !root.shortcutHelpOpen && !visualizerPicker.popupOpen) {
          if (!event.isAutoRepeat) root.toggleFullscreen()
          event.accepted = true
          return
        }
        if (root.currentTab === "stations" && root.stationMode === "manage" && !root.shortcutHelpOpen) {
          if (back) {
            if (editor.target) editor.cancel()
            else root.focusSearch()
          }
          event.accepted = back
          return
        }
        if (root.tv && root.currentTab === "nowplaying") {
          if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            if (event.key === Qt.Key_Left && root.tvColumn === 0) {
              root.browseTarget = "stations"
              root.stationMode = "library"
              root.chooseTab("stations")
            } else {
              root.tvColumn = Math.min(root.tvButtons.length - 1,
                root.tvColumn + (event.key === Qt.Key_Left ? -1 : 1))
            }
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            if (root.service) root.service.adjustVolume(event.key === Qt.Key_Up ? 0.05 : -0.05)
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Select || event.key === Qt.Key_Space) {
            const button = root.tvButtons[root.tvColumn]
            if (!event.isAutoRepeat && button.enabled) button.clicked()
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Menu) {
            root.chooseTab("setup")
            event.accepted = true
            return
          }
        }
        if (visualizerPicker.popupOpen && back) {
          visualizerPicker.close()
          keyRoot.forceActiveFocus()
          event.accepted = true
          return
        }

        if (root.shortcutHelpOpen) {
          if (back || (ctrl && event.key === Qt.Key_Slash)) {
            root.dismissShortcutHelp()
            event.accepted = true
          }
          return
        }

        if (!ctrl && !(event.modifiers & Qt.AltModifier) && !typing && event.key === Qt.Key_F) {
          root.focusSearch()
          event.accepted = true
          return
        }
        if (!ctrl && !(event.modifiers & Qt.AltModifier) && !typing && event.key === Qt.Key_P) {
          root.chooseTab("setup")
          event.accepted = true
          return
        }

        if (ctrl && event.key === Qt.Key_Slash) {
          root.openShortcutHelp()
          event.accepted = true
          return
        }

        if (root.currentTab === "setup") {
          if (back) {
            root.chooseTab("nowplaying")
            keyRoot.forceActiveFocus()
            event.accepted = true
          }
          return
        }

        if (!typing && root.currentTab === "nowplaying" && event.key === Qt.Key_V && (event.modifiers & Qt.AltModifier)) {
          visualizerPicker.openMenu(true)
          event.accepted = true
        } else if (!typing && event.key === Qt.Key_Slash) {
          root.focusSearch()
          event.accepted = true
        } else if ((event.key === Qt.Key_Tab || event.key === Qt.Key_F6)) {
          root.cycleRegion()
          event.accepted = true
        } else if (back) {
          if (root.currentTab === "stations" && root.tv)
            root.chooseTab("nowplaying")
          else if (root.tv) {
            root.browseTarget = "stations"
            root.chooseTab("stations")
          }
          else if (root.currentTab === "stations") root.closeSearch()
          else root.requestClose()
          event.accepted = true
        } else if (!typing && ctrl && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
          if (root.service) root.service.adjustVolume(event.key === Qt.Key_Up ? 0.05 : -0.05)
          event.accepted = true
        } else if (!typing && !ctrl && root.currentTab === "nowplaying" && !root.sidebarCollapsed
            && !root.tv && (root.browseTarget === "stations" || root.browseTarget === "nowplaying"
            && root.pinCursor >= 0) && event.key === Qt.Key_Right && root.service && root.service.playing) {
          if (!event.isAutoRepeat) root.closeDrawerTemporarily()
          event.accepted = true
        } else if (!typing && !ctrl && root.currentTab === "nowplaying" && !root.sidebarCollapsed
            && !root.tv && event.key === Qt.Key_Up
            && (root.browseTarget === "stations" && root.stationCursor === 0
            || root.browseTarget === "nowplaying" && root.pinCursor === 0)) {
          drawerSearch.forceActiveFocus()
          event.accepted = true
        } else if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
          if (root.currentTab === "stations" && root.stationMode === "discover" && typing)
            return
          const stride = root.launchStations && root.stationMode === "library" ? launchGrid.columns : 1
          root.moveStation(event.key === Qt.Key_Down ? stride : -stride)
          event.accepted = true
        } else if (root.launchStations && root.stationMode === "library" && !ctrl
            && (!typing || !root.stationFilter) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
          root.moveStation(event.key === Qt.Key_Right ? 1 : -1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (root.tv && event.key === Qt.Key_Select)) {
          if (root.currentTab === "stations" && root.stationMode === "discover") {
            root.submitDiscoverSearch()
          } else if (root.currentTab === "stations" && root.stationMode === "library"
              && !root.personalStations && root.connected && root.stationFilter.trim() !== "") {
            root.focusAddStation(root.stationFilter.trim())
          } else {
            root.activateCursorStation()
          }
          event.accepted = true
        } else if (typing) {
          return
        } else if (event.key === Qt.Key_Space) {
          if (root.service) root.service.togglePlayback()
          event.accepted = true
        } else if (ctrl && event.key === Qt.Key_Right) {
          if (root.service && root.service.canGoNext) root.service.next()
          event.accepted = true
        } else if (event.key === Qt.Key_M) {
          root.toggleMute()
          event.accepted = true
        } else if (!ctrl && root.currentTab === "nowplaying" && lyricsStage.visible && root.service && event.key === Qt.Key_BracketLeft) {
          root.service.nudgeLyricsOffset(-0.05)
          lyricsStage.flashSyncNudge()
          event.accepted = true
        } else if (!ctrl && root.currentTab === "nowplaying" && lyricsStage.visible && root.service && event.key === Qt.Key_BracketRight) {
          root.service.nudgeLyricsOffset(0.05)
          lyricsStage.flashSyncNudge()
          event.accepted = true
        } else if (!ctrl && root.currentTab === "nowplaying" && lyricsStage.visible && root.service && event.key === Qt.Key_Backslash) {
          root.service.resetLyricsOffset()
          lyricsStage.flashSyncNudge()
          event.accepted = true
        }
      }

      Item {
        anchors.fill: parent
        anchors.margins: Style.space(12)

        Item {
          id: workspace
          readonly property bool roomy: width >= Style.space(1120)
          z: visualizerPicker.popupOpen ? 30 : 0
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: playerFooter.top
          anchors.bottomMargin: Style.space(12)
          // This binding recalculates on list/font/window changes, not scrolling
          // or audio frames. Cap pathological names; delegates elide with a
          // tooltip and the player keeps at least 60% of the workspace.
          readonly property real sidebarWidth: {
            const list = root.pinnedStations.concat(root.unpinnedStations)
            let longest = 0
            for (let i = 0; i < list.length; ++i)
              longest = Math.max(longest, drawerFont.advanceWidth(String(list[i].name || "Station")))
            return Math.min(Style.space(336), width * 0.40,
              Math.max(Style.space(210), Math.ceil(longest) + Style.space(142)))
          }

          FontMetrics {
            id: drawerFont
            font.family: root.displayFamily
            font.pixelSize: Math.round(Style.font.title * 1.22)
            font.weight: Font.DemiBold
          }

          Item {
            id: sidebarSlot
            objectName: "stationSidebar"
            visible: !root.launchStations
            anchors.left: parent.left
            width: root.sidebarCollapsed ? 0 : workspace.sidebarWidth + Style.space(12)
            height: parent.height
            clip: true
            Behavior on width {
              enabled: !root.launchStations
              NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic }
            }

            DeckSurface {
              id: sidebar
              width: workspace.sidebarWidth
              height: parent.height
              visible: sidebarSlot.width > 0
              enabled: !root.sidebarCollapsed
              baseColor: Qt.tint(root.surface, Util.alpha(root.selectionAccent, 0.11))
              accent: root.accentAlt
              secondaryAccent: root.detailAccent
              themed: true
              litEdge: true
              radius: Style.space(16)

              ColumnLayout {
                anchors.fill: parent
                anchors.margins: Style.space(12)
                spacing: Style.space(10)

                RowLayout {
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(41)
                  spacing: Style.space(9)

                  Rectangle {
                    Layout.preferredWidth: Style.space(33)
                    Layout.preferredHeight: Style.space(33)
                    radius: Style.space(9)
                    color: Util.alpha(root.accentAlt, 0.15)
                    border.color: Util.alpha(root.accentAlt, 0.34)
                    border.width: 1

                    OpticalGlyph {
                      anchors.centerIn: parent
                      width: Style.space(18)
                      height: width
                      text: "󰝚"
                      color: root.accentAlt
                      fontFamily: root.fontFamily
                      fontSize: Style.font.iconLarge
                    }
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: "Stations"
                    color: root.foreground
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.title * 1.54
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Style.font.body
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                  }
                }

                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(6)

                  StationTile {
                    id: drawerSearch
                    objectName: "searchStationSidebarButton"
                    Layout.fillWidth: true
                    Layout.preferredHeight: Style.space(43)
                    text: sidebar.width < Style.space(244) ? "Search" : "Search stations"
                    focusable: true
                    KeyNavigation.tab: drawerAdd
                    Keys.onRightPressed: {
                      drawerAdd.forceActiveFocus()
                    }
                    Keys.onDownPressed: root.focusDrawerRows()
                    Accessible.name: "Search stations"
                    tooltipText: "Search stations · F or /"
                    iconText: "󰍉"
                    foreground: root.muted
                    accent: root.accentAlt
                    active: root.currentTab === "stations" && root.stationMode === "library"
                    bordered: true
                    onClicked: root.focusSearch()
                  }

                  PlayerButton {
                    id: drawerAdd
                    objectName: "addStationSidebarButton"
                    Layout.preferredWidth: Math.min(Style.space(74), implicitWidth)
                    Layout.preferredHeight: Style.space(43)
                    radius: Style.space(9)
                    horizontalPadding: Style.space(7)
                    text: "Add"
                    iconText: "󰐕"
                    fontSize: Style.font.body
                    fontFamily: root.displayFamily
                    foreground: root.foreground
                    accent: root.accent
                    bordered: true
                    focusable: true
                    active: root.currentTab === "stations" && root.stationMode === "discover"
                    tooltipText: root.personalStations ? "Add personal music" : "Add station from Pandora"
                    Accessible.name: root.personalStations ? "Add music" : "Add station"
                    Keys.onLeftPressed: drawerSearch.forceActiveFocus()
                    Keys.onDownPressed: root.focusDrawerRows()
                    onClicked: root.focusAddStation("")
                  }
                }

                DeckSurface {
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(43)
                    + Math.min(pinnedContents.implicitHeight, Math.max(Style.space(32), sidebar.height * 0.22))
                  baseColor: root.surface
                  color: "transparent"
                  borderSpec: emphasized ? Border.flat(Util.alpha(root.selectionAccent, 0.42), 1) : Border.none()
                  accent: root.accentAlt
                  themed: true
                  secondaryAccent: root.detailAccent
                  materialOpacity: 0.44
                  emphasized: root.browseTarget === "nowplaying" && root.pinCursor >= 0

                  ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      text: "My list"
                      color: root.accentAlt
                      leftPadding: Style.space(5)
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.18
                      font.weight: Font.DemiBold
                    }

                    Flickable {
                      id: pinnedFlick
                      Layout.fillWidth: true
                      Layout.fillHeight: true
                      contentWidth: width
                      contentHeight: pinnedContents.implicitHeight
                      clip: true
                      boundsBehavior: Flickable.StopAtBounds
                      ScrollBar.vertical: ScrollBar { id: pinnedScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                      Column {
                        id: pinnedContents
                        width: pinnedFlick.width
                        spacing: Style.space(2)

                        Text {
                          textFormat: Text.PlainText
                          width: parent.width
                          leftPadding: Style.space(5)
                          readonly property string pinsError: root.service ? root.service.pinsError : ""
                          visible: root.pinnedStations.length === 0 || pinsError !== ""
                          text: pinsError !== "" ? pinsError : "Pin a station with P or right-click"
                          color: pinsError !== "" ? Commons.Color.urgent : root.muted
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.body
                          wrapMode: Text.WordWrap
                        }

                        Repeater {
                          id: pinnedRepeater
                          model: root.pinnedStations.length

                          StationTile {
                            required property int index
                            readonly property var pin: root.pinnedStations[index]
                            objectName: "drawerPin_" + index
                            width: pinnedContents.width
                            centeredTitle: pin && pin.name ? pin.name : "Station"
                            stationRow: true
                            pinnedInDrawer: true
                            height: Style.space(47)
                            thumbnail: pin && pin.thumbnail || ""
                            cachedThumbnail: root.service && root.service.savedStationCover ? root.service.savedStationCover(thumbnail) : ""
                            playingStation: currentStation && !!(root.service && root.service.playing)
                            foreground: root.foreground
                            accent: root.selectionAccent
                            active: root.isPinnedCursor(index)
                            currentStation: !!(pin && root.service && pin.path === root.service.stationPath)
                            Accessible.description: "Right-click to unpin"
                            onClicked: {
                              root.browseTarget = "nowplaying"
                              root.pinCursor = index
                              root.chooseTab("nowplaying")
                              if (pin) root.playStation(pin.path)
                            }
                            onRightClicked: if (root.service && pin) root.service.togglePin(pin)
                          }
                        }
                      }
                    }
                  }
                }

                DeckSurface {
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  Layout.minimumHeight: Style.space(94)
                  baseColor: root.surface
                  color: "transparent"
                  borderSpec: emphasized ? Border.flat(Util.alpha(root.selectionAccent, 0.42), 1) : Border.none()
                  accent: root.accent
                  themed: true
                  secondaryAccent: root.detailAccent
                  materialOpacity: 0.44
                  emphasized: root.browseTarget === "stations"

                  ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    spacing: Style.space(5)

                    Text {
                      textFormat: Text.PlainText
                      text: "Your stations"
                      color: root.accent
                      leftPadding: Style.space(5)
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.18
                      font.weight: Font.DemiBold
                    }

                    Item {
                      Layout.fillWidth: true
                      Layout.fillHeight: true

                      ListView {
                        id: stationFlick
                        anchors.fill: parent
                        clip: true
                        visible: root.connected && root.unpinnedStations.length > 0
                        boundsBehavior: Flickable.StopAtBounds
                        focus: false
                        Keys.enabled: false
                        spacing: Style.space(2)
                        reuseItems: true
                        model: root.unpinnedStations
                        ScrollBar.vertical: ScrollBar { id: stationScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                        delegate: StationTile {
                          required property int index
                          required property var modelData
                          objectName: "drawerStation_" + index
                          width: stationFlick.width
                          centeredTitle: modelData.name || "Station"
                          stationRow: true
                          height: Style.space(47)
                          thumbnail: modelData.thumbnail || ""
                          cachedThumbnail: root.service && root.service.savedStationCover ? root.service.savedStationCover(thumbnail) : ""
                          playingStation: currentStation && !!(root.service && root.service.playing)
                          foreground: root.foreground
                          accent: root.selectionAccent
                          active: root.isCursor(modelData.path)
                          currentStation: !!(root.service && modelData.path === root.service.stationPath)
                          Accessible.description: "Right-click to pin"
                          onClicked: {
                            root.chooseTab("nowplaying")
                            root.stationCursor = index
                            root.browseTarget = "stations"
                            root.playStation(modelData.path)
                          }
                          onRightClicked: if (root.service) root.service.togglePin(modelData)
                        }
                      }

                      Text {
                        anchors.centerIn: parent
                        width: parent.width - Style.space(12)
                        visible: !root.connected || root.unpinnedStations.length === 0
                        textFormat: Text.PlainText
                        text: root.loadingStations ? "Loading stations…"
                          : !root.connected ? "Sign in through Preferences to load stations."
                          : "All stations are pinned in My list."
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        color: root.muted
                        font.family: root.displayFamily
                        font.pixelSize: Style.font.bodySmall
                      }
                    }
                  }
                }

                StationTile {
                  objectName: "sidebarPreferencesButton"
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(40)
                  text: root.updater && root.updater.updateAvailable ? "Preferences · Update available" : "Preferences"
                  iconText: root.updater && root.updater.updateAvailable ? "󰚰" : "󰒓"
                  foreground: root.accentAlt
                  accent: root.accentAlt
                  active: root.currentTab === "setup"
                  onClicked: root.chooseTab(root.currentTab === "setup" ? "nowplaying" : "setup")
                }
              }
            }
          }

          Item {
            anchors.left: sidebarSlot.right
            anchors.right: parent.right
            height: parent.height

            // Keep the frameless Mac window draggable from the unused toolbar space.
            // This sits underneath the controls so buttons continue to receive clicks.
            MouseArea {
              z: 0
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: pageHeader.height
              enabled: window.cocoa === true && !root.fullscreen
              acceptedButtons: Qt.LeftButton
              onPressed: window.startSystemMove()
            }

            RowLayout {
              id: pageHeader
              z: visualizerPicker.popupOpen ? 30 : 1
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: Style.space(44)
              spacing: Style.space(8)

              TransportButton {
                id: sidebarToggle
                visible: !root.launchStations
                background: Util.alpha(root.controlSurface, 0.62)
                objectName: "stationSidebarToggle"
                Layout.preferredWidth: stationToggleContent.implicitWidth + Style.space(23)
                Layout.preferredHeight: Style.space(36)
                controlSize: Style.space(36)
                radius: Style.space(9)
                foreground: root.accentAlt
                accent: root.accentAlt
                bordered: true
                tooltipText: root.sidebarCollapsed ? "Show stations · S" : "Hide stations · S"
                Accessible.checkable: true
                Accessible.checked: !root.sidebarCollapsed
                onClicked: root.toggleSidebar()

                Row {
                  id: stationToggleContent
                  anchors.centerIn: parent
                  spacing: Style.space(6)

                  Rectangle {
                    width: Style.space(16)
                    height: Style.space(13)
                    anchors.verticalCenter: parent.verticalCenter
                    color: "transparent"
                    radius: Style.space(2)
                    border.width: 1
                    border.color: root.accentAlt

                    Rectangle {
                      width: Style.space(5)
                      anchors.left: parent.left
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      anchors.margins: 1
                      color: Util.alpha(root.accentAlt, root.sidebarCollapsed ? 0.14 : 0.59)
                      Behavior on color { ColorAnimation { duration: Style.duration(150) } }
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "Stations"
                    color: root.foreground
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.body * 1.15
                    font.weight: Font.DemiBold
                  }
                }
              }

              PlayerButton {
                visible: root.currentTab === "setup" || (root.hasTrack && root.currentTab === "stations")
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: Style.space(36)
                text: root.hasTrack ? "Now playing" : "Stations"
                iconText: "󰁍"
                foreground: root.foreground
                accent: root.accentAlt
                bordered: true
                radius: Style.space(9)
                fontFamily: root.displayFamily
                fontSize: Style.font.body * 1.15
                color: Util.alpha(root.controlSurface, 0.78)
                onClicked: {
                  root.chooseTab("nowplaying")
                  keyRoot.forceActiveFocus()
                }
              }

              Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                textFormat: Text.PlainText
                text: root.pageTitle()
                color: root.foreground
                font.family: root.displayFamily
                font.pixelSize: Style.font.title * 1.52
                font.weight: Font.DemiBold
                leftPadding: Style.space(4)
                elide: Text.ElideRight
              }

              ModePicker {
                id: visualizerPicker
                objectName: "visualizerPicker"
                visible: root.currentTab === "nowplaying"
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: headerActionsPill.implicitHeight
                modes: visualizer.modeNames
                current: visualizer.modeSlot
                foreground: root.foreground
                muted: root.muted
                accent: root.accent
                controlSurface: root.controlSurface
                onChosen: function(slot) {
                  root.selectVisualizer(visualizer.modeOrder[slot])
                  keyRoot.forceActiveFocus()
                }
              }

              // Lyrics toggle pill (fixed-width label + Layout.preferredWidth prevents collisions)
              BorderSurface {
                id: lyricsTogglePill
                objectName: "lyricsTogglePill"
                visible: root.currentTab === "nowplaying"
                Layout.alignment: Qt.AlignVCenter
                readonly property string state: root.service ? root.service.lyricState : "none"
                readonly property bool lyricsBusy: root.lyricsOn && state === "loading"
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Synced lyrics"
                Accessible.checked: root.lyricsOn
                Accessible.onPressAction: root.toggleLyrics()
                implicitWidth: lyricsRow.implicitWidth + Style.space(24)
                implicitHeight: Style.space(workspace.roomy ? 44 : 37)
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: implicitHeight
                radius: Style.space(12)
                color: lyricsPillHover.hovered
                  ? Qt.tint(headerActionsPill.color, Util.alpha(root.accent, 0.09))
                  : headerActionsPill.color
                borderSpec: Border.flat(Util.alpha(root.foreground, lyricsPillHover.hovered ? 0.26 : 0.14), 1)

                Behavior on color { ColorAnimation { duration: Style.duration(180) } }

                Row {
                  id: lyricsRow
                  anchors.centerIn: parent
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰎈"
                    font.family: Style.font.family
                    font.pixelSize: Style.font.title * 1.15
                    color: root.lyricsOn ? root.accent : root.muted
                    opacity: lyricsTogglePill.lyricsBusy ? 0.65 : 1
                    Behavior on color { ColorAnimation { duration: Style.duration(180) } }
                  }

                  Text {
                    id: lyricsLabel
                    textFormat: Text.PlainText
                    text: "Lyrics"
                    color: root.lyricsOn ? root.foreground : root.muted
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.title
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on color { ColorAnimation { duration: Style.duration(180) } }
                    Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleLyrics()
                }

                PanelToolTip {
                  visible: lyricsPillHover.hovered
                  text: {
                    var s = lyricsTogglePill.state
                    var hint = !root.lyricsOn ? "Show lyrics (queries lrclib.net while open)"
                      : s === "ready" ? "Hide lyrics (synced via lrclib.net)"
                      : s === "loading" ? "Searching lrclib.net for synced lyrics…"
                      : s === "unavailable" ? "Lyrics lookup failed (click to hide)"
                      : (root.service && root.service.title ? "No synced lyrics for this track" : "Hide lyrics")
                    return hint + " · L"
                  }
                  fontFamily: root.fontFamily
                }
                HoverHandler { id: lyricsPillHover }
              }

              BorderSurface {
                id: headerActionsPill
                objectName: "headerActionsPill"
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: headerActionsRow.implicitWidth + Style.space(8)
                implicitHeight: Style.space(workspace.roomy ? 44 : 37)
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: implicitHeight
                radius: Style.space(12)
                color: Util.alpha(root.controlSurface, 0.78)
                borderSpec: Border.flat(Util.alpha(root.foreground, 0.14), 1)

                Row {
                  id: headerActionsRow
                  anchors.centerIn: parent
                  spacing: Style.space(2)

                  TransportButton {
                    objectName: "headerPreferencesButton"
                    glyphText: root.updater && root.updater.updateAvailable ? "󰚰" : "󰒓"
                    controlSize: Style.space(workspace.roomy ? 39 : 30)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.currentTab === "setup" ? root.accentAlt : root.foreground
                    accent: root.accentAlt
                    tooltipText: root.updater && root.updater.updateAvailable ? "Preferences · Update available" : "Pandora preferences"
                    onClicked: root.chooseTab(root.currentTab === "setup" ? "nowplaying" : "setup")
                  }

                  TransportButton {
                    glyphText: "󰋗"
                    controlSize: Style.space(workspace.roomy ? 39 : 30)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "showShortcutsButton"
                    tooltipText: "Keyboard shortcuts · Ctrl+/"
                    onClicked: root.openShortcutHelp()
                  }

                  TransportButton {
                    readonly property bool fullscreen: root.fullscreen
                    glyphText: fullscreen ? "󰊔" : "󰊓"
                    controlSize: Style.space(workspace.roomy ? 39 : 30)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "fullscreenButton"
                    tooltipText: fullscreen ? "Exit fullscreen" : "Fullscreen"
                    onClicked: root.toggleFullscreen()
                  }

                  TransportButton {
                    glyphText: "󰖲"
                    controlSize: Style.space(workspace.roomy ? 39 : 30)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "showMiniButton"
                    enabled: !!(root.service && root.service.miniSurface(root.service.preferredScreenName))
                    tooltipText: enabled ? "Show mini player" : "Enable the mini player in the bar widget settings"
                    onClicked: if (root.service) root.service.enterMini(root.service.preferredScreenName)
                  }

                  TransportButton {
                    glyphText: "󰅖"
                    controlSize: Style.space(workspace.roomy ? 39 : 30)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: Commons.Color.urgent
                    objectName: "closePlayerButton"
                    tooltipText: "Close Micro-Pandora"
                    onClicked: root.stopAndClose()
                  }
                }
              }
            }

            RowLayout {
              id: stationSearchRow
              visible: root.currentTab === "stations"
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: pageHeader.bottom
              anchors.topMargin: visible ? Style.space(8) : 0
              height: visible ? Style.space(50) : 0
              spacing: Style.space(8)

              TextField {
                id: stationSearch
                objectName: "stationSearchField"
                Layout.fillWidth: true
                Layout.preferredHeight: Style.space(50)
                foreground: root.foreground
                accent: root.selectionAccent
                font.family: root.displayFamily
                font.pixelSize: Style.font.title * 1.10
                rightPadding: clearSearchButton.visible ? clearSearchButton.width + Style.space(10) : horizontalPadding
                placeholderText: root.stationMode === "discover"
                  ? "Search artists, songs, or genres on Pandora…"
                  : "Filter your stations by any words…"
                Accessible.name: root.stationMode === "discover"
                  ? "Search Pandora to add a station"
                  : "Search stations"
                background: BorderSurface {
                  radius: Style.space(10)
                  color: Qt.tint(root.surface, Util.alpha(root.selectionAccent, 0.065))
                  borderSpec: Border.flat(Util.alpha(root.selectionAccent,
                    stationSearch.activeFocus ? 0.52 : 0.22), 1)
                }
                maximumLength: root.stationMode === "discover" ? 128 : 32767
                text: root.stationMode === "discover" ? root.discoverQuery : root.stationFilter
                onTextEdited: {
                  if (root.stationMode === "discover") root.discoverQuery = text
                  else root.stationFilter = text
                }

                TransportButton {
                  id: clearSearchButton
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  visible: stationSearch.text.length > 0
                  controlSize: Style.space(28)
                  glyphSize: Style.font.body
                  glyphText: "󰅖"
                  foreground: root.muted
                  accent: root.accentAlt
                  tooltipText: "Clear search"
                  onClicked: {
                    if (root.stationMode === "discover") {
                      root.discoverQuery = ""
                      if (root.service) root.service.clearMusicSearch()
                    } else {
                      root.stationFilter = ""
                    }
                    stationSearch.forceActiveFocus()
                  }
                }
              }

              PlayerButton {
                visible: root.stationMode === "discover"
                  || (root.stationMode === "library" && !root.personalStations && !!root.stationFilter.trim())
                Layout.preferredHeight: Style.space(50)
                objectName: "discoverSearchButton"
                text: root.service && root.service.musicSearching ? "Searching…" : "Search"
                iconText: "󰍉"
                enabled: root.connected && (root.stationMode === "discover" ? root.discoverQuery : root.stationFilter).trim() !== ""
                  && !(root.service && root.service.musicSearching)
                foreground: enabled ? (Api.luma(root.selectionAccent) > 0.179 ? "#101217" : "#ffffff") : root.foreground
                accent: root.selectionAccent
                horizontalPadding: Style.space(18)
                fontSize: Style.font.title * 1.10
                fontFamily: root.displayFamily
                radius: Style.space(10)
                bordered: true
                color: enabled ? (hot ? Qt.tint(root.selectionAccent, Util.alpha(foreground, 0.09)) : root.selectionAccent) : Util.alpha(root.selectionAccent, 0.16)
                onClicked: {
                  if (root.stationMode === "discover") root.submitDiscoverSearch()
                  else root.focusAddStation(root.stationFilter)
                }
              }
            }

            Item {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: stationSearchRow.visible ? stationSearchRow.bottom : pageHeader.bottom
              anchors.topMargin: Style.space(10)
              anchors.bottom: parent.bottom

              BorderSurface {
                id: stage
                anchors.fill: parent
                visible: root.currentTab === "nowplaying"
                color: "transparent"
                radius: Style.space(18)
                borderSpec: Border.flat(Util.alpha(root.accentAlt,
                  root.sidebarCollapsed || root.browseTarget !== "player" ? 0.21 : 0.43), 1)

                StageAtmosphere {
                  objectName: "stageAtmosphere"
                  anchors.fill: parent
                  anchors.margins: Style.space(2)
                  baseColor: root.background
                  primary: root.visualizerSwatches[0].color
                  secondary: root.visualizerSwatches[Math.min(1, root.visualizerSwatches.length - 1)].color
                  bounceLight: root.visualizerSwatches[Math.min(2, root.visualizerSwatches.length - 1)].color
                  artworkVisible: windowBackdrop.silhouetteReady
                  horizon: 0.69
                  centerX: visualizer.x + visualizer.targetCenterX - x
                  mode: visualizer.displayMode
                  cornerRadius: Style.space(16)
                }

                Flickable {
                  id: heroStage
                  readonly property bool compact: height < Style.space(360)
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  anchors.margins: Style.space(28)
                  anchors.topMargin: Style.space(28)
                  anchors.bottomMargin: (visualizer.visualizing
                      ? visualizer.reservedHeight
                      : Style.space(6))
                    + (lyricsStage.visible ? lyricsStage.height + Style.space(18) : Style.space(8))
                  contentWidth: width
                  contentHeight: Math.max(height, nowPlayingHero.implicitHeight)
                  flickableDirection: Flickable.VerticalFlick
                  boundsBehavior: Flickable.StopAtBounds
                  interactive: contentHeight > height
                  clip: interactive
                  z: 1

                  Canvas {
                    x: nowPlayingHero.x + nowPlayingMeta.x - width * 0.125
                    y: nowPlayingHero.y + nowPlayingMeta.y - height * 0.14
                    width: nowPlayingMeta.width * 1.33
                    height: nowPlayingMeta.height * 1.40
                    visible: windowBackdrop.silhouetteReady
                    z: -1
                    readonly property color tone: root.controlSurface
                    onToneChanged: requestPaint()
                    onPaint: {
                      if (width <= 0 || height <= 0) return
                      const ctx = getContext("2d")
                      ctx.reset()
                      ctx.scale(width, height)
                      const shade = ctx.createRadialGradient(0.5, 0.5, 0, 0.5, 0.5, 0.5)
                      shade.addColorStop(0, Util.alpha(tone, 0.67))
                      shade.addColorStop(0.56, Util.alpha(tone, 0.47))
                      shade.addColorStop(1, Util.alpha(tone, 0))
                      ctx.fillStyle = shade
                      ctx.fillRect(0, 0, 1, 1)
                    }
                  }

                  GridLayout {
                    id: nowPlayingHero
                    // With a visualizer or lyrics, keep the art over the transport and its audio stage.
                    readonly property real screenCenterX: !visualizer.visualizing && !lyricsStage.visible
                      ? heroStage.width / 2 : workspace.width / 2 - sidebarSlot.width - Style.space(28)
                    readonly property real maxCenteredWidth: Math.max(0, 2 * Math.min(screenCenterX, heroStage.width - screenCenterX))
                    readonly property real centeredLimit: heroStage.compact
                      ? (maxCenteredWidth >= coverSize + columnSpacing + Style.space(180) ? maxCenteredWidth : heroStage.width)
                      : (maxCenteredWidth >= coverSize ? maxCenteredWidth : heroStage.width)
                    x: Math.max(0, Math.min(heroStage.width - width, Math.round(screenCenterX - width / 2)))
                    y: Math.max(0, (heroStage.height - height) / 2)
                    columns: heroStage.compact ? 2 : 1
                    width: heroStage.compact
                      ? Math.min(heroStage.width, centeredLimit, coverSize + columnSpacing
                          + Math.max(textWidth, heroTitle.implicitWidth))
                      : Math.min(heroStage.width, centeredLimit, Math.max(coverSize, textWidth, heroTitle.implicitWidth + Style.space(32)))
                    rowSpacing: Style.space(20)
                    columnSpacing: Style.space(34)
                    readonly property real coverSize: heroStage.compact
                      ? Math.max(1, Math.min(Style.space(264), heroStage.height, heroStage.width * 0.36))
                      : Math.min(Style.space(432), heroStage.width * 0.60,
                          Math.max(Style.space(96), heroStage.height - metadataReserve))
                    readonly property real textWidth: Math.min(Style.space(465), heroStage.width * 0.56)
                    readonly property real metadataReserve: nowPlayingMeta.implicitHeight + rowSpacing

                    AlbumFrame {
                      Layout.preferredWidth: nowPlayingHero.coverSize
                      Layout.preferredHeight: nowPlayingHero.coverSize
                      Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                      radius: Style.space(15)
                      color: Qt.darker(root.background, 1.32)
                      foreground: root.foreground
                      accent: root.accent
                      accentAlt: root.artAccent
                      tinted: true
                      glow: heroArt.hasArtwork
                      lightLevel: visualizer.stageEnergy

                      CoverTransition {
                        id: heroArt
                        cornerRadius: Style.space(13)
                        objectName: "nowPlayingCover"
                        anchors.fill: parent
                        anchors.margins: Style.space(1)
                        requestedSource: root.opened && root.service ? root.service.artUrl : ""
                        decodeSize: 1080
                      }

                      FallbackCover {
                        anchors.fill: parent
                        anchors.margins: Style.space(1)
                        visible: !heroArt.hasArtwork
                        baseColor: root.background
                        accent: root.accent
                        accentAlt: root.accentAlt
                      }
                    }

                    Column {
                      id: nowPlayingMeta
                      Layout.preferredWidth: heroStage.compact
                        ? nowPlayingHero.width - nowPlayingHero.coverSize - nowPlayingHero.columnSpacing
                        : nowPlayingHero.width
                      Layout.alignment: heroStage.compact ? Qt.AlignLeft | Qt.AlignVCenter : Qt.AlignHCenter
                      spacing: Style.space(5)

                      TrackFade {
                        trackKey: heroTitle.text + "\n" + (root.service ? root.service.artist : "")
                        target: nowPlayingMeta
                        shown: root.opened && root.currentTab === "nowplaying"
                      }

                      Text {
                        id: heroTitle
                        objectName: "nowPlayingTitle"
                        width: parent.width
                        textFormat: Text.PlainText
                        text: root.service && root.service.title
                          ? root.service.title : root.sessionPending ? "Connecting to Pandora…" : "Nothing playing"
                        onTextChanged: heroStage.contentY = 0
                        color: root.foreground
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Math.min(Style.font.displayLarge * 2.52,
                          Math.max(Style.font.displayLarge * 1.10, heroStage.height * 0.112),
                          heroStage.compact ? nowPlayingHero.textWidth * 0.18 : heroStage.width * 0.112))
                        font.weight: Font.DemiBold
                        font.letterSpacing: -Style.space(0.7)
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        wrapMode: Text.Wrap
                      }

                      PlayerButton {
                        x: heroStage.compact
                          ? (LayoutMirroring.enabled ? nowPlayingMeta.width - width : 0)
                          : (nowPlayingMeta.width - width) / 2
                        objectName: "connectPlayerButton"
                        visible: !root.connected && !root.sessionPending && !!root.service
                        text: "Pandora sign-in"
                        horizontalPadding: Style.space(14)
                        verticalPadding: Style.space(8)
                        focusable: true
                        foreground: root.foreground
                        accent: root.accent
                        fontFamily: root.displayFamily
                        radius: Style.space(8)
                        background: Util.alpha(root.accent, 0.18)
                        bordered: true
                        onClicked: root.chooseTab("setup")
                      }

                      ElidedLabel {
                        width: parent.width
                        visible: root.service && Api.metadataIsDistinct(root.service.artist,
                          [root.service.title])
                        textFormat: Text.PlainText
                        text: root.service ? root.service.artist : ""
                        color: root.foreground
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Style.font.title * 1.88)
                        font.weight: Font.Medium
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        elide: Text.ElideRight
                      }

                      ElidedLabel {
                        width: parent.width
                        visible: root.service && Api.metadataIsDistinct(root.service.album,
                          [root.service.title, root.service.artist])
                        textFormat: Text.PlainText
                        text: root.service ? root.service.album : ""
                        color: Qt.tint(root.foreground, Util.alpha(root.accentAlt, 0.26))
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Style.font.title * 1.46)
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        elide: Text.ElideRight
                      }

                      BorderSurface {
                        id: stationBadge
                        x: heroStage.compact
                          ? (LayoutMirroring.enabled ? nowPlayingMeta.width - width : 0)
                          : (nowPlayingMeta.width - width) / 2
                        width: Math.min(nowPlayingMeta.width, stationBadgeContent.implicitWidth + Style.space(18))
                        height: Style.space(34)
                        visible: root.service && Api.metadataIsDistinct(root.service.stationName,
                          [root.service.title, root.service.artist, root.service.album])
                        radius: height / 2
                        color: Qt.tint(Util.alpha(root.controlSurface, 0.72), Util.alpha(root.accentAlt, 0.16))
                        borderSpec: Border.flat(Util.alpha(root.accentAlt, 0.28), 1)

                        Row {
                          id: stationBadgeContent
                          anchors.centerIn: parent
                          spacing: Style.space(6)

                          PlaybackIndicator {
                            width: Style.space(15)
                            height: Style.space(14)
                            anchors.verticalCenter: parent.verticalCenter
                            playing: !!(root.service && root.service.playing)
                            active: root.opened && stationBadge.visible
                            tone: root.accentAlt
                          }

                          ElidedLabel {
                            readonly property real availableWidth: Math.max(1, nowPlayingMeta.width
                              - pinCurrent.width - Style.space(44))
                            width: Math.min(implicitWidth, availableWidth)
                            textFormat: Text.PlainText
                            text: root.service ? root.service.stationName : ""
                            color: root.foreground
                            style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                            styleColor: "#cc000000"
                            font.family: root.displayFamily
                            font.pixelSize: Style.font.title * 1.02
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                          }

                          TransportButton {
                            id: pinCurrent
                            controlSize: Style.space(23)
                            glyphSize: Style.font.bodySmall
                            anchors.verticalCenter: parent.verticalCenter
                            glyphText: root.service && root.service.isPinned(root.service.stationPath)
                              ? "󰐃" : "󰤱"
                            foreground: root.accentAlt
                            accent: root.accentAlt
                            tooltipText: root.service && root.service.isPinned(root.service.stationPath)
                              ? "Unpin from My list" : "Pin to My list"
                            onClicked: if (root.service)
                              root.service.togglePin(root.stationWithId(root.service.stationPath, root.service.stationName))
                          }
                        }
                      }
                    }
                  }
                }

                LyricsStage {
                  id: lyricsStage
                  background: root.controlSurface
                  objectName: "playerLyrics"
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.leftMargin: Style.space(15)
                  anchors.rightMargin: Style.space(15)
                  anchors.bottomMargin: Style.space(10)
                  // The lyric row shares the content area's width (which
                  // shrinks and shifts with the station sidebar), while the
                  // transport group is centered over the full player footer.
                  targetCenterX: {
                    var geometryRevision = root.width + stage.width
                      + lyricsStage.x + sidebarSlot.width
                    if (!playerPlayButton || geometryRevision < 0) return lyricsStage.width / 2
                    return playerPlayButton.mapToItem(lyricsStage,
                      playerPlayButton.width / 2, playerPlayButton.height / 2).x
                  }
                  visible: root.lyricsOn && !!(root.service && root.service.lyricState === "ready")
                  active: root.opened && root.currentTab === "nowplaying" && visible
                  trackDuration: root.service ? root.service.lengthSeconds : 0
                  timedLines: root.service && Array.isArray(root.service.lyricLines) ? root.service.lyricLines : []
                  reportInterval: 0.1
                  position: root.service ? root.service.lyricPositionSeconds : 0
                  syncOffset: root.service ? root.service.lyricsOffsetSeconds : 0
                  playing: !!(root.service && root.service.playing)
                  foreground: root.foreground
                  accent: root.accent
                  accentAlt: root.accentAlt
                  fontFamily: root.displayFamily
                  onNudgeRequested: function(delta) { if (root.service) root.service.nudgeLyricsOffset(delta) }
                  onResetRequested: if (root.service) root.service.resetLyricsOffset()
                }

                Visualizer {
                  id: visualizer
                  objectName: "playerVisualizer"
                  streamName: root.service ? root.service.nativeAudioStream : ""
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.bottom: lyricsStage.visible ? lyricsStage.top : parent.bottom
                  anchors.margins: Style.space(15)
                  anchors.bottomMargin: lyricsStage.visible ? Style.space(6) : Style.space(6)
                  lyricsBelow: lyricsStage.visible
                  targetCenterX: {
                    var geometryRevision = root.width + stage.width + sidebarSlot.width
                    if (!playerPlayButton || geometryRevision < 0) return width / 2
                    return Math.round(playerPlayButton.mapToItem(visualizer,
                      playerPlayButton.width / 2, playerPlayButton.height / 2).x)
                  }
                  centerHeight: Math.round(parent.height * (lyricsBelow ? 0.19 : 0.25))
                  Behavior on centerHeight { NumberAnimation { duration: Style.duration(300); easing.type: Easing.InOutQuad } }
                  protectedCenterX: Math.max(Style.space(80), Math.min(width - Style.space(80),
                    heroStage.x + nowPlayingHero.x + nowPlayingHero.width / 2 - x))
                  protectedWidth: heroStage.compact ? nowPlayingHero.width + Style.space(28)
                    : Math.max(nowPlayingHero.coverSize + Style.space(56),
                        Math.min(nowPlayingMeta.width, heroTitle.implicitWidth + Style.space(64)))
                  playing: !!(root.service && root.service.playing)
                  active: root.opened && root.currentTab === "nowplaying"
                  lyricWordIndex: lyricsStage.visible && lyricsStage.playing ? lyricsStage.current : -1
                  lyricSinging: lyricsStage.visible && lyricsStage.singingNow
                  backdropColor: windowBackdrop.silhouetteReady && !root.useOmarchyTheme
                    ? Qt.tint(root.visualizerSwatches[0].color, Qt.rgba(0, 0, 0, 0.40)) : root.background
                  swatches: root.visualizerSwatches
                  dimColor: root.muted
                }
              }

              DeckSurface {
                id: stationsDeck
                objectName: "stationsDeck"
                anchors.fill: parent
                visible: root.currentTab === "stations"
                baseColor: Qt.tint(root.surface, Util.alpha(root.selectionAccent, 0.08))
                accent: root.stationMode === "discover" ? root.accent : root.accentAlt
                secondaryAccent: root.detailAccent
                themed: true
                litEdge: true
                radius: Style.space(16)

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(14)
                  spacing: Style.space(10)

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(10)

                    // Segmented switcher: Your stations | Add station
                    BorderSurface {
                      Layout.preferredWidth: stationsModeRow.implicitWidth + Style.space(8)
                      Layout.preferredHeight: Style.space(44)
                      radius: Style.space(10)
                      color: Util.alpha(root.controlSurface, 0.52)
                      borderSpec: Border.flat(Util.alpha(root.foreground, 0.14), 1)

                      Row {
                        id: stationsModeRow
                        anchors.centerIn: parent
                        spacing: Style.space(4)

                        PlayerButton {
                          text: "Your stations"
                          iconText: "󰐹"
                          active: root.stationMode === "library"
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: active ? root.foreground : root.muted
                          accent: root.accentAlt
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active ? Util.alpha(root.accentAlt, 0.22)
                            : (hot ? Util.alpha(root.accentAlt, 0.10) : "transparent")
                          borderSpec: active ? Border.flat(Util.alpha(root.accentAlt, 0.38), 1) : Border.none()
                          onClicked: root.focusSearch()
                        }

                        PlayerButton {
                          objectName: "addStationTabButton"
                          text: root.personalStations ? "Add music" : "Add station"
                          iconText: "󰐕"
                          active: root.stationMode === "discover"
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: active ? root.foreground : root.muted
                          accent: root.accent
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active ? Util.alpha(root.accent, 0.24)
                            : (hot ? Util.alpha(root.accent, 0.11) : "transparent")
                          borderSpec: active ? Border.flat(Util.alpha(root.accent, 0.42), 1) : Border.none()
                          onClicked: root.focusAddStation("")
                        }

                        PlayerButton {
                          objectName: "manageStations"
                          text: active ? "Done" : "Manage"
                          active: root.stationMode === "manage"
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: root.foreground
                          accent: root.accentAlt
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active || hot ? Util.alpha(root.accentAlt, 0.22) : "transparent"
                          onClicked: {
                            if (active) root.focusSearch()
                            else {
                              root.stationMode = "manage"
                              root.stationFilter = ""
                            }
                          }
                        }
                      }
                    }

                    Text {
                      Layout.fillWidth: true
                      Layout.minimumWidth: 0
                      textFormat: Text.PlainText
                      text: root.stationMode === "discover"
                        ? (root.service && root.service.musicSearchQuery
                          ? "Results for “" + root.service.musicSearchQuery + "”"
                          : "Create a Pandora station")
                        : (root.stationFilter.trim() ? "Filtered library" : "")
                      color: root.muted
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.14
                      elide: Text.ElideRight
                    }

                    Text {
                      visible: root.connected
                      textFormat: Text.PlainText
                      text: {
                        var count = root.stationMode === "discover"
                          ? (root.service && Array.isArray(root.service.musicSearchResults)
                            ? root.service.musicSearchResults.length : 0)
                          : root.filteredStations.length
                        return Commons.I18n.formatNumber(count)
                      }
                      color: root.stationMode === "discover" ? root.accent : root.accentAlt
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                    }
                  }

                  Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Util.alpha(root.foreground, 0.10)
                  }

                  StationManager {
                    id: editor
                    panel: root
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.stationMode === "manage" && root.currentTab === "stations"
                  }

                  // ── Mode 1: Library filter ──────────────────
                  Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.stationMode === "library"

                    StationDeck {
                      id: launchGrid
                      panel: root
                      visible: root.launchStations
                      anchors.fill: searchFlick
                    }

                    StationList {
                      id: searchFlick
                      visible: !root.launchStations
                      service: root.service
                      reorderable: !!root.service && typeof root.service.setStationOrder === "function"
                        && !root.stationFilter.trim() && !root.service.creatingStation
                      onReordered: index => root.stationCursor = index
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      anchors.bottom: libraryPrompt.visible ? libraryPrompt.top : parent.bottom
                      anchors.bottomMargin: libraryPrompt.visible ? Style.space(8) : 0
                      clip: true
                      reuseItems: true
                      spacing: Style.space(4)
                      rows: !root.launchStations && root.currentTab === "stations" && root.stationMode === "library"
                        ? root.filteredStations : []
                      boundsBehavior: Flickable.StopAtBounds
                      ScrollBar.vertical: ScrollBar { id: searchScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                      delegate: Item {
                        id: searchResult
                        required property int index
                        required property var station
                        width: searchFlick.width - (searchScrollBar.visible ? searchScrollBar.width + Style.space(4) : 0)
                        height: Style.space(55)
                        readonly property bool currentStation: !!(root.service && station.path === root.service.stationPath)
                        readonly property bool selected: index === root.stationCursor

                        Rectangle {
                          anchors.fill: parent
                          visible: searchResult.currentStation || searchResult.selected
                          radius: Style.space(9)
                          gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Util.alpha(root.selectionAccent, searchResult.currentStation ? 0.37 : 0.22) }
                            GradientStop { position: 0.43; color: Util.alpha(root.accentAlt, searchResult.currentStation ? 0.28 : 0.13) }
                            GradientStop { position: 1; color: Util.alpha(root.accent, searchResult.currentStation ? 0.14 : 0.08) }
                          }
                          border.width: 1
                          border.color: Util.alpha(root.selectionAccent, searchResult.currentStation ? 0.58 : 0.34)
                        }

                        Rectangle {
                          anchors.left: parent.left
                          anchors.right: parent.right
                          anchors.bottom: parent.bottom
                          height: 1
                          color: Util.alpha(root.foreground, 0.09)
                          visible: !searchResult.currentStation && !searchResult.selected
                        }

                        RowLayout {
                          anchors.fill: parent
                          anchors.rightMargin: Style.space(5)
                          spacing: Style.space(6)
                          StationHandle {
                            view: searchFlick
                            rowIndex: searchResult.index
                            tone: root.muted
                          }
                          StationTile {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Style.space(55)
                            objectName: "stationResult_" + searchResult.index
                            text: searchResult.station.name || "Station"
                            stationRow: true
                            thumbnail: searchResult.station.thumbnail || ""
                            foreground: root.foreground
                            accent: root.selectionAccent
                            active: searchResult.selected
                            background: "transparent"
                            borderSpec: Border.none()
                            currentStation: searchResult.currentStation
                            playingStation: currentStation && !!(root.service && root.service.playing)
                            onClicked: root.playStation(searchResult.station.path)

                          }

                          TransportButton {
                            Layout.alignment: Qt.AlignVCenter
                            controlSize: Style.space(40)
                            glyphSize: Style.font.icon * 1.35
                            objectName: "stationPin_" + searchResult.index
                            glyphText: root.service && root.service.isPinned(searchResult.station.path)
                              ? "󰐃" : "󰤱"
                            foreground: root.accentAlt
                            accent: root.accentAlt
                            tooltipText: root.service && root.service.isPinned(searchResult.station.path)
                              ? "Unpin from My list" : "Pin to My list"
                            onClicked: if (root.service) root.service.togglePin(searchResult.station)
                          }
                        }
                      }
                    }

                    BorderSurface {
                      id: libraryPrompt
                      visible: root.connected && root.stationFilter.trim() !== ""
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      height: libraryPromptRow.implicitHeight + Style.space(18)
                      radius: Style.space(11)
                      color: Qt.tint(root.surface, Util.alpha(root.accent, 0.10))
                      borderSpec: Border.flat(Util.alpha(root.accent, 0.30), 1)

                      RowLayout {
                        id: libraryPromptRow
                        anchors.fill: parent
                        anchors.margins: Style.space(9)
                        spacing: Style.space(10)

                        Text {
                          Layout.fillWidth: true
                          textFormat: Text.PlainText
                          text: "Want a new station for “" + root.stationFilter.trim() + "”?"
                          color: root.foreground
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.body
                          elide: Text.ElideRight
                        }

                        PlayerButton {
                          text: "Search Pandora"
                          iconText: "󰐕"
                          foreground: root.foreground
                          accent: root.accent
                          fontFamily: root.displayFamily
                          radius: Style.space(8)
                          bordered: true
                          background: Util.alpha(root.accent, 0.18)
                          onClicked: root.focusAddStation(root.stationFilter.trim())
                        }
                      }
                    }

                    Text {
                      anchors.centerIn: parent
                      width: Math.min(parent.width - Style.space(24), Style.space(460))
                      visible: !root.filteredStations.length
                      textFormat: Text.PlainText
                      text: root.loadingStations ? "Loading stations…"
                        : !root.connected ? "Sign in through Preferences to load your stations."
                        : root.stationFilter.trim() ? "No stations in your library match “" + root.stationFilter.trim() + "”."
                        : "No stations are available."
                      horizontalAlignment: Text.AlignHCenter
                      wrapMode: Text.WordWrap
                      color: root.muted
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.20
                    }
                  }

                  // ── Mode 2: Discover & Add Station ──────────
                  ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.stationMode === "discover"
                    spacing: Style.space(8)

                    BorderSurface {
                      Layout.fillWidth: true
                      visible: !!(root.service && (root.service.createStationError
                        || root.service.musicSearchError || root.service.musicSearchMessage))
                      Layout.preferredHeight: discoverStatusText.implicitHeight + Style.space(16)
                      radius: Style.space(10)
                      readonly property bool hasError: !!(root.service
                        && (root.service.createStationError || root.service.musicSearchError))
                      color: Util.alpha(hasError ? Commons.Color.urgent : root.accentAlt, 0.12)
                      borderSpec: Border.flat(Util.alpha(hasError ? Commons.Color.urgent : root.accentAlt, 0.34), 1)

                      Text {
                        id: discoverStatusText
                        anchors.fill: parent
                        anchors.margins: Style.space(8)
                        verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: root.service
                          ? (root.service.createStationError || root.service.musicSearchError
                            || root.service.musicSearchMessage)
                          : ""
                        color: parent.hasError ? Commons.Color.urgent : root.foreground
                        font.family: root.displayFamily
                        font.pixelSize: Style.font.body
                        wrapMode: Text.WordWrap
                      }
                    }

                    Item {
                      Layout.fillWidth: true
                      Layout.fillHeight: true

                      ListView {
                        id: discoverFlick
                        objectName: "discoverResultsList"
                        anchors.fill: parent
                        clip: true
                        reuseItems: true
                        spacing: Style.space(6)
                        visible: root.connected && !!(root.service
                          && Array.isArray(root.service.musicSearchResults)
                          && root.service.musicSearchResults.length > 0)
                        model: root.currentTab === "stations" && root.stationMode === "discover"
                          && root.service && Array.isArray(root.service.musicSearchResults)
                          ? root.service.musicSearchResults : []
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { id: discoverScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                        delegate: BorderSurface {
                          id: resultCard
                          required property int index
                          required property var modelData
                          width: discoverFlick.width - (discoverScrollBar.visible ? discoverScrollBar.width + Style.space(6) : 0)
                          height: Style.space(workspace.roomy ? 76 : 65)
                          radius: Style.space(11)
                          readonly property string kind: String(modelData.type || "artist")
                          readonly property color kindColor: kind === "song" ? root.accentAlt
                            : kind === "genre" ? root.detailAccent : root.accent
                          readonly property var existingStation: root.existingStationByName(modelData.title,
                            kind === "station" ? modelData.musicId : "")
                          readonly property bool isCreatingThis: !!(root.service
                            && root.service.creatingStation
                            && root.service.creatingMusicId === modelData.musicId)
                          color: resultHover.hovered
                            ? Qt.tint(root.surface, Util.alpha(kindColor, 0.13))
                            : Qt.tint(root.surface, Util.alpha(kindColor, 0.055))
                          borderSpec: Border.flat(Util.alpha(kindColor,
                            resultHover.hovered ? 0.42 : 0.18), 1)

                          Behavior on color { ColorAnimation { duration: Style.duration(120) } }

                          HoverHandler { id: resultHover }

                          RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Style.space(12)
                            anchors.rightMargin: Style.space(12)
                            spacing: Style.space(12)

                            Rectangle {
                              Layout.preferredWidth: Style.space(36)
                              Layout.preferredHeight: Style.space(36)
                              radius: Style.space(9)
                              color: Util.alpha(resultCard.kindColor, 0.16)
                              border.width: 1
                              border.color: Util.alpha(resultCard.kindColor, 0.34)

                              StationCover {
                                id: discoveryCover
                                anchors.fill: parent
                                thumbnail: resultCard.modelData.thumbnail || ""
                                visible: !!thumbnail
                                tone: resultCard.kindColor
                              }
                              OpticalGlyph {
                                visible: !discoveryCover.visible
                                anchors.centerIn: parent
                                width: Style.space(18)
                                height: width
                                text: resultCard.kind === "song" ? "󰎈"
                                  : resultCard.kind === "genre" ? "󰀥"
                                  : resultCard.kind === "station" ? "󰐹" : "󰠃"
                                color: resultCard.kindColor
                                fontFamily: root.fontFamily
                                fontSize: Style.font.iconLarge
                              }
                            }

                            ColumnLayout {
                              Layout.fillWidth: true
                              spacing: Style.space(2)

                              Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(resultCard.modelData.title || "")
                                color: root.foreground
                                font.family: root.displayFamily
                                font.pixelSize: Style.font.title * 1.20
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                              }

                              Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                visible: text !== ""
                                text: String(resultCard.modelData.subtitle || "").toLowerCase() === resultCard.kind
                                  ? "" : String(resultCard.modelData.subtitle || "")
                                color: root.muted
                                font.family: root.displayFamily
                                font.pixelSize: Style.font.title * 1.06
                                elide: Text.ElideRight
                              }
                            }

                            Rectangle {
                              Layout.preferredHeight: Style.space(22)
                              Layout.preferredWidth: kindLabel.implicitWidth + Style.space(14)
                              radius: height / 2
                              color: Util.alpha(resultCard.kindColor, 0.14)
                              border.width: 1
                              border.color: Util.alpha(resultCard.kindColor, 0.26)

                              Text {
                                id: kindLabel
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: resultCard.kind === "song" ? "Song"
                                  : resultCard.kind === "genre" ? "Genre"
                                  : resultCard.kind === "station" ? "Station" : "Artist"
                                color: resultCard.kindColor
                                font.family: root.displayFamily
                                font.pixelSize: Style.font.body
                                font.weight: Font.DemiBold
                              }
                            }

                            PlayerButton {
                              visible: resultCard.existingStation !== null
                              text: "Play"
                              iconText: "󰐊"
                              foreground: root.foreground
                              accent: root.accentAlt
                              fontFamily: root.displayFamily
                              fontSize: Style.font.title
                              verticalPadding: Style.space(7)
                              horizontalPadding: Style.space(14)
                              radius: Style.space(8)
                              bordered: true
                              background: Util.alpha(root.accentAlt, 0.14)
                              onClicked: root.playStation(resultCard.existingStation.path)
                            }

                            PlayerButton {
                              objectName: "discoverAddStationButton"
                              visible: resultCard.existingStation === null
                              text: resultCard.isCreatingThis ? "Adding…" : "Add station"
                              iconText: "󰐕"
                              enabled: !(root.service && root.service.creatingStation)
                              foreground: root.foreground
                              accent: resultCard.kindColor
                              fontFamily: root.displayFamily
                              fontSize: Style.font.title
                              verticalPadding: Style.space(7)
                              horizontalPadding: Style.space(14)
                              radius: Style.space(8)
                              bordered: true
                              background: Util.alpha(resultCard.kindColor, 0.18)
                              onClicked: if (root.service)
                                root.service.createPandoraStation(resultCard.modelData.musicId, true)
                            }
                          }
                        }
                      }

                      // Welcome / searching / empty state for Add station
                      ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - Style.space(28), Style.space(520))
                        spacing: Style.space(14)
                        visible: !discoverFlick.visible

                        Rectangle {
                          Layout.alignment: Qt.AlignHCenter
                          Layout.preferredWidth: Style.space(52)
                          Layout.preferredHeight: Style.space(52)
                          radius: Style.space(14)
                          color: Util.alpha(root.accent, 0.14)
                          border.width: 1
                          border.color: Util.alpha(root.accent, 0.30)

                          OpticalGlyph {
                            anchors.centerIn: parent
                            width: Style.space(26)
                            height: width
                            text: root.service && root.service.musicSearching ? "󰑐" : "󰐹"
                            color: root.accent
                            fontFamily: root.fontFamily
                            fontSize: Style.font.iconLarge * 1.25
                          }
                        }

                        Text {
                          Layout.fillWidth: true
                          horizontalAlignment: Text.AlignHCenter
                          textFormat: Text.PlainText
                          text: !root.connected ? "Sign in to add stations"
                            : root.service && root.service.musicSearching ? "Searching Pandora catalog…"
                            : root.service && root.service.musicSearchQuery
                              ? "No stations matched “" + root.service.musicSearchQuery + "”"
                              : "Search Pandora by artist, song, or genre"
                          color: root.foreground
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.display
                          font.weight: Font.DemiBold
                          wrapMode: Text.WordWrap
                        }

                        Text {
                          Layout.fillWidth: true
                          horizontalAlignment: Text.AlignHCenter
                          textFormat: Text.PlainText
                          text: !root.connected
                            ? "Open Preferences to connect your Pandora account, then search and create stations here."
                            : root.service && root.service.musicSearching
                              ? "Looking up matching artists, tracks, and genre stations…"
                              : root.service && root.service.musicSearchQuery
                                ? "Try another spelling, an artist name, or one of the genres below."
                                : "Pick any match to create a new Pandora station and start listening right away."
                          color: root.muted
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.body
                          wrapMode: Text.WordWrap
                        }

                        Flow {
                          Layout.alignment: Qt.AlignHCenter
                          Layout.maximumWidth: parent.width
                          visible: root.connected && !(root.service && root.service.musicSearching)
                          spacing: Style.space(8)

                          Repeater {
                            model: ["Lo-Fi Beats", "Classic Rock", "90s Hip Hop", "Jazz", "Synthwave", "Indie Pop"]

                            PlayerButton {
                              required property string modelData
                              text: modelData
                              foreground: root.accentAlt
                              accent: root.accentAlt
                              fontFamily: root.displayFamily
                              fontSize: Style.font.bodySmall
                              radius: Style.space(16)
                              bordered: true
                              background: Util.alpha(root.accentAlt, 0.10)
                              onClicked: root.focusAddStation(modelData)
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }

              Loader {
                anchors.fill: parent
                active: root.opened && root.currentTab === "setup"
                sourceComponent: PlayerSettings {
                  objectName: "playerSettings"
                  account: root.account
                  onManageStations: {
                    root.focusSearch()
                    root.stationFilter = ""
                    root.stationMode = "manage"
                  }
                  onNativeSignInStarted: root.returnAfterNativeSignIn = true
                  updater: root.updater
                  service: root.service
                  foreground: root.foreground
                  muted: root.muted
                  accent: root.accent
                  accentAlt: root.accentAlt
                  background: root.background
                }
              }
            }
          }
        }

        DeckSurface {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: playerFooter.top
          anchors.bottomMargin: Style.space(10)
          width: Math.min(parent.width - Style.space(20), Style.space(510))
          height: playbackMessage.implicitHeight + Style.space(20)
          baseColor: root.useOmarchyTheme ? root.background : Qt.darker(root.background, 1.5)
          accent: Commons.Color.urgent
          emphasized: true
          objectName: "playbackErrorBanner"
          visible: root.playbackError !== "" && root.currentTab !== "setup"
          z: 2

          Text {
            id: playbackMessage
            anchors.centerIn: parent
            width: parent.width - Style.space(20)
            text: root.playbackError
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            color: root.foreground
            font.family: root.displayFamily
            font.pixelSize: Style.font.body
          }
        }

        DeckSurface {
          id: playerFooter
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.space(96)
          baseColor: root.surface
          accent: root.accentAlt
          secondaryAccent: root.detailAccent
          themed: true
          litEdge: true
          emphasized: root.browseTarget === "player" && !root.sidebarCollapsed
          radius: Style.space(16)

          Item {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(15)
            anchors.topMargin: Style.space(9)
            anchors.bottomMargin: Style.space(9)

            // Left section: Track Info + Album Art (matched to right volume width)
            Item {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(Style.space(245), playerFooter.width * 0.25)
              height: footerTrackRow.implicitHeight

              RowLayout {
                id: footerTrackRow
                anchors.fill: parent
                spacing: Style.space(10)

                AlbumFrame {
                  Layout.preferredWidth: Style.space(workspace.roomy ? 66 : 53)
                  Layout.preferredHeight: Style.space(workspace.roomy ? 66 : 53)
                  radius: Style.space(8)
                  color: root.surface
                  foreground: root.foreground
                  accent: root.accent
                  accentAlt: root.accentAlt
                  tinted: true

                  CoverTransition {
                    id: footerArtImage
                    cornerRadius: Style.space(6)
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    requestedSource: root.opened && root.service ? root.service.artUrl : ""
                    decodeSize: 128
                  }

                  FallbackCover {
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    visible: !footerArtImage.hasArtwork
                    baseColor: root.background
                    accent: root.accent
                    accentAlt: root.accentAlt
                  }
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(3)

                  ElidedLabel {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.service && root.service.title ? root.service.title : root.sessionPending ? "Connecting to Pandora…" : "Nothing playing"
                    color: root.foreground
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.title * 1.28
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                  }

                  ElidedLabel {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.service && root.service.artist
                      ? root.service.artist : root.service && root.service.hasMedia ? ""
                      : root.sessionPending ? "" : root.connected ? "Choose a station to play" : "Sign in to play"
                    color: root.muted
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.body * 1.12
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                anchors.fill: parent
                enabled: root.hasTrack && root.currentTab !== "nowplaying"
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  root.chooseTab("nowplaying")
                  keyRoot.forceActiveFocus()
                }
              }
            }

            // Center section: Play/Pause strictly centered on the middle of the window
            ColumnLayout {
              anchors.centerIn: parent
              width: Math.min(Style.space(460), parent.width - Math.min(Style.space(245), playerFooter.width * 0.25) * 2 - Style.space(40))
              spacing: Style.space(4)

              Item {
                Layout.fillWidth: true
                Layout.preferredHeight: playerPlayButton.height

                Rectangle {
                  visible: root.tv && root.currentTab === "nowplaying"
                  parent: root.tvButtons[root.tvColumn]
                  anchors.fill: parent
                  anchors.margins: -Style.space(3)
                  radius: width / 2
                  color: "transparent"
                  border.color: root.foreground
                  border.width: Style.space(2)
                }

                Row {
                  anchors.right: playerPlayButton.left
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(10)

                  TransportButton {
                    id: playerThumbDownButton
                    anchors.verticalCenter: parent.verticalCenter
                    controlSize: Style.space(workspace.roomy ? 45 : 38)
                    glyphSize: Style.font.icon * 1.55
                    objectName: "playerThumbDownButton"
                    glyphText: "󰔒"
                    foreground: root.connected && root.service && root.service.thumbedDown ? Commons.Color.urgent : root.muted
                    accent: Commons.Color.urgent
                    tooltipText: root.service && root.service.thumbedDown ? "Remove thumbs down" : "Thumbs down (Ban this song)"
                    enabled: root.connected && root.service && root.service.hasMedia && root.service.canRate !== false
                    onClicked: if (root.service) root.service.ban()
                  }

                  SnoozeButton {
                    id: playerSnoozeButton
                    objectName: "playerSnoozeButton"
                    anchors.verticalCenter: parent.verticalCenter
                    player: root.service
                    controlSize: Style.space(workspace.roomy ? 45 : 38)
                    glyphSize: Style.font.icon * 1.55
                    foreground: root.foreground
                    accent: root.accent
                  }
                }

                TransportButton {
                  id: playerPlayButton
                  objectName: "playerPlayButton"
                  anchors.centerIn: parent
                  glyphText: root.service && (root.service.playing || root.service.reconnecting) ? "󰏤" : "󰐊"
                  controlSize: Style.space(workspace.roomy ? 60 : 52)
                  glyphSize: Style.font.iconLarge * 1.62
                  foreground: root.foreground
                  accent: root.accent
                  accentAlt: root.volumeAccent
                  primary: true
                  tooltipText: root.service && root.service.reconnecting ? "Cancel automatic resume"
                    : root.service && root.service.playing ? "Pause" : "Play"
                  enabled: !!root.service && root.service.canTogglePlayback !== false
                  onClicked: if (root.service) root.service.togglePlayback()
                }

                Row {
                  anchors.left: playerPlayButton.right
                  anchors.leftMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(10)

                  TransportButton {
                    id: playerNextButton
                    anchors.verticalCenter: parent.verticalCenter
                    controlSize: Style.space(workspace.roomy ? 45 : 38)
                    glyphSize: Style.font.icon * 1.55
                    objectName: "playerNextButton"
                    glyphText: "󰒭"
                    foreground: root.foreground
                    accent: root.accent
                    tooltipText: root.service && root.service.status && root.service.status.skipReason || "Skip"
                    enabled: root.connected && root.service && root.service.canGoNext
                    onClicked: if (root.service && root.service.canGoNext) root.service.next()
                  }

                  TransportButton {
                    id: playerThumbUpButton
                    anchors.verticalCenter: parent.verticalCenter
                    controlSize: Style.space(workspace.roomy ? 45 : 38)
                    glyphSize: Style.font.icon * 1.55
                    objectName: "playerThumbUpButton"
                    glyphText: root.service && root.service.loved ? "󰔓" : "󰔔"
                    foreground: root.connected && root.service && root.service.loved ? Commons.Color.urgent : root.muted
                    accent: Commons.Color.urgent
                    tooltipText: root.service && root.service.loved ? "Remove thumbs up" : "Thumbs up this song"
                    enabled: root.connected && root.service && root.service.hasMedia && root.service.canRate !== false
                    onClicked: if (root.service) root.service.toggleLove()
                  }
                }
              }

              ProgressTrack {
                Layout.fillWidth: true
                visible: !!(root.service && root.service.hasMedia && root.service.lengthSeconds > 0)
                position: root.service ? root.service.positionSeconds : 0
                duration: root.service ? root.service.lengthSeconds : 0
                foreground: root.foreground
                muted: root.muted
                accent: root.accent
                accentAlt: root.detailAccent
              }
            }

            // Right section: Volume slider & mute
            RowLayout {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(Style.space(245), playerFooter.width * 0.25)
              spacing: Style.space(6)

              TransportButton {
                controlSize: Style.space(29)
                objectName: "playerMuteButton"
                glyphText: volumeSlider.value <= 0.001 ? "󰝟" : "󰕾"
                foreground: root.volumeAccent
                accent: root.volumeAccent
                tooltipText: volumeSlider.value <= 0.001 ? "Unmute" : "Mute"
                enabled: root.connected && !!(root.service && root.service.volumeSupported)
                onClicked: root.toggleMute()
              }

              PlaybackSlider {
                id: volumeSlider
                objectName: "playerVolumeSlider"
                Layout.fillWidth: true
                Accessible.name: "Volume"
                trackHeight: Style.space(4)
                knobSize: Style.space(12)
                trackColor: Util.alpha(root.foreground, 0.16)
                fillColor: root.volumeAccent
                knobColor: fillColor
                minimum: 0
                maximum: 1
                step: 0.05
                sourceValue: enabled && root.service ? root.service.volume : 0
                opacity: enabled ? 1 : 0.45
                liveCommit: true
                enabled: root.connected && !!(root.service && root.service.volumeSupported)
                onCommitted: function(value) { root.setVolumeValue(value) }
              }

              Text {
                Layout.preferredWidth: Style.space(40)
                textFormat: Text.PlainText
                text: !root.connected || !root.service || !root.service.volumeSupported ? "—" : Math.round(Api.clampUnit(volumeSlider.value) * 100) + "%"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                horizontalAlignment: Text.AlignRight
              }
            }
          }
        }
      }

      MouseArea {
        id: pickerDismiss
        anchors.fill: parent
        z: 20
        visible: visualizerPicker.popupOpen
        // The picker is nested inside the workspace. Only intercept outside presses.
        containmentMask: QtObject {
          function contains(position: point): bool {
            return !visualizerPicker.popupContains(pickerDismiss, position)
          }
        }
        acceptedButtons: Qt.AllButtons
        onPressed: {
          visualizerPicker.close()
          keyRoot.forceActiveFocus()
        }
      }

      ShortcutGuide {
        anchors.fill: parent
        visible: root.shortcutHelpOpen
        z: 40
        foreground: root.foreground
        background: root.background
        accent: root.accentAlt
        secondaryAccent: root.accent
        onDismissed: root.dismissShortcutHelp()
      }
    }
  }
}
