import "winamp/Catalog.js" as Winamp
import QtQuick
import QtQuick.Controls
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Api.js" as Api
import "DesktopTransportPolicy.js" as DesktopTransport

Item {
  id: root
  property var shell: null
  property var manifest: null
  property var service: null
  readonly property alias playerWindow: window
  property bool opened: false
  property bool closingFromHost: false
  property string currentTab: "nowplaying"
  property string stationMode: "library" // library or manage
  property string stationFilter: ""
  property real volumeBeforeMute: 0.5
  property int stationCursor: 0
  // Remember an explicit choice by path, since a saved result may move
  // after pinning or a directory lookup may arrive after the library.
  property string filteredChoice: ""
  function selectResult(index) {
    if (!filteringLibrary) libraryPosition = null
    stationCursor = index
    if (currentTab !== "stations") return
    filteredChoice = filteredStations[index]?.path || ""
    // A delegate's Play/Pin action can retain focus after a mouse click.
    // Once the cursor moves, Enter must target the newly highlighted row.
    if (!stationSearch.activeFocus) stationsDeck.forceActiveFocus()
    if (index >= filteredStations.length - 5) requestMoreRadio()
  }
  function pinResult(row) {
    if (!row || !service) return
    acceptAfterSearch = false
    if (!stationSearch.activeFocus) stationsDeck.forceActiveFocus()
    filteredChoice = row.path
    service.togglePin(row)
    const next = stationIndex(filteredStations, row.path)
    if (next >= 0) stationCursor = next
    restoreFilteredChoice()
  }
  function restoreFilteredChoice() {
    if (!filteredChoice || currentTab !== "stations" || stationMode !== "library") return
    const index = stationIndex(filteredStations, filteredChoice)
    if (index < 0 || stationCursor === index) return
    stationCursor = index
    Qt.callLater(revealFilteredChoice)
  }
  function revealFilteredChoice() {
    if (!opened || !filteredChoice || currentTab !== "stations" || stationMode !== "library"
        || filteredStations[stationCursor]?.path !== filteredChoice) return
    if (launchGrid.visible) launchGrid.positionViewAtIndex(stationCursor, GridView.Contain)
    else if (searchFlick.visible) searchFlick.positionViewAtIndex(stationCursor, ListView.Contain)
  }
  onFilteredStationsChanged: if (filteredChoice) restoreFilteredChoice()
  onStationGridLayoutChanged: if (filteredChoice) Qt.callLater(revealFilteredChoice)
  property int pinCursor: -1
  property string browseTarget: "nowplaying"
  property bool shortcutHelpOpen: false
  readonly property alias pandoraStationHelpOpen: stationHelp.visible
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
      root.hidePickedStationDrawer()
      if (root.currentTab === "setup" || root.stationMode === "manage" && root.currentTab === "stations") return
      if (root.opened) root.closeSearch()
      else root.currentTab = "nowplaying"
    }
  }
  property bool returnAfterNativeSignIn: false
  // A remembered station can outlive its track. Pausing keeps the title.
  readonly property bool hasTrack: !!(service && (service.playerAvailable === undefined
    ? service.title : service.playerAvailable))
  readonly property bool launchStations: !hasTrack
  readonly property string idleTitle: service && service.status && service.status.switchingStation
    ? "Opening station…" : sessionPending ? "Connecting to Pandora…" : "Nothing playing"
  readonly property bool personalStations: !!(service && service.personalActive === true)
  readonly property bool liveRadio: !!service && service.liveRadio === true
  readonly property bool compactLive: liveRadio && currentTab === "nowplaying" && window.width < Style.space(960)
  // QWindow.visible remains true when minimized. Keep playback alive but
  // stop analysis, motion, lyric timers and lookups until the window returns.
  // Quickshell attaches its native window after opening the panel. Until
  // then Window.visibility reports Hidden, even with a visible content tree.
  // Its FloatingWindow.onVisibleChanged already closes the panel on hide.
  readonly property bool presented: opened && !movingScreen && keyRoot.Window.visibility !== Window.Minimized
    && (typeof AppPlatform === "undefined" || keyRoot.Window.visibility !== Window.Hidden)
  readonly property bool playerPresented: presented && currentTab === "nowplaying"
  readonly property bool effectsAvailable: !liveRadio || !!service.nativeAudioStream
  readonly property bool showEffects: effectsAvailable && visualizer.visualizing
  onEffectsAvailableChanged: if (!effectsAvailable) visualizerPicker.close()
  onHasTrackChanged: {
    if (!opened || currentTab === "setup") return
    if (!hasTrack && currentTab === "nowplaying") focusSearch()
    // Only a real stop or a failed handoff returns to the launch grid.
    else if (hasTrack && currentTab === "stations" && stationMode === "library"
             && service.autoHideStations !== false) closeSearch()
  }
  property bool closedAfterStationPick: false
  readonly property bool tv: typeof AppPlatform !== "undefined" && AppPlatform.tv
  property int tvColumn: 2
  readonly property var tvButtons: [playerThumbDownButton, playerSnoozeButton, playerPlayButton,
                                    playerNextButton, playerThumbUpButton]
  // Windows also allows the Mac's 560 × 400 minimum. Reuse its single-pane
  // layout there without changing the user's normal drawer preference.
  readonly property bool compactMac: (window.cocoa === true || window.windowsDesktop === true) && !fullscreen
    && (window.width < Style.space(960) || window.height < Style.space(620))
  readonly property bool singlePaneMac: compactMac && window.width < Style.space(window.windowsDesktop === true ? 800 : 735)
  // In the Mac window, keep the full Stations page in cards regardless
  // of the current track. The separate player drawer keeps its list.
  readonly property bool macStationCards: (window.cocoa === true || compactMac && launchStations)
    && !fullscreen && currentTab === "stations"
  readonly property bool stationGridLayout: !winamp && (macStationCards || (launchStations && !compactMac))
  // The Winamp playlist stays docked when the player enters fullscreen.
  // An expanded effect still has its own temporary drawer.
  readonly property bool fullscreenDrawer: immersive && (!winamp || winampEffect)
  readonly property bool sidebarCollapsed: fullscreenDrawer ? !showFullscreenSidebar : singlePaneMac || launchStations || closedAfterStationPick || (service && service.stationSidebarCollapsed !== undefined
    ? service.stationSidebarCollapsed : localSidebarCollapsed)
  // True while the window is being moved to another monitor. Quickshell
  // hides and re-shows the window for that; the hide is not a close.
  property bool movingScreen: false
  // Quickshell wraps the Qt window in a FloatingWindow.
  readonly property bool fullscreen: keyRoot.Window.visibility === Window.FullScreen
    || (window.cocoa === true && window.displayFullscreen === true)
  readonly property bool immersive: fullscreen && currentTab === "nowplaying"
    && showEffects && hasTrack
  property bool showFullscreenSidebar: false
  onFullscreenChanged: showFullscreenSidebar = false
  property int fullscreenRestoreVisibility: Window.Windowed
  readonly property bool windowsWindowControls: Qt.platform.os === "windows" && window.windowsDesktop === true
  readonly property bool windowMaximized: window.visibility === Window.Maximized

  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "io.github.micro23.micro-pandora"
  property bool winampEffect: false
  // Only the portable desktop host exposes this hint.
  function resetWindowLevel() {
    if (window && window.winampOnTop === true) window.winampOnTop = false
  }
  onOpenedChanged: if (!opened) resetWindowLevel()
  onWinampChanged: {
    if (!winamp) resetWindowLevel()
    winampEffect = false
    if (!winamp && winampBar) {
      winampBar.shaded = false
      winampBar.playlistShaded = false
      playlistOrder = 0
      winampBar.eqOpen = false
      if (equalizer.processor?.engaged) equalizer.processor.off()
    }
  }
  readonly property bool winamp: !!service && (service.themeMode !== undefined
    ? service.themeMode === "winamp" : !!service.winampEnabled)
  // Color theme transforms may leave the selection almost the same color
  // as its text. Apply the upstream contrast fallback to desktop rows only.
  function skinLuminance(hex) {
    function linear(start) {
      const x = parseInt(hex.slice(start,start+2),16)/255
      return x <= .04045 ? x/12.92 : Math.pow((x+.055)/1.055,2.4)
    }
    return .2126*linear(1)+.7152*linear(3)+.0722*linear(5)
  }
  readonly property int displayedSkin: liveSkins && liveSkins.browsing && winamp
    ? liveSkins.candidate : (service && service.winampSkin || 0)
  readonly property var skin: {
    const original = Winamp.skins[displayedSkin] || Winamp.skins[0]
    if (!winamp || tv) return original
    const adjusted = original.slice()
    for (const slot of [9,11,13]) {
      const bg = skinLuminance(original[slot])
      const fg = skinLuminance(original[slot+1])
      if ((Math.max(bg,fg)+.05)/(Math.min(bg,fg)+.05) < 3)
        adjusted[slot+1] = bg > .179 ? "#000000" : "#ffffff"
    }
    return adjusted
  }
  readonly property color listSecondary: winamp ? listInk : accentAlt
  readonly property color listInk: winamp ? skin[10] : foreground
  readonly property color listMuted: winamp ? Qt.tint(skin[10],Util.alpha(skin[9],.14)) : muted
  readonly property color listAccent: winamp ? skin[10] : selectionAccent
  readonly property color skinCase: Qt.tint(skin[2], "#a010101e")
  readonly property color skinInk: Qt.color(skin[3]).hslLightness < .45 ? Qt.tint(skin[3], "#baffffff") : skin[3]
  readonly property bool useOmarchyTheme: winamp || !!(service && service.useOmarchyTheme)
  readonly property var artPalette: (!useOmarchyTheme && service && service.artPalette) || ({})
  readonly property bool lightTheme: Commons.Color.background.hslLightness > 0.55
  property color foreground: winamp ? skinInk : artPalette.foreground
    || (!useOmarchyTheme && lightTheme ? "#f4f4f6" : Commons.Color.foreground)
  property color background: winamp ? "#060608" : artPalette.background
    || (!useOmarchyTheme && lightTheme ? Qt.tint("#15171d", Util.alpha(Commons.Color.background, 0.08)) : Commons.Color.background)
  property color alternateSurface: artPalette.backgroundAlt || background
  property color accent: winamp ? Qt.tint(skin[4], "#40ffffff") : artPalette.accent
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
  readonly property bool artworkStage: currentTab === "nowplaying" && hasTrack
    && !liveRadio && !visualizer.visualizing && !useOmarchyTheme
  readonly property color controlSurface: winamp ? skinCase : useOmarchyTheme ? background
    : artworkStage && artPalette.background ? Qt.darker(background, 1.55) : "#05070a"

  // Keep ink and surfaces on the same frame during light/dark changes.
  // Artwork crossfades separately. Only decorative colors interpolate.
  Behavior on accent { ColorAnimation { duration: Style.duration(440); easing.type: Easing.OutCubic } }
  Behavior on volumeAccent { ColorAnimation { duration: Style.duration(440); easing.type: Easing.OutCubic } }
  Behavior on artAccent { ColorAnimation { duration: Style.duration(440); easing.type: Easing.OutCubic } }
  Behavior on detailAccent { ColorAnimation { duration: Style.duration(440); easing.type: Easing.OutCubic } }
  Behavior on accentAlt { ColorAnimation { duration: Style.duration(440); easing.type: Easing.OutCubic } }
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
  readonly property bool failedRadio: liveRadio && !!service.radioError
  readonly property string playbackError: service?.savedPlaybackMessage || (failedRadio ? service.radioError : service && service.reconnecting
    ? (liveRadio ? "Reconnecting to the broadcast…" : "Waiting for service… Playback will resume automatically.")
    : service ? service.lastError || "" : "")
  // Fold only the local filter. Pandora gets the original spelling for catalog searches.
  readonly property bool desktopStationControls: !tv && !!service
  readonly property bool radioAvailable: !!service && service.radioAvailable === true && !tv
  readonly property var libraryFilters: ["All", "Pinned", "Recent", "Local", "Nationwide"]
  property string libraryFilter: "All"
  function hasStationFilter() { return libraryFilter !== "All" || !!stationFilter.trim() }
  readonly property bool filteringLibrary: hasStationFilter()
  readonly property bool directoryFilter: libraryFilter === "Local" || libraryFilter === "Nationwide"
  // When clearing a large result set, let both views discard the obsolete
  // slots before they start incubating offscreen library cards again.
  property bool prefetchLibrary: true
  onFilteringLibraryChanged: {
    if (filteringLibrary) prefetchLibrary = false
    else Qt.callLater(function() { root.prefetchLibrary = !root.filteringLibrary })
  }
  function chooseFilter(name) {
    libraryFilter = name
    stationSearch.forceActiveFocus()
    stationSearch.deselect()
    stationSearch.cursorPosition = stationSearch.text.length
  }
  onLibraryFilterChanged: resetResults()
  onRadioAvailableChanged: if (!radioAvailable) libraryFilter = "All"
  readonly property bool browsingLibrary: presented && currentTab === "stations" && stationMode === "library"
  readonly property string radioTerm: {
    if (!radioAvailable || stationMode !== "library") return ""
    const term = stationFilter.trim()
    if (libraryFilter === "All") return term
    if (!directoryFilter) return ""
    return ((libraryFilter === "Local" ? (root.service?.listening?.localQuery || "local") + " " : "national ") + term).trim()
  }
  property var radioResults: []
  property int radioLimit: 30
  property bool radioFailed: false
  readonly property bool hasMoreRadio: radioResults.length >= radioLimit
  function requestMoreRadio() {
    if (!browsingLibrary || waitingForRadio || !hasMoreRadio || !radioTerm || radioFailed) return
    radioLimit += 30
    waitingForRadio = true
    radioDelay.restart()
  }
  function checkRadioScroll(view) {
    if (!view.visible || !hasMoreRadio || view.contentY <= view.originY) return
    if (view.contentHeight - view.contentY + view.originY - view.height < Math.max(90, view.height * 0.55))
      requestMoreRadio()
  }
  function retryRadioSearch() {
    radioFailed = false
    waitingForRadio = true
    radioDelay.restart()
  }
  property bool waitingForRadio: false
  property bool acceptAfterSearch: false
  onRadioTermChanged: {
    radioDelay.stop()
    radioTimeout.stop()
    acceptAfterSearch = false
    radioResults = []
    radioLimit = 30
    radioFailed = false
    waitingForRadio = radioTerm.length >= 2 && radioTerm.length <= 128
    if (waitingForRadio && browsingLibrary) radioDelay.restart()
  }
  // Preserve loaded pages and the selected station across Preferences and
  // Now Playing. Leaving the browser always cancels a queued Enter.
  onBrowsingLibraryChanged: {
    if (!browsingLibrary) {
      acceptAfterSearch = false
      radioDelay.stop()
    } else if (waitingForRadio && !radioTimeout.running) radioDelay.restart()
  }
  // A category tap is a complete request. Keep typing and paging coalesced.
  readonly property int radioDelayMs: directoryFilter && !stationFilter.trim() && radioLimit === 30 ? 0 : 120
  Timer {
    id: radioDelay
    interval: root.radioDelayMs
    onTriggered: {
      if (!root.waitingForRadio || !root.browsingLibrary) return
      radioTimeout.restart()
      if (!root.service.searchRadio(root.radioTerm, root.radioLimit)) {
        radioTimeout.stop()
        root.searchFailed()
      }
    }
  }
  Timer {
    id: radioTimeout
    interval: 8000
    onTriggered: root.searchFailed()
  }
  function searchFailed() {
    waitingForRadio = false
    acceptAfterSearch = false
    radioFailed = true
  }
  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onRadioMatches(term, rows) { root.showRadioResults(term, rows) }
  }
  function showRadioResults(term, rows) {
    if (!waitingForRadio || term !== radioTerm) return
    radioTimeout.stop()
    radioResults = rows
    waitingForRadio = false
    if (acceptAfterSearch && browsingLibrary && !stationHelp.visible && !shortcutHelpOpen) acceptStationSearch()
    acceptAfterSearch = false
  }
  function acceptStationSearch() {
    if (waitingForRadio && !radioResults.length && !filteredChoice) acceptAfterSearch = true
    else if (radioFailed && !filteredStations.length) retryRadioSearch()
    else if (!filteredStations.length && stationFilter.trim() && libraryFilter === "All") focusAddStation()
    else activateCursorStation()
  }
  readonly property var searchKeys: new Array(service?.orderedStations?.length || 0)
  // Resolve Recent once per library/history change, outside the typing path.
  readonly property var recentStations: {
    if (libraryFilter !== "Recent" || !service) return []
    const all = service.orderedStations || service.stations || []
    const byPath = new Map(all.map(row => [row.path, row]))
    return (service.recentPaths || []).map(path => byPath.get(path)).filter(Boolean)
  }
  readonly property var filteredStations: {
    if (libraryFilter === "Pinned") return Api.filterStations(service?.pinnedStations || [], stationFilter)
    if (libraryFilter === "Recent") return Api.filterStations(recentStations, stationFilter)
    const all = service ? service.orderedStations || service.stations || [] : []
    const matches = directoryFilter ? [] : Api.filterStations(all, stationFilter, searchKeys)
    return Api.mergeStationResults(all, matches, radioTerm, radioResults)
  }

  property int playlistOrder: 0
  function orderEditor(order) {
    const pin = browseTarget === "nowplaying" ? pinnedStations[pinCursor]?.path : ""
    const station = browseTarget === "stations" ? cursorPath() : ""
    playlistOrder = order
    if (pin) pinCursor = stationIndex(pinnedStations,pin)
    if (station) stationCursor = stationIndex(unpinnedStations,station)
    Qt.callLater(function() {
      if (pin) pinnedFlick.positionViewAtIndex(root.pinCursor,ListView.Contain)
      if (station) root.scrollSidebarToCursor()
      keyRoot.forceActiveFocus()
    })
  }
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
    if (service && typeof service.activatePlayer === "function") service.activatePlayer()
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
    filteredChoice = playingAt >= 0 ? filteredStations[playingAt]?.path || "" : ""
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

  function closeWindowOnly() {
    if (shell && typeof shell.hideToTray === "function") shell.hideToTray()
    else requestClose()
  }

  function toggleWindowMaximized() {
    if (!windowsWindowControls || fullscreen) return
    if (windowMaximized) window.showNormal()
    else window.showMaximized()
  }

  function toggleFullscreen() {
    const target = keyRoot.Window.window
    if (!target) return
    if (window.cocoa === true && target.visibility !== Window.FullScreen
        && typeof AppPlatform !== "undefined" && AppPlatform.toggleDisplayFullscreen(target)) return
    if (fullscreen) {
      if (window.cocoa === true && typeof window.deferWinampExit === "function" && window.deferWinampExit()) return
      if (fullscreenRestoreVisibility === Window.Maximized) target.showMaximized()
      else target.showNormal()
    } else {
      fullscreenRestoreVisibility = target.visibility
      if (winamp && !tv && window.cocoa === true && typeof window.watchWinampFullscreen === "function")
        window.watchWinampFullscreen()
      target.showFullScreen()
    }
  }

  function stopAndClose() {
    if (service) service.stopAndQuit()
    requestClose()
  }

  function pageTitle() {
    if (currentTab === "stations") return winamp ? "PLAYLIST EDITOR" : "Stations"
    if (currentTab === "setup") return "Preferences"
    if (liveRadio) return "Live radio"
    return ""
  }

  property string preferencesReturnTab: "nowplaying"
  function chooseTab(id) {
    if (id === "setup" && currentTab !== "setup") preferencesReturnTab = currentTab
    currentTab = id
  }

  function leavePreferences() {
    if (preferencesReturnTab === "stations" && stationMode === "library") focusSearch()
    else {
      chooseTab(preferencesReturnTab)
      keyRoot.forceActiveFocus()
    }
  }

  // Each Escape consumes just the frontmost layer. Hiding leaves the session alive.
  function windowsBack() {
    if (stationHelp.visible) stationHelp.close()
    else if (shortcutHelpOpen) dismissShortcutHelp()
    else if (visualizerPicker.popupOpen) {
      visualizerPicker.close()
      keyRoot.forceActiveFocus()
    } else if (fullscreen) toggleFullscreen()
    else if (currentTab === "setup") leavePreferences()
    else if (currentTab === "stations") {
      if (stationMode === "manage" && editor.target) editor.cancel()
      else if (stationFilter) stationFilter = ""
      else if (libraryFilter !== "All") chooseFilter("All")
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
    if (singlePaneMac) {
      if (currentTab === "stations") closeSearch()
      else focusSearch()
      return
    }
    if (fullscreenDrawer) {
      showFullscreenSidebar = !showFullscreenSidebar
      return
    }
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
    if (winamp && playlistOrder)
      out.sort((a,b) => playlistOrder * String(a.name || "").localeCompare(String(b.name || "")))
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
    if (winamp) return pinnedStations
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
      pinnedFlick.positionViewAtIndex(pinCursor, ListView.Center)
      Qt.callLater(function() { keyRoot.forceActiveFocus() })
      return
    }
    var list = keyboardStations
    if (!list.length) return
    selectResult(wrapIndex(stationCursor, list.length, delta))
    if (stationGridLayout)
      Qt.callLater(function() { launchGrid.positionViewAtIndex(stationCursor, GridView.Contain) })
    else if (currentTab === "stations")
      Qt.callLater(function() { searchFlick.positionViewAtIndex(stationCursor, ListView.Contain) })
    else Qt.callLater(scrollSidebarToCursor)
  }

  function scrollSidebarToCursor() {
    if (stationFlick.count) stationFlick.positionViewAtIndex(stationCursor, ListView.Contain)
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

  function hidePickedStationDrawer() {
    closedAfterStationPick = true
    showFullscreenSidebar = false
  }

  function playStation(path) {
    acceptAfterSearch = false
    if (!service || !path || service.pendingStationPick === path) return
    libraryPosition = null
    if (filteringLibrary && currentTab === "stations") filteredChoice = path
    service.activateStation(path)
    // The first title can reveal the player before audio starts. A pick
    // from the library must already have a closed drawer on that frame.
    if (currentTab === "stations" && service.autoHideStations !== false && service.pendingStationPick)
      hidePickedStationDrawer()
  }

  function focusStationField() {
    if (!opened || currentTab !== "stations") return
    // focusSearch selects the first station. Retained views still remember
    // the previous scroll offset, so align the visible one after layout.
    if (stationMode === "library" && stationCursor === 0) {
      if (launchGrid.visible) launchGrid.positionViewAtBeginning()
      else if (searchFlick.visible) searchFlick.positionViewAtBeginning()
    }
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
    if (!filteringLibrary) {
      libraryPosition = null
      filteredChoice = ""
      launchGrid.positionViewAtBeginning()
      searchFlick.positionViewAtBeginning()
    } else restoreFilteredChoice()
    Qt.callLater(focusStationField)
  }

  function focusAddStation() {
    acceptAfterSearch = false
    if (personalStations && typeof service.openMusicSources === "function") {
      service.openMusicSources()
      return
    }
    const hostWindow = keyRoot.Window.window
    stationHelp.present(hostWindow ? hostWindow.activeFocusItem : null,
      currentTab === "stations" && (!filteredStations.length || filteredStations[0].live) ? stationFilter : "")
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
      pinnedFlick.positionViewAtIndex(pinCursor, ListView.Center)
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
    if (sidebarCollapsed || workspace.strip) {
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
    } else service.setVolume(service.lastAudibleVolume || volumeBeforeMute || 0.5)
  }

  function pinCursorStation() {
    if (!service) return
    // A filter can briefly be empty during a directory lookup. Never
    // redirect a pin intended for a result to the playing station.
    if (currentTab === "stations") {
      pinResult(filteredStations[stationCursor])
      return
    }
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
        if (currentTab === "stations") pinResult(list[index])
        else service.togglePin(list[index])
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
    if (service) service.lyricsPanelVisible = presented
  }
  onPresentedChanged: if (service) service.lyricsPanelVisible = presented
  onCurrentTabChanged: {
    if (currentTab !== "nowplaying") winampEffect = false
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
    if (!connected) {
      libraryPosition = null
      filteredChoice = ""
      stationFilter = ""
      Qt.callLater(maybeOpenSetup)
    }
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
  onStationFilterChanged: resetResults()
  // A search temporarily replaces the full library. Keep keyboard selection
  // separate from the viewport, which may have been scrolled with a mouse.
  property var libraryPosition: null
  function restoreLibraryPosition() {
    if (filteringLibrary || !libraryPosition) return
    const saved = libraryPosition
    libraryPosition = null
    if (!browsingLibrary || !connected || service.libraryScope !== saved.scope) return
    const index = stationIndex(filteredStations, saved.path)
    if (index < 0) return
    stationCursor = index
    filteredChoice = saved.choice
    const view = stationGridLayout ? launchGrid : searchFlick
    view.forceLayout()
    if (index === saved.index && saved.grid === stationGridLayout
        && view.width === saved.width && view.height === saved.height) {
      view.contentY = view.originY + Math.max(0, Math.min(saved.offset, view.contentHeight - view.height))
    } else {
      view.positionViewAtIndex(index, stationGridLayout ? GridView.Contain : ListView.Contain)
    }
  }
  function resetResults() {
    // The change handler runs before the derived filteringLibrary binding.
    const filtering = hasStationFilter()
    if (!tv && browsingLibrary && connected && filtering && !libraryPosition) {
      const view = stationGridLayout ? launchGrid : searchFlick
      const all = service.orderedStations || service.stations || []
      libraryPosition = {scope: service.libraryScope, path: filteredChoice || all[stationCursor]?.path,
        choice: filteredChoice, index: stationCursor, grid: stationGridLayout, width: view.width,
        height: view.height, offset: view.contentY - view.originY}
    }
    filteredChoice = ""
    if (currentTab !== "stations") return
    stationCursor = 0
    if (launchGrid) launchGrid.positionViewAtBeginning()
    if (searchFlick) searchFlick.positionViewAtBeginning()
    if (!filtering && libraryPosition) Qt.callLater(restoreLibraryPosition)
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
    ListeningTools { id: listeningTools; playerService: root.service }
    Shortcut {
      sequence: "Ctrl+Shift+L"
      enabled: root.presented && !!root.service?.listening
      onActivated: root.service.listening.requested("Listening tools")
    }

    visible: root.opened
    title: "Micro-Pandora"
    color: root.surface
    implicitWidth: 1440
    implicitHeight: 900
    minimumSize: window.cocoa || window.windowsDesktop ? Qt.size(560, 400) : Qt.size(850, 600)

    onVisibleChanged: {
      if (!visible && root.opened && !root.closingFromHost && !root.movingScreen)
        root.requestClose()
    }

    DesktopWindowKeys {
      enabled: root.opened && !root.tv
      onCloseWindow: root.closeWindowOnly()
      onQuitPlayer: root.stopAndClose()
    }

    FocusScope {
      id: keyRoot
      anchors.fill: parent
      focus: true
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      PandoraStationHelp {
        id: stationHelp
        onStationAdded: message => notice.showMessage(message)
        service: root.service
        allowBrowser: !root.tv
        liveRadioAvailable: root.radioAvailable
        ink: root.foreground
        surface: root.controlSurface
        accent: root.selectionAccent
        fontFamily: root.displayFamily
      }

      UpdateNotice {
        id: notice
        updater: root.updater
        surface: root.surface
        ink: root.foreground
        accent: root.accent
      }

      AlbumBackdrop {
        id: windowBackdrop
        artworkStage: root.artworkStage
        effectStage: root.immersive && root.showEffects
        orbitStage: root.effectsAvailable && root.currentTab === "nowplaying" && visualizer.displayMode === 2
        objectName: "windowAlbumBackdrop"
        anchors.fill: parent
        visible: root.opened
        fullWindow: true
        animateColors: false
        showArtwork: !root.liveRadio && !root.useOmarchyTheme && root.connected
        baseColor: (orbitStage || effectStage) && !root.useOmarchyTheme ? Qt.darker(root.background, 2.25) : root.surface
        secondaryColor: (orbitStage || effectStage) && !root.useOmarchyTheme ? baseColor : Qt.tint(root.surface, Util.alpha(root.alternateSurface, 0.52))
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

      // The popup owns keyboard focus. The active player itself previews each look.
      WinampPicker {
        id: liveSkins
        live: true
        livePalette: root.skin
        service: root.service
        visible: false
        readonly property bool available: root.presented && root.winamp && !root.tv
          && root.currentTab === "nowplaying" && !root.shortcutHelpOpen && !stationHelp.visible
        onAvailableChanged: if (!available && browsing) dismiss()
      }
      Shortcut {
        sequence: "Ctrl+K"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: liveSkins.available && !liveSkins.browsing && !winampBar.menuActive && skinDesk.active
        onActivated: liveSkins.openBrowser()
      }
      Shortcut {
        sequence: "V"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.presented && root.effectsAvailable && !root.shortcutHelpOpen && !stationHelp.visible
          && !(root.winamp && !root.tv && root.currentTab === "nowplaying")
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
        enabled: root.opened && !root.shortcutHelpOpen && !stationHelp.visible && !liveSkins.browsing
        onActivated: root.toggleFullscreen()
      }

      Shortcut {
        sequence: "L"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.presented && !liveSkins.browsing && (!root.liveRadio || !!root.service.lyricsKey) && !root.shortcutHelpOpen && !stationHelp.visible
          && root.currentTab !== "setup"
          && !(stationSearch.visible && stationSearch.activeFocus)
        onActivated: root.toggleLyrics()
      }

      Shortcut {
        sequence: "S"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.opened && !liveSkins.browsing && !root.shortcutHelpOpen && !stationHelp.visible
          && !(keyRoot.Window.window && (keyRoot.Window.window.activeFocusItem instanceof TextInput
            || keyRoot.Window.window.activeFocusItem instanceof TextEdit))
        onActivated: root.toggleSidebar()
      }

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (stationHelp.visible || liveSkins.browsing) return
        if (Api.handleMediaKey(event, root.service, root.toggleMute)) {
          event.accepted = true
          return
        }
        var ctrl = !!(event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))
        var activeItem = keyRoot.Window.window ? keyRoot.Window.window.activeFocusItem : null
        var typing = activeItem instanceof TextInput || activeItem instanceof TextEdit

        var back = event.key === Qt.Key_Escape || (root.tv && event.key === Qt.Key_Back)
        if (back && root.winampEffect) {
          root.winampEffect = false
          event.accepted = true
          return
        }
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

        if (!typing && liveSkins.available && skinDesk.active && !winampBar.menuActive
            && !visualizerPicker.popupOpen && winampBar.handlePlayerKey(event)) {
          event.accepted = true
          return
        }

        if (root.currentTab === "stations" && root.stationMode === "library" && root.radioAvailable
            && (event.modifiers & Qt.AltModifier) && event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
          root.chooseFilter(root.libraryFilters[event.key - Qt.Key_1])
          event.accepted = true
          return
        }
        if (!ctrl && !(event.modifiers & Qt.AltModifier) && !typing && event.key === Qt.Key_F) {
          root.focusSearch()
          event.accepted = true
          return
        }
        if (ctrl && event.key === Qt.Key_P && root.currentTab !== "setup"
            && root.stationMode === "library" && (!typing || stationSearch.activeFocus)) {
          if (!event.isAutoRepeat) root.pinCursorStation()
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
            root.leavePreferences()
            event.accepted = true
          }
          return
        }

        if (radioLyrics.active && !typing && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
          radioLyrics.item.scrollPage(event.key === Qt.Key_PageUp ? -1 : 1)
          event.accepted = true
          return
        }
        if (!typing && root.effectsAvailable && root.currentTab === "nowplaying" && event.key === Qt.Key_V && (event.modifiers & Qt.AltModifier)) {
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
          else if (root.currentTab === "stations" && root.stationFilter) root.stationFilter = ""
          else if (root.currentTab === "stations" && root.libraryFilter !== "All") root.chooseFilter("All")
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
          if (playlistTools.visible) playlistFind.forceActiveFocus()
          else drawerSearch.forceActiveFocus()
          event.accepted = true
        } else if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
          // While editing a filter, Left/Right move the caret. Up/Down
          // must still reach every matching card, even on a single row.
          const stride = root.stationGridLayout && root.stationMode === "library"
            && !(stationSearch.activeFocus && root.stationFilter) ? launchGrid.columns : 1
          root.moveStation(event.key === Qt.Key_Down ? stride : -stride)
          event.accepted = true
        } else if (root.stationGridLayout && root.stationMode === "library" && !ctrl
            && (!typing || !root.stationFilter) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
          root.moveStation(event.key === Qt.Key_Right ? 1 : -1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (root.tv && event.key === Qt.Key_Select)) {
          if (!event.isAutoRepeat) {
            if (root.currentTab === "stations" && root.stationMode === "library")
              root.acceptStationSearch()
            else root.activateCursorStation()
          }
          event.accepted = true
        } else if (typing) {
          return
        } else if (root.winamp && root.currentTab === "nowplaying" && event.modifiers === Qt.NoModifier
            && (root.tv || (skinDesk.active && !winampBar.menuActive))
            && ([Qt.Key_X, Qt.Key_C, Qt.Key_V, Qt.Key_B].includes(event.key) || (!root.tv && [Qt.Key_J, Qt.Key_Z].includes(event.key)))) {
          if (!event.isAutoRepeat && root.service) {
            if (event.key === Qt.Key_Z) winampBar.previousStation()
            if (event.key === Qt.Key_J) root.focusSearch()
            if (event.key === Qt.Key_X && !root.service.playing && root.service.canTogglePlayback) root.service.play()
            if (event.key === Qt.Key_C && root.service.playing && root.service.canTogglePlayback) root.service.pause()
            if (event.key === Qt.Key_V && root.service.canStop) root.service.stopPlayback()
            if (event.key === Qt.Key_B && root.service.canGoNext) root.service.next()
          }
          event.accepted = true
        } else if (event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier) {
          if (!event.isAutoRepeat && root.service) root.service.togglePlayback()
          event.accepted = true
        } else if (ctrl && event.key === Qt.Key_Right) {
          if (!event.isAutoRepeat && root.service && root.service.canGoNext) root.service.next()
          event.accepted = true
        } else if (event.key === Qt.Key_M && event.modifiers === Qt.NoModifier) {
          if (!event.isAutoRepeat) root.toggleMute()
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
        anchors.margins: Style.space(root.compactMac ? 8 : 12)

        Item {
          id: workspace
          anchors.leftMargin: liveSkins.drawerWidth
          readonly property bool roomy: width >= Style.space(1120)
          // Dock the same editor below the player when it fits. Measure against
          // the unsplit workspace so a resize cannot feed back into the decision.
          readonly property bool modernFace: root.winamp && !root.winampEffect
            && root.currentTab === "nowplaying" && root.displayedSkin > 40
          readonly property real playerSpan: winampBar.zoom > 0 ? Math.min(width,354*winampBar.zoom) : width
          readonly property real skinHeight: Math.ceil(playerSpan /
            (winampBar.shaded ? root.skin[16][0] : root.skin[1]))
          readonly property real playerSpace: skinHeight + (modernFace ? 0 : pageHeader.height + Style.space(10))
          readonly property bool strip: winampBar.playlistShaded && winampBar.visible && !root.sidebarCollapsed
          onStripChanged: if (strip) {
            root.browseTarget = "player"
            keyRoot.forceActiveFocus()
          }
          readonly property bool stackPlaylist: !strip && root.winamp && !winampBar.eqOpen && !root.winampEffect && !root.sidebarCollapsed
            && root.currentTab === "nowplaying" && !root.singlePaneMac && !root.launchStations
            && !lyricsStage.visible && height-playerSpace >= Style.space(root.pinnedStations.length ? 420 : 320)
          z: visualizerPicker.popupOpen ? 30 : 0
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: playerFooter.top
          anchors.bottomMargin: Style.space(root.compactMac ? 7 : 12)
          // Measure only when the drawer can be used, never per resize step.
          // Once its maximum width is reached, longer names use FullLabel.
          readonly property real widestStation: {
            if (root.launchStations || root.singlePaneMac) return 0
            const limit = Style.space(root.compactMac ? 164 : 194)
            let longest = 0
            for (const station of root.pinnedStations.concat(root.unpinnedStations)) {
              longest = Math.max(longest, drawerFont.advanceWidth(String(station.name || "Station")))
              if (longest >= limit) break
            }
            return Math.ceil(longest)
          }
          readonly property real sidebarWidth: root.compactMac
            ? Math.min(Style.space(242), width * 0.30, Math.max(Style.space(195), widestStation + Style.space(78)))
            : Math.min(Style.space(336), width * 0.40, Math.max(Style.space(210), widestStation + Style.space(142)))

          FontMetrics {
            id: drawerFont
            font.family: root.displayFamily
            font.pixelSize: Math.round(Style.font.title * 1.22)
            font.weight: Font.DemiBold
          }

          component EditorButton: Controls.Button {
            property color ink: down || hovered ? root.skin[12] : root.skin[14]
            background: Rectangle {
              color: parent.down || parent.hovered ? root.skin[11] : root.skin[13]
              border.color: root.skin[2]
            }
            contentItem: Text {
              text: parent.text
              color: parent.ink
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              font.pixelSize: Style.space(14)
              fontSizeMode: Text.HorizontalFit
            }
          }

          Rectangle {
            id: stripDock
            objectName: "editorStrip"
            visible: workspace.strip
            anchors.bottom: parent.bottom
            width: parent.width
            height: Style.space(32)
            color: root.skin[2]
            border.color: root.skin[13]
            Image {
              anchors.fill: parent
              source: stripDock.visible && winampBar.playlistArt ? Qt.resolvedUrl("winamp/"+winampBar.playlistArt) : ""
            }
            RowLayout {
              anchors.fill: parent
              anchors.margins: Style.space(4)
              spacing: Style.space(4)
              EditorButton {
                Layout.preferredWidth: Style.space(25)
                Layout.fillHeight: true
                text: "≡"
                Accessible.name: "Playlist file menu"
                onClicked: winampBar.editorMenu(0,this)
              }
              Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: root.skin[9]
                FullLabel {
                  objectName: "stripStation"
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(6)
                  color: root.skin[10]
                  font.pixelSize: Style.space(15)
                  text: {
                    if (!stripDock.visible || !root.service?.stationPath) return "PLAYLIST EDITOR"
                    const rows = root.pinnedStations.concat(root.unpinnedStations)
                    const i = root.stationIndex(rows,root.service.stationPath)
                    return i < 0 ? root.service.stationName : (i+1)+".  "+rows[i].name
                  }
                }
                TapHandler { onDoubleTapped: winampBar.playlistShaded = false }
              }
              EditorButton {
                objectName: "restoreEditor"
                Layout.preferredWidth: Style.space(25)
                Layout.fillHeight: true
                text: "□"
                Accessible.name: "Restore Playlist Editor"
                onClicked: winampBar.playlistShaded = false
              }
              EditorButton {
                Layout.preferredWidth: Style.space(25)
                Layout.fillHeight: true
                text: "×"
                Accessible.name: "Hide Playlist Editor"
                onClicked: root.toggleSidebar()
              }
            }
          }

          Item {
            id: sidebarSlot
            objectName: "stationSidebar"
            // Do not build a second set of station delegates behind the
            // launch grid. Keep them warm after the first drawer opening.
            property bool openedOnce: false
            onVisibleChanged: if (visible && width > 0) openedOnce = true
            onWidthChanged: if (visible && width > 0) openedOnce = true
            Component.onCompleted: if (visible && width > 0) openedOnce = true
            visible: !root.launchStations && !root.singlePaneMac
            anchors.left: parent.left
            y: workspace.stackPlaylist ? workspace.playerSpace + Style.space(4) : 0
            width: root.sidebarCollapsed || workspace.strip ? 0 : workspace.stackPlaylist ? parent.width
              : workspace.sidebarWidth + Style.space(root.compactMac ? 8 : 12)
            height: parent.height - y
            clip: true
            Behavior on width {
              enabled: !root.winamp && !root.launchStations && !root.singlePaneMac && root.currentTab !== "stations"
              NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic }
            }

            DeckSurface {
              id: sidebar
              width: workspace.stackPlaylist ? parent.width : workspace.sidebarWidth
              height: parent.height
              visible: sidebarSlot.width > 0
              enabled: !root.sidebarCollapsed
              baseColor: Qt.tint(root.surface, Util.alpha(root.listAccent, 0.11))
              accent: root.listSecondary
              secondaryAccent: root.detailAccent
              themed: !root.winamp
              litEdge: true
              radius: root.winamp ? 0 : Style.space(16)

              Image {
                anchors.fill: parent
                visible: root.winamp
                source: visible && root.skin[7] ? Qt.resolvedUrl("winamp/" + root.skin[7]) : ""
                Rectangle {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  color: root.skin[9]
                }
              }

              ColumnLayout {
                anchors.fill: parent
                anchors.margins: Style.space(root.compactMac ? 8 : 12)
                spacing: Style.space(root.compactMac ? 5 : 10)

                Rectangle {
                  visible: root.winamp
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(31)
                  color: root.skin[9]
                  Column {
                    anchors.centerIn: parent
                    width: parent.width
                    spacing: 2
                    Repeater {
                      model: 5
                      Rectangle { width: parent.width; height: 2; color: root.skin[4] }
                    }
                  }
                  Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, playlistCaption.implicitWidth + Style.space(12))
                    height: parent.height
                    color: root.skin[9]
                    Text {
                      textFormat: Text.PlainText
                      id: playlistCaption
                      anchors.fill: parent
                      horizontalAlignment: Text.AlignHCenter
                      verticalAlignment: Text.AlignVCenter
                      color: root.listInk
                      font.bold: true
                      font.pixelSize: Style.space(15)
                      fontSizeMode: Text.HorizontalFit
                      text: "PLAYLIST EDITOR"
                    }
                  }
                  MouseArea {
                    objectName: "editorTitle"
                    anchors.fill: parent
                    enabled: winampBar.visible
                    onDoubleClicked: winampBar.playlistShaded = true
                  }
                }
                Rectangle {
                  visible: winampBar.visible && !root.tv
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(25)
                  gradient: Gradient {
                    GradientStop { position: 0; color: winampBar.menuColors[0] }
                    GradientStop { position: .5; color: winampBar.menuColors[1] }
                    GradientStop { position: 1; color: winampBar.menuColors[2] }
                  }
                  Row {
                    anchors.fill: parent
                    Repeater {
                      model: ["File","Playlist","Sort","Help"]
                      EditorButton {
                        required property int index
                        required property string modelData
                        objectName: "editor"+modelData
                        text: modelData
                        padding: 1
                        ink: down || hovered ? root.skin[12] : winampBar.menuColors[3]
                        background: Rectangle { color: parent.down || parent.hovered ? root.skin[11] : "transparent" }
                        width: Math.min(parent.width,Style.space(207)) * [0.2,0.33,0.22,0.25][index]
                        height: parent.height
                        onClicked: winampBar.editorMenu(index,this)
                      }
                    }
                  }
                }
                RowLayout {
                  visible: !root.winamp
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(root.compactMac ? 31 : 41)
                  spacing: Style.space(9)

                  Rectangle {
                    Layout.preferredWidth: Style.space(33)
                    Layout.preferredHeight: Style.space(33)
                    radius: Style.space(9)
                    color: Util.alpha(root.listSecondary, 0.15)
                    border.color: Util.alpha(root.listSecondary, 0.34)
                    border.width: 1

                    OpticalGlyph {
                      anchors.centerIn: parent
                      width: Style.space(18)
                      height: width
                      text: "󰝚"
                      color: root.listSecondary
                      fontFamily: root.fontFamily
                      fontSize: Style.font.iconLarge
                    }
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: "Stations"
                    color: root.listInk
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.title * 1.54
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Style.font.body
                    font.weight: Font.Bold
                  }
                }

                RowLayout {
                  visible: !root.winamp || root.tv
                  Layout.fillWidth: true
                  spacing: Style.space(6)

                  StationTile {
                    repairService: root.service
                    id: drawerSearch
                    objectName: "searchStationSidebarButton"
                    Layout.fillWidth: true
                    Layout.preferredHeight: Style.space(root.compactMac ? 35 : 43)
                    text: root.winamp ? "FIND" : sidebar.width < Style.space(244) ? "Search" : "Search stations"
                    focusable: true
                    KeyNavigation.tab: drawerAdd
                    Keys.onRightPressed: {
                      drawerAdd.forceActiveFocus()
                    }
                    Keys.onDownPressed: root.focusDrawerRows()
                    Accessible.name: "Search stations"
                    tooltipText: "Search stations · F or /"
                    iconText: root.winamp ? "" : "󰍉"
                    foreground: root.winamp ? root.skin[hot || activeFocus ? 12 : 14] : root.listMuted
                    accent: root.listSecondary
                    active: root.currentTab === "stations" && root.stationMode === "library"
                    bordered: true
                    Binding {
                      target: drawerSearch
                      property: "color"
                      when: root.winamp
                      value: root.skin[drawerSearch.hot || drawerSearch.activeFocus ? 11 : 13]
                    }
                    onClicked: root.focusSearch()
                  }

                  PlayerButton {
                    id: drawerAdd
                    objectName: "addStationSidebarButton"
                    Layout.preferredWidth: Math.min(Style.space(74), implicitWidth)
                    Layout.preferredHeight: Style.space(root.compactMac ? 35 : 43)
                    radius: root.winamp ? 0 : Style.space(9)
                    horizontalPadding: Style.space(7)
                    text: root.winamp ? "ADD" : "Add"
                    iconText: root.winamp ? "" : "󰐕"
                    fontSize: Style.font.body
                    fontFamily: root.displayFamily
                    foreground: root.winamp ? root.skin[hot || activeFocus ? 12 : 14] : root.listInk
                    accent: root.accent
                    bordered: true
                    Binding {
                      target: drawerAdd
                      property: "color"
                      when: root.winamp
                      value: root.skin[drawerAdd.hot || drawerAdd.activeFocus ? 11 : 13]
                    }
                    focusable: true
                    tooltipText: root.personalStations ? "Add personal music"
                      : root.radioAvailable ? "Add a Pandora or live radio station" : "Add station from Pandora"
                    Accessible.name: root.personalStations ? "Add music" : "Add station"
                    Keys.onLeftPressed: drawerSearch.forceActiveFocus()
                    Keys.onDownPressed: root.focusDrawerRows()
                    onClicked: root.focusAddStation()
                  }
                }

                DeckSurface {
                  visible: !root.winamp || root.pinnedStations.length > 0 || !!root.service?.pinsError
                  Layout.fillWidth: true
                  // Always leave room for a full row beneath the title.
                  Layout.minimumHeight: Style.space(root.compactMac ? 78 : 90)
                  Layout.preferredHeight: Style.space(43) + Math.min(pinnedFlick.rowsHeight,
                    root.compactMac ? Style.space(sidebar.height >= Style.space(390) ? 75 : 36)
                                    : Math.max(Style.space(47), sidebar.height * 0.22))
                  baseColor: root.winamp ? root.skin[9] : root.surface
                  color: "transparent"
                  borderSpec: emphasized ? Border.flat(Util.alpha(root.listAccent, 0.42), 1) : Border.none()
                  accent: root.listSecondary
                  themed: !root.winamp
                  secondaryAccent: root.detailAccent
                  materialOpacity: 0.44
                  emphasized: root.browseTarget === "nowplaying" && root.pinCursor >= 0

                  ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      text: root.winamp ? "PINNED" : "My list"
                      color: root.listSecondary
                      leftPadding: Style.space(5)
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.18
                      font.weight: Font.DemiBold
                    }

                    ListView {
                      id: pinnedFlick
                      objectName: "pinnedStationList"
                      Layout.fillWidth: true
                      Layout.fillHeight: true
                      readonly property real rowHeight: Style.space(root.winamp ? 32 : root.compactMac ? 35 : 47)
                      readonly property string pinsError: root.service ? root.service.pinsError : ""
                      readonly property bool showHint: count === 0 || pinsError !== ""
                      // The header wraps to the list width. Keep that text out
                      // of the enclosing layout's own size calculation.
                      readonly property real rowsHeight: (showHint ? Style.space(32) : 0)
                        + count * rowHeight + Math.max(0, count - 1) * spacing
                      model: sidebarSlot.openedOnce ? root.pinnedStations.length : 0
                      clip: true
                      spacing: Style.space(2)
                      keyNavigationEnabled: false
                      reuseItems: true
                      boundsBehavior: Flickable.StopAtBounds
                      ScrollBar.vertical: ScrollBar { id: pinnedScrollBar; policy: ScrollBar.AsNeeded; interactive: true }
                      header: showHint ? pinHint : null
                      Component {
                        id: pinHint
                        Text {
                          textFormat: Text.PlainText
                          width: pinnedFlick.width
                          leftPadding: Style.space(5)
                          text: pinnedFlick.pinsError || (Qt.platform.os === "osx"
                            ? "Pin with ⌘P or right-click" : "Pin with Ctrl+P or right-click")
                          color: pinnedFlick.pinsError ? Commons.Color.urgent : root.listMuted
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.body
                          wrapMode: Text.Wrap
                        }
                      }

                      delegate: StationTile {
                        required property int index
                        readonly property var pin: root.pinnedStations[index]
                        objectName: "drawerPin_" + index
                        desktopEditor: root.winamp && !root.tv && root.currentTab === "nowplaying"
                        onSelectRow: {
                          root.browseTarget = "nowplaying"
                          root.pinCursor = index
                          keyRoot.forceActiveFocus()
                        }
                        Accessible.description: desktopEditor ? "Click to select, double-click or press Enter to play. Right-click to unpin" : "Right-click to unpin"
                        playlistNumber: index + 1
                        width: pinnedFlick.width
                        centeredTitle: pin && pin.name ? pin.name : "Station"
                        stationRow: true
                        winampColors: root.winamp ? root.skin : null
                        pinnedInDrawer: true
                        height: pinnedFlick.rowHeight
                        stationKey: pin && pin.path || ""
                        broadcastBadge: Api.broadcastBadge(pin)
                        thumbnail: pin && pin.thumbnail || ""
                        cachedThumbnail: root.service && root.service.savedStationCover ? root.service.savedStationCover(thumbnail, true) : ""
                        playingStation: currentStation && !!(root.service && root.service.playing)
                        foreground: root.listInk
                        accent: root.listAccent
                        active: root.isPinnedCursor(index)
                        currentStation: !!(pin && root.service && pin.path === root.service.stationPath)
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

                DeckSurface {
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  Layout.minimumHeight: Style.space(root.compactMac ? 70 : 94)
                  baseColor: root.winamp ? root.skin[9] : root.surface
                  color: "transparent"
                  borderSpec: emphasized ? Border.flat(Util.alpha(root.listAccent, 0.42), 1) : Border.none()
                  accent: root.accent
                  themed: !root.winamp
                  secondaryAccent: root.detailAccent
                  materialOpacity: 0.44
                  emphasized: root.browseTarget === "stations"

                  ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    spacing: Style.space(5)

                    Text {
                      textFormat: Text.PlainText
                      text: root.winamp ? "STATIONS   /   " + root.unpinnedStations.length : "Your stations"
                      color: root.winamp ? root.listInk : root.accent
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
                        model: sidebarSlot.openedOnce ? root.unpinnedStations : []
                        ScrollBar.vertical: ScrollBar { id: stationScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                        delegate: StationTile {
                          required property int index
                          required property var modelData
                          objectName: "drawerStation_" + index
                          desktopEditor: root.winamp && !root.tv && root.currentTab === "nowplaying"
                          onSelectRow: {
                            root.browseTarget = "stations"
                            root.stationCursor = index
                            keyRoot.forceActiveFocus()
                          }
                          Accessible.description: desktopEditor ? "Click to select, double-click or press Enter to play. Right-click to pin" : "Right-click to pin"
                          playlistNumber: index + 1 + root.pinnedStations.length
                          width: stationFlick.width
                          centeredTitle: modelData.name || "Station"
                          stationRow: true
                          winampColors: root.winamp ? root.skin : null
                          height: Style.space(root.winamp ? 32 : root.compactMac ? 35 : 47)
                          stationKey: modelData.path || ""
                          broadcastBadge: Api.broadcastBadge(modelData)
                          thumbnail: modelData.thumbnail || ""
                          cachedThumbnail: root.service && root.service.savedStationCover ? root.service.savedStationCover(thumbnail, true) : ""
                          playingStation: currentStation && !!(root.service && root.service.playing)
                          foreground: root.listInk
                          accent: root.listAccent
                          active: root.isCursor(modelData.path)
                          currentStation: !!(root.service && modelData.path === root.service.stationPath)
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
                        color: root.listMuted
                        font.family: root.displayFamily
                        font.pixelSize: Style.font.bodySmall
                      }
                    }
                  }
                }

                RowLayout {
                  id: playlistTools
                  objectName: "playlistTools"
                  visible: root.winamp && !root.tv
                  Layout.fillWidth: true
                  Layout.minimumHeight: Style.space(34)
                  Layout.maximumHeight: Style.space(34)
                  Layout.preferredHeight: Style.space(34)
                  spacing: Style.space(4)
                  component Tool: Controls.Button {
                    id: tool
                    Layout.fillWidth: true
                    Layout.preferredWidth: Style.space(51)
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: Style.space(100)
                    Layout.preferredHeight: Style.space(34)
                    padding: 0
                    Keys.onUpPressed: root.focusDrawerRows()
                    background: Rectangle {
                      radius: 3
                      border.color: tool.activeFocus ? root.skin[4] : root.skin[14]
                      color: root.skin[tool.down || tool.hovered || tool.activeFocus ? 11 : 13]
                      Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 2
                        height: 1
                        color: "#66ffffff"
                      }
                    }
                    contentItem: Text {
                      textFormat: Text.PlainText
                      text: tool.text
                      color: root.skin[tool.down || tool.hovered || tool.activeFocus ? 12 : 14]
                      font.bold: true
                      font.pixelSize: Style.space(12)
                      fontSizeMode: Text.HorizontalFit
                      minimumPixelSize: 8
                      verticalAlignment: Text.AlignVCenter
                      horizontalAlignment: Text.AlignHCenter
                    }
                  }
                  Tool {
                    id: playlistAdd
                    objectName: "playlistAdd"
                    text: "ADD"
                    Accessible.name: root.personalStations ? "Add music" : "Add station"
                    KeyNavigation.right: playlistFind
                    onClicked: root.focusAddStation()
                  }
                  Tool {
                    id: playlistFind
                    objectName: "playlistFind"
                    text: "FIND"
                    Accessible.name: "Find station"
                    KeyNavigation.right: playlistPin
                    onClicked: root.focusSearch()
                  }
                  Tool {
                    id: playlistPin
                    objectName: "playlistPin"
                    enabled: !!root.service?.connected && !!root.service.stationPath
                    text: root.service?.isPinned(root.service.stationPath) ? "UNPIN" : "PIN"
                    Accessible.name: text === "PIN" ? "Pin current station" : "Unpin current station"
                    KeyNavigation.right: playlistSettings
                    onClicked: winampBar.pinStation()
                  }
                  Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }
                  Tool {
                    id: playlistSettings
                    objectName: "playlistSettings"
                    text: liveSkins.available ? "SKINS" : root.currentTab === "setup" ? "BACK" : "SETUP"
                    Accessible.name: liveSkins.available ? "Browse skins" : root.currentTab === "setup" ? "Back" : "Preferences"
                    onClicked: {
                      if (liveSkins.available) liveSkins.openBrowser()
                      else if (root.currentTab === "setup") root.leavePreferences()
                      else root.chooseTab("setup")
                    }
                  }
                }
                StationTile {
                  repairService: root.service
                  objectName: "sidebarPreferencesButton"
                  visible: (!root.winamp || root.tv) && !root.compactMac // Preferences stays in the top toolbar.
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(40)
                  text: root.updater && root.updater.updateAvailable ? "Preferences · Update available" : "Preferences"
                  iconText: root.updater && root.updater.updateAvailable ? "󰚰" : "󰒓"
                  foreground: root.listSecondary
                  accent: root.listSecondary
                  active: root.currentTab === "setup"
                  onClicked: root.currentTab === "setup" ? root.leavePreferences() : root.chooseTab("setup")
                }
              }
            }
          }

          Item {
            anchors.left: workspace.stackPlaylist ? parent.left : sidebarSlot.right
            anchors.right: parent.right
            height: workspace.stackPlaylist ? workspace.playerSpace
              : parent.height - (workspace.strip ? stripDock.height + Style.space(4) : 0)

            // Keep the frameless desktop window draggable from unused toolbar space.
            // This sits underneath the controls so buttons continue to receive clicks.
            MouseArea {
              objectName: "desktopToolbarDragArea"
              z: 0
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: pageHeader.height
              enabled: (window.cocoa === true || root.windowsWindowControls) && !root.fullscreen
              acceptedButtons: Qt.LeftButton
              onPressed: window.startSystemMove()
            }

            WinampBar {
              id: winampBar
              integrated: workspace.modernFace
              canStayAbove: root.winamp && !root.tv && window.canStayAbove === true
              onTop: canStayAbove && window.winampOnTop === true
              onToggleOnTop: if (canStayAbove) window.winampOnTop = !window.winampOnTop
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: pageHeader.height
              visible: root.winamp && root.currentTab === "nowplaying"
              desktop: true
              skin: root.skin
              service: root.service
              modes: visualizer.modeNames
              onChosen: slot => {
                root.selectVisualizer(visualizer.modeOrder[slot])
                root.winampEffect = visualizer.visualizing
              }
              eqAvailable: !!equalizer.processor
              playlistVisible: !root.sidebarCollapsed
              onPlaylistVisibleChanged: if (!playlistVisible) playlistShaded = false
              playlistOrder: root.playlistOrder
              rowSelected: root.browseTarget === "stations" ? !!root.unpinnedStations[root.stationCursor]
                : root.browseTarget === "nowplaying" && !!root.pinnedStations[root.pinCursor]
              onPlaySelection: if (rowSelected) root.activateCursorStation()
              onSortPlaylist: order => root.orderEditor(order)
              onPlaylistHelp: root.openShortcutHelp()
              fullScreen: root.fullscreen
              personal: root.personalStations
              onFindStation: root.focusSearch()
              onAddStation: root.focusAddStation()
              onMuteRequested: root.toggleMute()
              onPinStation: {
                if (root.service?.stationPath)
                  root.service.togglePin(root.stationWithId(root.service.stationPath,root.service.stationName))
              }
              onShadedChanged: {
                root.winampEffect = false
                if (shaded) eqOpen = false
              }
              onEqOpenChanged: if (eqOpen) root.winampEffect = false
              onLyricsRequested: root.toggleLyrics()
              onExpandRequested: root.toggleFullscreen()
              onStationsRequested: root.toggleSidebar()
              onSkinsRequested: Qt.callLater(function() { if (liveSkins.available) liveSkins.openBrowser() })
              onSettingsRequested: root.chooseTab("setup")
              onCloseRequested: root.requestClose()
            }
            RowLayout {
              id: pageHeader
              visible: !winampBar.visible
              z: visualizerPicker.popupOpen ? 30 : 1
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: workspace.modernFace ? 0 : Style.space(root.compactMac ? 38 : 44)
              spacing: Style.space(root.compactMac ? 5 : 8)

              TransportButton {
                winampColors: root.winamp ? root.skin : null
                id: sidebarToggle
                focusable: true
                visible: !root.launchStations && (!root.singlePaneMac || root.currentTab === "nowplaying")
                  && !(root.currentTab === "setup" && root.preferencesReturnTab === "stations")
                background: Util.alpha(root.controlSurface, 0.62)
                objectName: "stationSidebarToggle"
                Layout.preferredWidth: stationToggleContent.implicitWidth + Style.space(23)
                Layout.preferredHeight: Style.space(36)
                controlSize: Style.space(36)
                radius: Style.space(9)
                foreground: root.accentAlt
                accent: root.accentAlt
                bordered: true
                tooltipText: root.singlePaneMac ? "Open stations"
                  : root.sidebarCollapsed ? "Show stations · S" : "Hide stations · S"
                Accessible.name: "Stations"
                Accessible.checkable: !root.singlePaneMac
                Accessible.checked: !root.sidebarCollapsed
                onClicked: {
                  root.toggleSidebar()
                  focus = false
                }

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
                    border.color: root.winamp ? sidebarToggle.skinGlyph : root.accentAlt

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
                    color: root.winamp ? sidebarToggle.skinGlyph : root.foreground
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
                objectName: "playerBackButton"
                text: root.currentTab === "setup" && root.preferencesReturnTab === "stations" ? "Stations"
                  : root.hasTrack ? "Now playing" : "Stations"
                iconText: "󰁍"
                foreground: root.foreground
                accent: root.accentAlt
                bordered: true
                radius: Style.space(9)
                fontFamily: root.displayFamily
                fontSize: Style.font.body * 1.15
                color: Util.alpha(root.controlSurface, 0.78)
                onClicked: root.currentTab === "setup" ? root.leavePreferences() : root.closeSearch()
              }

              Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                textFormat: Text.PlainText
                text: root.compactMac && root.liveRadio && root.currentTab === "nowplaying" && root.effectsAvailable
                  ? "" : root.pageTitle()
                color: root.foreground
                font.family: root.displayFamily
                font.pixelSize: Style.font.title * 1.52
                font.weight: Font.DemiBold
                leftPadding: Style.space(4)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Style.font.body
              }

              ModePicker {
                id: visualizerPicker
                objectName: "visualizerPicker"
                visible: root.currentTab === "nowplaying" && root.effectsAvailable
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: headerActionsPill.implicitHeight
                modes: visualizer.modeNames
                current: visualizer.modeSlot
                effectName: visualizer.modeLabels[visualizer.displayMode] || ""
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
                visible: root.currentTab === "nowplaying" && (!root.liveRadio || !!root.service.lyricsKey)
                Layout.alignment: Qt.AlignVCenter
                readonly property string state: root.service ? root.service.lyricState : "none"
                readonly property bool lyricsBusy: root.lyricsOn && state === "loading"
                Accessible.role: Accessible.CheckBox
                Accessible.name: root.liveRadio ? "Radio lyrics, scroll manually" : "Synced lyrics"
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
                    visible: !root.compactMac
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
                      : root.liveRadio && s === "ready" ? "Scroll lyrics with Page Up or Page Down"
                      : s === "ready" ? "Hide lyrics (synced via lrclib.net)"
                      : s === "loading" ? "Searching lrclib.net for lyrics…"
                      : s === "unavailable" ? "Lyrics lookup failed (click to hide)"
                      : (root.service && root.service.title ? "No lyrics for this track" : "Hide lyrics")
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
                    winampColors: root.winamp ? root.skin : null
                    objectName: "headerPreferencesButton"
                    focusable: true
                    glyphText: root.updater && root.updater.updateAvailable ? "󰚰" : "󰒓"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.currentTab === "setup" ? root.accentAlt : root.foreground
                    accent: root.accentAlt
                    tooltipText: root.updater && root.updater.updateAvailable ? "Preferences · Update available" : "Pandora preferences"
                    onClicked: root.currentTab === "setup" ? root.leavePreferences() : root.chooseTab("setup")
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    glyphText: "󰋗"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "showShortcutsButton"
                    tooltipText: "Keyboard shortcuts · Ctrl+/"
                    onClicked: root.openShortcutHelp()
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    visible: root.windowsWindowControls
                    glyphText: "−"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "minimizeWindowButton"
                    tooltipText: "Minimize window"
                    onClicked: window.showMinimized()
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    id: maximizeWindowControl
                    visible: root.windowsWindowControls
                    enabled: !root.fullscreen
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "maximizeWindowButton"
                    tooltipText: root.windowMaximized ? "Restore window size" : "Maximize window"
                    onClicked: root.toggleWindowMaximized()

                    // The bundled subset font does not contain Windows caption glyphs.
                    Item {
                      anchors.centerIn: parent
                      width: Style.space(13)
                      height: width
                      readonly property real stroke: Math.max(1, Style.space(1))
                      readonly property real offset: root.windowMaximized ? Style.space(3) : 0
                      Rectangle {
                        visible: root.windowMaximized
                        x: parent.offset
                        width: parent.width - parent.offset
                        height: parent.stroke
                        color: maximizeWindowControl.foreground
                      }
                      Rectangle {
                        visible: root.windowMaximized
                        anchors.right: parent.right
                        width: parent.stroke
                        height: parent.height - parent.offset
                        color: maximizeWindowControl.foreground
                      }
                      Rectangle {
                        y: parent.offset
                        width: parent.width - parent.offset
                        height: parent.height - parent.offset
                        color: "transparent"
                        border.color: maximizeWindowControl.foreground
                        border.width: parent.stroke
                      }
                    }
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    readonly property bool fullscreen: root.fullscreen
                    glyphText: fullscreen ? "󰊔" : "󰊓"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "fullscreenButton"
                    tooltipText: fullscreen ? "Exit fullscreen" : "Fullscreen"
                    onClicked: root.toggleFullscreen()
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    glyphText: "󰖲"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: root.accentAlt
                    objectName: "showMiniButton"
                    enabled: !!(root.service && root.service.miniSurface(root.service.preferredScreenName))
                    tooltipText: enabled ? "Show mini player" : "Enable the mini player in the bar widget settings"
                    onClicked: if (root.service) root.service.enterMini(root.service.preferredScreenName)
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    glyphText: "󰅖"
                    controlSize: Style.space(workspace.roomy ? 40 : root.windowsWindowControls ? 33 : 36)
                    glyphSize: Style.font.icon * (workspace.roomy ? 1.45 : 1.13)
                    foreground: root.foreground
                    accent: Commons.Color.urgent
                    objectName: "closePlayerButton"
                    tooltipText: root.tv ? "Close Micro-Pandora" : "Close window without stopping playback"
                    onClicked: if (root.tv) root.stopAndClose(); else root.closeWindowOnly()
                  }
                }
              }
            }

            RowLayout {
              id: stationSearchRow
              visible: root.currentTab === "stations"
              readonly property bool macSearch: window.cocoa === true || root.compactMac
              anchors.horizontalCenter: parent.horizontalCenter
              width: macSearch ? Math.min(parent.width, Style.space(520), Math.max(Style.space(300), parent.width * 0.8)) : parent.width
              anchors.top: pageHeader.bottom
              anchors.topMargin: visible ? Style.space(8) : 0
              readonly property real fieldHeight: Style.space(macSearch ? (root.compactMac ? 32 : 36) : 50)
              height: visible ? fieldHeight : 0
              spacing: Style.space(8)

              TextField {
                id: stationSearch
                objectName: "stationSearchField"
                Layout.fillWidth: true
                Layout.preferredHeight: stationSearchRow.fieldHeight
                foreground: root.foreground
                accent: root.selectionAccent
                font.family: root.displayFamily
                font.pixelSize: stationSearchRow.macSearch ? Style.font.body * 1.10 : Style.font.title * 1.10
                rightPadding: clearSearchButton.visible ? clearSearchButton.width + Style.space(10) : horizontalPadding
                readonly property bool searchRadio: root.radioAvailable && root.stationMode === "library"
                placeholderText: searchRadio ? "Search stations or live radio" : "Filter your stations by any words…"
                Accessible.name: searchRadio ? "Search stations or live radio by name, call sign, frequency or city" : "Search stations"
                background: BorderSurface {
                  radius: Style.space(10)
                  color: Qt.tint(root.surface, Util.alpha(root.selectionAccent, 0.065))
                  borderSpec: Border.flat(Util.alpha(root.selectionAccent,
                    stationSearch.activeFocus ? 0.52 : 0.22), 1)
                }
                text: root.stationFilter
                onTextEdited: root.stationFilter = text

                TransportButton {
                  winampColors: root.winamp ? root.skin : null
                  id: clearSearchButton
                  objectName: "clearStationSearchButton"
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  visible: stationSearch.text.length > 0
                  controlSize: Style.space(stationSearchRow.macSearch && root.compactMac ? 30 : 34)
                  glyphSize: Style.font.body
                  glyphText: "󰅖"
                  foreground: root.muted
                  accent: root.accentAlt
                  tooltipText: "Clear search"
                  onClicked: {
                    root.stationFilter = ""
                    stationSearch.forceActiveFocus()
                  }
                }
              }

            }

            Item {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: stationSearchRow.visible ? stationSearchRow.bottom : pageHeader.bottom
              anchors.topMargin: workspace.modernFace ? 0 : Style.space(10)
              anchors.bottom: parent.bottom

              BorderSurface {
                id: stage
                readonly property real dockHeight: height - (lyricsStage.visible ? lyricsStage.height + Style.space(28) : 0)
                anchors.fill: parent
                visible: root.currentTab === "nowplaying"
                color: "transparent"
                radius: Style.space(18)
                borderSpec: root.winamp && !root.winampEffect ? Border.none() : Border.flat(Util.alpha(root.accentAlt,
                  root.sidebarCollapsed || root.browseTarget !== "player" ? 0.32 : 0.48), 1)

                StageAtmosphere {
                  orbitGlow: visualizer.orbitGlow
                  objectName: "stageAtmosphere"
                  visible: !root.winamp && root.effectsAvailable && !root.artworkStage && visualizer.displayMode !== 1
                  anchors.fill: parent
                  anchors.margins: Style.space(2)
                  baseColor: root.background
                  primary: root.visualizerSwatches[0].color
                  secondary: root.visualizerSwatches[Math.min(1, root.visualizerSwatches.length - 1)].color
                  bounceLight: root.visualizerSwatches[Math.min(2, root.visualizerSwatches.length - 1)].color
                  artworkVisible: windowBackdrop.silhouetteReady
                  stageHeight: visualizer.height
                  immersive: root.immersive
                  rimLight: root.visualizerSwatches[Math.min(5, root.visualizerSwatches.length - 1)].color
                  horizon: mode !== 2 ? 0.69 : root.immersive ? 0.56 : lyricsStage.visible
                    ? Math.max(.43, 1 - (lyricsStage.height + 16) / Math.max(1, height) - .11) : .85
                  centerX: visualizer.x + visualizer.targetCenterX - x
                  mode: visualizer.displayMode
                  swatches: root.visualizerSwatches
                  cornerRadius: Style.space(16)
                }

                Loader {
                  id: skinDesk
                  objectName: "winampPlayer"
                  active: root.winamp && !root.winampEffect && root.opened && stage.visible
                  visible: active
                  width: stage.width
                  height: Math.max(0, stage.dockHeight - (equalizer.visible ? equalizer.height : 0))
                  z: 2
                  sourceComponent: WinampFace {
                    id: livePlayer
                    previousAvailable: !!winampBar.previousPath
                    onPreviousRequested: winampBar.previousStation()
                    skinIndex: root.displayedSkin
                    eqAvailable: winampBar.eqAvailable
                    remaining: winampBar.remaining
                    scrollTitle: winampBar.scrollTitle
                    onDesktopCommand: (action, source) => winampBar.desktopAction(action, source)
                    onEqualizerRequested: winampBar.toggleEq()
                    zoom: winampBar.zoom
                    desktop: true
                    onMenuRequested: winampBar.showMenu()
                    onTransportMenuRequested: winampBar.showTransport()
                    onInfoRequested: winampBar.showInfo()
                    onMinimizeRequested: {
                      if (typeof window.showMinimized === "function") window.showMinimized()
                      else if (typeof root.shell.hideToTray === "function") root.shell.hideToTray()
                      else root.requestClose()
                    }
                    onCloseRequested: root.requestClose()
                    compact: winampBar.shaded
                    onShadeRequested: winampBar.shaded = !winampBar.shaded
                    player: root.service
                    skin: root.skin
                    meterMode: winampBar.meterMode
                    meterColor: winampBar.meterColor
                    thinBands: winampBar.thinBands
                    peaks: winampBar.showPeaks && !winampBar.meterMode ? visualizer.peakLevels : []
                    bands: visualizer.visualizing ? visualizer.displayLevels : []
                    onStationsRequested: root.toggleSidebar()
                    onSettingsRequested: root.chooseTab("setup")
                    onVisualizerRequested: winampBar.showEffects()
                    onExpandRequested: root.toggleFullscreen()
                  }
                }
                WinampEqualizer {
                  id: equalizer
                  processor: typeof AppPlatform !== "undefined" ? AppPlatform.desktopEqualizer : null
                  skin: root.skin
                  visible: skinDesk.active && winampBar.eqOpen
                  anchors.horizontalCenter: parent.horizontalCenter
                  height: Math.min(260, stage.width*.45, Math.max(0, stage.dockHeight*.44))
                  width: Math.min(stage.width, Math.max(Math.min(400,stage.width),skinDesk.item?.drawnWidth || 0))
                  y: (skinDesk.height + (skinDesk.item?.drawnHeight || 0))/2
                  z: 3
                  onDismiss: winampBar.eqOpen = false
                  onOptions: winampBar.showMenu()
                  onThemes: root.chooseTab("setup")
                }
                Flickable {
                  id: heroStage
                  visible: !root.immersive && !root.winamp
                  // Orbit reserves the upper rim separately. Keep a centered
                  // sleeve while the vertical layout still has room for it.
                  readonly property bool compact: height < Style.space(root.effectsAvailable && visualizer.displayMode === 2 ? 316 : 360)
                  readonly property bool tight: height < Style.space(183)
                  readonly property bool shortWindow: parent.height < Style.space(330)
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  anchors.margins: Style.space(shortWindow ? 16 : 28)
                  anchors.topMargin: Style.space(shortWindow ? 12 : 28)
                  anchors.bottomMargin: (root.showEffects
                      ? visualizer.reservedHeight + (visualizer.displayMode === 2
                        ? Math.ceil(visualizer.centerHeight * .10) + Style.space(5) : 0)
                      : Style.space(6))
                    + (lyricsStage.visible ? lyricsStage.height + Style.space(18)
                        : radioLyrics.active ? radioLyrics.height + Style.space(14) : Style.space(8))
                  contentWidth: width
                  contentHeight: Math.max(height, nowPlayingHero.implicitHeight)
                  flickableDirection: Flickable.VerticalFlick
                  boundsBehavior: Flickable.StopAtBounds
                  interactive: contentHeight > height
                  clip: interactive
                  z: 1

                  Canvas {
                    readonly property bool fullArt: root.artworkStage
                    x: nowPlayingHero.x + nowPlayingMeta.x - (width - nowPlayingMeta.width) / 2
                    y: nowPlayingHero.y + nowPlayingMeta.y - (height - nowPlayingMeta.height) / 2
                    width: nowPlayingMeta.width * (fullArt ? 1.55 : 1.33)
                    height: nowPlayingMeta.height * (fullArt ? 2.10 : 1.40)
                    onFullArtChanged: requestPaint()
                    visible: windowBackdrop.silhouetteReady && visualizer.displayMode !== 2
                    z: -1
                    readonly property color tone: root.controlSurface
                    onToneChanged: requestPaint()
                    onPaint: {
                      if (width <= 0 || height <= 0) return
                      const ctx = getContext("2d")
                      ctx.reset()
                      ctx.scale(width, height)
                      // A broad, soft-edged scrim protects even the first letter
                      // of left-aligned text over white album lettering.
                      if (fullArt) {
                        const band = ctx.createLinearGradient(0, 0, 0, 1)
                        band.addColorStop(0, Util.alpha(tone, 0))
                        band.addColorStop(.25, Util.alpha(tone, .72))
                        band.addColorStop(.75, Util.alpha(tone, .72))
                        band.addColorStop(1, Util.alpha(tone, 0))
                        ctx.fillStyle = band
                        ctx.fillRect(0, 0, 1, 1)
                        ctx.globalCompositeOperation = "destination-in"
                        const edges = ctx.createLinearGradient(0, 0, 1, 0)
                        edges.addColorStop(0, "transparent")
                        edges.addColorStop(.17, "black")
                        edges.addColorStop(.83, "black")
                        edges.addColorStop(1, "transparent")
                        ctx.fillStyle = edges
                        ctx.fillRect(0, 0, 1, 1)
                        ctx.globalCompositeOperation = "source-over"
                        return
                      }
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
                    readonly property real screenCenterX: !root.showEffects && !lyricsStage.visible
                      ? heroStage.width / 2 : workspace.width / 2 - sidebarSlot.width - heroStage.x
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
                    columnSpacing: Style.space(heroStage.shortWindow ? 18 : 30)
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
                      radius: Style.space(18)
                      color: Qt.darker(root.background, 1.32)
                      foreground: root.foreground
                      accent: root.accent
                      accentAlt: lyricsStage.darkSky ? Qt.tint(root.artAccent, "#a366edf9") : root.artAccent
                      tinted: true
                      // Software rendering rounds the logo by painting the surround
                      // over its corners. A glow beneath that mask exposes its edges.
                      glow: heroArt.hasArtwork && (!root.liveRadio || GraphicsInfo.api !== GraphicsInfo.Software)
                      lightLevel: visualizer.stageEnergy

                      CoverTransition {
                        id: heroArt
                        stationLogo: root.liveRadio
                        surround: root.background
                        cornerRadius: Style.space(16)
                        objectName: "nowPlayingCover"
                        anchors.fill: parent
                        anchors.margins: Style.space(1)
                        requestedSource: root.opened && root.service ? root.service.artUrl : ""
                        decodeSize: 1080
                        onSourceFailed: source => {
                          if (root.liveRadio && source === requestedSource) root.service.rejectRadioLogo(source)
                        }
                      }

                      Loader {
                        anchors.fill: parent
                        anchors.margins: Style.space(1)
                        active: visible && root.liveRadio && !heroArt.hasArtwork
                        sourceComponent: RadioCover {
                          objectName: "heroArtRadioCover"
                          badge: root.service ? root.service.radioBadge || "" : ""
                          stationKey: root.service ? root.service.stationPath : ""
                          cornerRadius: Style.space(16)
                          baseColor: root.background
                          foreground: root.foreground
                          accent: root.accent
                        }
                      }
                      FallbackCover {
                        anchors.fill: parent
                        anchors.margins: Style.space(1)
                        visible: !root.liveRadio && !heroArt.hasArtwork
                        baseColor: root.background
                        accent: root.accent
                        accentAlt: root.accentAlt
                      }
                    }

                    Column {
                      id: nowPlayingMeta
                      objectName: "nowPlayingMetadata"
                      Layout.preferredWidth: heroStage.compact
                        ? nowPlayingHero.width - nowPlayingHero.coverSize - nowPlayingHero.columnSpacing
                        : nowPlayingHero.width
                      Layout.alignment: heroStage.compact ? Qt.AlignLeft | Qt.AlignVCenter : Qt.AlignHCenter
                      spacing: Style.space(heroStage.tight ? 2 : 4)

                      TrackFade {
                        trackKey: heroTitle.text + "\n" + (root.service ? root.service.artist : "")
                        target: nowPlayingMeta
                        shown: root.playerPresented
                      }

                      Text {
                        id: heroTitle
                        objectName: "nowPlayingTitle"
                        width: parent.width
                        textFormat: Text.PlainText
                        text: root.service && root.service.title
                          ? root.service.title : root.idleTitle
                        onTextChanged: heroStage.contentY = 0
                        color: root.foreground
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: heroStage.tight || (root.liveRadio && text.length > 42 && heroStage.height < Style.space(480))
                          ? Math.round(Style.font.title * 1.52)
                          : Math.round(Math.min(Style.font.displayLarge * 2.52,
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

                      Text {
                        objectName: "radioNowPlaying"
                        width: parent.width
                        visible: text.length > 0
                        textFormat: Text.PlainText
                        text: root.liveRadio ? root.service.radioSong || "" : ""
                        color: root.foreground
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Style.font.title * (heroStage.tight ? 1.08 : heroStage.compact ? 1.24 : 1.6))
                        font.weight: Font.Medium
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        wrapMode: Text.Wrap
                        onTextChanged: heroStage.contentY = 0
                      }

                      Text {
                        width: parent.width
                        visible: root.service && Api.metadataIsDistinct(root.service.artist,
                          [root.service.title])
                        textFormat: Text.PlainText
                        text: root.service ? root.service.artist : ""
                        color: root.foreground
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Style.font.title * (root.liveRadio
                          ? (heroStage.tight ? 0.99 : heroStage.compact ? 1.16 : 1.34) : heroStage.tight ? 1.22 : 1.88))
                        font.weight: Font.Medium
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        wrapMode: Text.Wrap
                      }

                      Text {
                        width: parent.width
                        visible: root.service && Api.metadataIsDistinct(root.service.album,
                          [root.service.title, root.service.artist])
                        textFormat: Text.PlainText
                        text: root.service ? root.service.album : ""
                        color: Qt.tint(root.foreground, Util.alpha(root.accentAlt, 0.26))
                        style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                        styleColor: "#cc000000"
                        font.family: root.displayFamily
                        font.pixelSize: Math.round(Style.font.title * (heroStage.tight ? 1.02 : 1.46))
                        horizontalAlignment: heroStage.compact ? Text.AlignLeft : Text.AlignHCenter
                        wrapMode: Text.Wrap
                      }

                      Item {
                        id: badgeSlot
                        width: parent.width
                        height: stationBadge.height
                        visible: !root.compactLive && (root.liveRadio || root.service
                          && Api.metadataIsDistinct(root.service.stationName,
                            [root.service.title, root.service.artist, root.service.album]))

                        BorderSurface {
                          id: stationBadge
                          // At compact widths the status and pin replace the duplicate
                          // sleeve and station name to the left of the centered Play.
                          parent: root.compactLive ? liveStatusSlot : badgeSlot
                          y: (parent.height - height) / 2
                          x: root.compactLive ? 0 : heroStage.compact
                            ? (LayoutMirroring.enabled ? nowPlayingMeta.width - width : 0)
                            : (nowPlayingMeta.width - width) / 2
                          width: Math.min(parent.width, stationBadgeContent.implicitWidth + Style.space(18))
                          height: Style.space(root.liveRadio ? 44 : heroStage.tight ? 30 : 36)
                          radius: height / 2
                          color: Qt.tint(Util.alpha(root.controlSurface, lyricsStage.darkSky ? 0.50 : 0.72), Util.alpha(root.accentAlt, 0.16))
                          borderSpec: Border.flat(Util.alpha(root.accentAlt, lyricsStage.darkSky ? 0.48 : 0.28), 1)

                          Row {
                            id: stationBadgeContent
                            anchors.centerIn: parent
                            spacing: Style.space(6)

                            Rectangle {
                              visible: root.liveRadio
                              anchors.verticalCenter: parent.verticalCenter
                              width: Style.space(8)
                              height: width
                              radius: width / 2
                              color: root.service && root.service.playing ? Commons.Color.urgent : root.muted
                            }
                            PlaybackIndicator {
                              visible: !root.liveRadio
                              width: Style.space(15)
                              height: Style.space(14)
                              anchors.verticalCenter: parent.verticalCenter
                              playing: !!(root.service && root.service.playing)
                              active: root.presented && visible
                              tone: root.accentAlt
                            }

                            FullLabel {
                              readonly property real availableWidth: Math.max(1, stationBadge.parent.width
                                - pinCurrent.width - Style.space(44))
                              width: Math.min(implicitWidth, availableWidth)
                              textFormat: Text.PlainText
                              objectName: "playerStationCaption"
                              text: root.liveRadio ? root.service.radioCaption : root.service ? root.service.stationName : ""
                              color: root.foreground
                              style: windowBackdrop.silhouetteReady ? Text.Raised : Text.Normal
                              styleColor: "#cc000000"
                              font.family: root.displayFamily
                              font.pixelSize: Style.font.title * 1.02
                              font.weight: Font.DemiBold
                              anchors.verticalCenter: parent.verticalCenter
                            }

                            TransportButton {
                              winampColors: root.winamp ? root.skin : null
                              id: pinCurrent
                              objectName: "playerPinButton"
                              focusable: true
                              Accessible.checkable: true
                              Accessible.checked: !!root.service && root.service.isPinned(root.service.stationPath)
                              Accessible.name: tooltipText + (root.service ? ", " + root.service.stationName : "")
                              controlSize: Style.space(root.liveRadio ? 40 : heroStage.tight ? 28 : 34)
                              glyphSize: Style.space(root.liveRadio ? 21 : 17)
                              anchors.verticalCenter: parent.verticalCenter
                              glyphText: root.service && root.service.isPinned(root.service.stationPath)
                                ? "󰐃" : "󰤱"
                              foreground: root.accentAlt
                              accent: root.accentAlt
                              tooltipText: root.service && root.service.isPinned(root.service.stationPath)
                                ? "Unpin from My list" : "Pin to My list"
                              onClicked: {
                                if (root.service) root.service.togglePin(root.stationWithId(root.service.stationPath, root.service.stationName))
                                focus = false
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }

                LyricsStage {
                  id: lyricsStage
                  // The water and the perspective grid continue behind the
                  // opaque lyric plate, even during an instrumental break.
                  z: visualizer.underLyrics ? 1 : 0
                  darkSky: root.effectsAvailable && visualizer.displayMode === 2 && root.background.hslLightness < 0.55
                  background: root.controlSurface
                  objectName: "playerLyrics"
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.leftMargin: Style.space(15)
                  anchors.rightMargin: Style.space(15)
                  anchors.bottomMargin: Style.space(darkSky && stage.height > Style.space(480) ? 16 : 10)
                  // The lyric row shares the content area's width (which
                  // shrinks and shifts with the station sidebar), while the
                  // transport group is centered over the full player footer.
                  targetCenterX: {
                    var geometryRevision = root.width + stage.width
                      + lyricsStage.x + sidebarSlot.width
                    if (root.winamp || !playerPlayButton || geometryRevision < 0) return lyricsStage.width / 2
                    return playerPlayButton.mapToItem(lyricsStage,
                      playerPlayButton.width / 2, playerPlayButton.height / 2).x
                  }
                  visible: !root.liveRadio && root.lyricsOn && !!(root.service && root.service.lyricState === "ready")
                  active: root.playerPresented && visible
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

                // Broadcast metadata identifies a recording but carries no
                // playhead. Keep its lyrics independent of timed highlighting.
                Loader {
                  id: radioLyrics
                  active: root.playerPresented && root.liveRadio && root.lyricsOn
                    && root.service.lyricState === "ready"
                  anchors.horizontalCenter: parent.horizontalCenter
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: Style.space(9)
                  width: Math.min(parent.width - Style.space(24), Style.space(760))
                  height: active ? Math.min(Style.space(216), Math.max(Style.space(70), parent.height * 0.27)) : 0
                  z: 2
                  sourceComponent: Rectangle {
                    objectName: "radioLyrics"
                    color: Util.alpha(root.controlSurface, 0.88)
                    border.color: Util.alpha(root.accentAlt, 0.35)
                    radius: Style.space(12)
                    function scrollPage(direction) {
                      const amount = Math.max(1, radioLines.height - Style.space(20))
                      const limit = radioLines.originY + radioLines.contentHeight - radioLines.height
                      radioLines.contentY = Math.max(radioLines.originY, Math.min(limit, radioLines.contentY + amount * direction))
                    }
                    ListView {
                      id: radioLines
                      objectName: "radioLyricLines"
                      cacheBuffer: 0
                      anchors.fill: parent
                      anchors.margins: Style.space(7)
                      clip: true
                      spacing: Style.space(5)
                      boundsBehavior: Flickable.StopAtBounds
                      Accessible.name: "Radio lyrics. Scroll with Page Up and Page Down."
                      model: radioLyrics.active ? root.service.lyricLines : []
                      onModelChanged: positionViewAtBeginning()
                      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                      delegate: Text {
                        required property var modelData
                        x: Style.space(12)
                        width: radioLines.width - Style.space(24)
                        text: modelData.text
                        textFormat: Text.PlainText
                        font.family: root.displayFamily
                        font.pixelSize: Style.font.title * (root.compactMac ? 1.08 : 1.3)
                        color: root.foreground
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                      }
                    }
                  }
                }

                Visualizer {
                  id: visualizer
                  diagnostics: root.service?.listening ?? null
                  favoriteEffects: root.service?.listening?.preferences.favoriteEffects || ""
                  intensity: root.service?.listening?.preferences.visualIntensity || 1
                  visualizerMotion: root.service?.motionChoice || "full"
                  orbitSwatches: root.service?.artPalette?.swatches || []
                  objectName: "playerVisualizer"
                  meterOnly: root.winamp && !root.winampEffect
                  visible: !meterOnly && root.effectsAvailable
                  onVisualizingChanged: if (!visualizing) root.winampEffect = false
                  streamName: root.service ? root.service.nativeAudioStream : ""
                  anchors.left: parent.left
                  anchors.leftMargin: root.winamp ? Style.space(12) : immersive ? 0 : Style.space(15)
                  anchors.rightMargin: root.winamp ? Style.space(12) : immersive ? 0 : Style.space(15)
                  anchors.topMargin: root.winamp ? Style.space(12) : immersive ? 0 : Style.space(15)
                  clip: root.winamp
                  anchors.right: parent.right
                  anchors.top: parent.top
                  readonly property bool underLyrics: immersive && (displayMode === 0 || displayMode === 1
                    || displayMode === 5 || displayMode === 7)
                  anchors.bottom: root.winamp ? parent.bottom : radioLyrics.active ? radioLyrics.top
                    : lyricsStage.visible && !underLyrics ? lyricsStage.top : parent.bottom
                  immersive: root.winamp || root.immersive
                  anchors.margins: immersive ? 0 : Style.space(15)
                  anchors.bottomMargin: root.winamp ? stage.height-stage.dockHeight + Style.space(12) : immersive ? 0 : Style.space(6)
                  lyricsBelow: lyricsStage.visible || radioLyrics.active
                  targetCenterX: {
                    if (immersive) return width / 2
                    var geometryRevision = root.width + stage.width + sidebarSlot.width
                    if (root.winamp || !playerPlayButton || geometryRevision < 0) return width / 2
                    return Math.round(playerPlayButton.mapToItem(visualizer,
                      playerPlayButton.width / 2, playerPlayButton.height / 2).x)
                  }
                  centerHeight: immersive ? height : Math.round(parent.height * (lyricsBelow ? 0.19 : 0.25))
                  Behavior on centerHeight { NumberAnimation { duration: Style.duration(300); easing.type: Easing.InOutQuad } }
                  protectedCenterX: Math.max(Style.space(80), Math.min(width - Style.space(80),
                    heroStage.x + nowPlayingHero.x + nowPlayingHero.width / 2 - x))
                  protectedWidth: immersive ? 0 : heroStage.compact ? nowPlayingHero.width + Style.space(28)
                    : Math.max(nowPlayingHero.coverSize + Style.space(56),
                        Math.min(nowPlayingMeta.width, heroTitle.implicitWidth + Style.space(64)))
                  playing: !!(root.service && root.service.playing)
                  active: root.effectsAvailable && root.playerPresented && !listeningTools.visible
                    && (!meterOnly || winampBar.meterMode !== 2)
                  lyricWordIndex: lyricsStage.visible && lyricsStage.playing ? lyricsStage.current : -1
                  lyricSinging: lyricsStage.visible && lyricsStage.singingNow
                  backdropColor: windowBackdrop.silhouetteReady && !root.useOmarchyTheme
                    ? Qt.tint(root.visualizerSwatches[0].color, Qt.rgba(0, 0, 0, 0.40)) : root.background
                  swatches: root.visualizerSwatches
                  dimColor: root.muted
                  TapHandler {
                    enabled: root.showEffects && !!(root.service && root.service.title)
                    onTapped: point => {
                      if (root.winamp) root.winampEffect = false
                      else if (visualizer.immersive || point.position.y >= visualizer.height - visualizer.reservedHeight)
                        root.toggleFullscreen()
                    }
                  }
                }
              }

              DeckSurface {
                id: stationsDeck
                objectName: "stationsDeck"
                anchors.fill: parent
                visible: root.currentTab === "stations"
                baseColor: Qt.tint(root.surface, Util.alpha(root.listAccent, 0.08))
                accent: root.listSecondary
                secondaryAccent: root.detailAccent
                themed: !root.winamp
                litEdge: true
                radius: root.winamp ? 0 : Style.space(16)

                readonly property bool shortDeck: height < Style.space(340)
                readonly property bool narrowDeck: width < Style.space(590)
                Image {
                anchors.fill: parent
                visible: root.winamp
                source: visible && root.skin[7] ? Qt.resolvedUrl("winamp/" + root.skin[7]) : ""
                Rectangle {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  color: root.skin[9]
                }
              }

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(stationsDeck.shortDeck ? 7 : 13)
                  spacing: Style.space(stationsDeck.shortDeck ? 4 : 8)

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(8)

                    // Library actions
                    BorderSurface {
                      Layout.preferredWidth: stationsModeRow.implicitWidth + Style.space(8)
                      Layout.preferredHeight: Style.space(44)
                      color: "transparent"
                      borderSpec: Border.none()

                      Row {
                        id: stationsModeRow
                        anchors.centerIn: parent
                        spacing: Style.space(4)

                        PlayerButton {
                          objectName: "resetLibrary"
                          text: root.filteringLibrary ? (stationsDeck.narrowDeck ? "Reset" : "Clear filters")
                            : stationsDeck.narrowDeck ? "Library" : "All stations"
                          Accessible.name: root.filteringLibrary ? "Clear search and show all stations" : "All stations"
                          Accessible.checkable: true
                          Accessible.checked: active
                          iconSize: Style.space(16)
                          iconText: "󰐹"
                          active: root.stationMode === "library" && !root.filteringLibrary
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: active ? root.listInk : root.listMuted
                          accent: root.listSecondary
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active ? Util.alpha(root.listSecondary, 0.22)
                            : (hot ? Util.alpha(root.listSecondary, 0.10) : "transparent")
                          borderSpec: active ? Border.flat(Util.alpha(root.listSecondary, 0.38), 1) : Border.none()
                          onClicked: {
                            root.stationFilter = ""
                            root.libraryFilter = "All"
                            root.focusSearch()
                          }
                        }

                        PlayerButton {
                          objectName: "addStationTabButton"
                          iconSize: Style.space(16)
                          Accessible.description: root.personalStations ? "Choose files, folders or playlists" : "Open station search and Pandora options"
                          text: root.personalStations ? "Add music" : "Add station"
                          iconText: "󰐕"
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: active ? root.listInk : root.listMuted
                          accent: root.accent
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active ? Util.alpha(root.accent, 0.24)
                            : (hot ? Util.alpha(root.accent, 0.11) : "transparent")
                          borderSpec: active ? Border.flat(Util.alpha(root.accent, 0.42), 1) : Border.none()
                          onClicked: root.focusAddStation()
                        }

                        PlayerButton {
                          objectName: "manageStations"
                          Accessible.name: active ? "Finish managing stations" : "Manage stations"
                          Accessible.description: active ? "Return to the library" : "Select stations to organize your library"
                          text: active ? "Done" : "Manage"
                          active: root.stationMode === "manage"
                          height: Style.space(36)
                          radius: Style.space(7)
                          horizontalPadding: Style.space(10)
                          verticalPadding: 0
                          foreground: root.listInk
                          accent: root.listSecondary
                          fontFamily: root.displayFamily
                          fontSize: Style.font.title
                          color: active || hot ? Util.alpha(root.listSecondary, 0.22) : "transparent"
                          onClicked: {
                            if (active) root.focusSearch()
                            else {
                              root.libraryFilter = "All"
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
                      objectName: "stationSearchHint"
                      readonly property bool compact: width < Style.space(240)
                      text: root.radioFailed ? "" : root.waitingForRadio
                        ? (compact ? "Searching…" : root.radioResults.length ? "Loading more stations…" : "Searching live radio…")
                        : root.radioResults.length ? (compact ? "Pin to save and keep listening" : "Pin a station to save it without changing playback.")
                        : root.stationFilter.trim() ? "Filtered library" : ""
                      color: root.listMuted
                      font.family: root.displayFamily
                      font.pixelSize: root.radioResults.length || root.waitingForRadio
                        ? Style.font.body * 1.08 : Style.font.title * 1.14
                      wrapMode: Text.Wrap
                    }

                    PlayerButton {
                      objectName: "retryStationSearch"
                      visible: root.radioFailed
                      text: "Retry search"
                      foreground: root.listInk
                      accent: root.accent
                      bordered: true
                      focusable: true
                      onClicked: {
                        stationSearch.forceActiveFocus()
                        root.retryRadioSearch()
                      }
                    }

                    Text {
                      visible: root.connected && root.stationMode === "library"
                      textFormat: Text.PlainText
                      text: Commons.I18n.formatNumber(root.filteredStations.length) + (root.hasMoreRadio ? "+" : "")
                      color: root.listSecondary
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                    }
                  }

                  Text {
                    objectName: "offlineStations"
                    textFormat: Text.PlainText
                    visible: typeof AppPlatform !== "undefined" && AppPlatform.routeOffline === true
                      && !root.personalStations && root.stationMode === "library"
                    Layout.fillWidth: true
                    text: "Offline · Saved stations are still available to browse."
                    color: root.listInk
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    wrapMode: Text.Wrap
                  }

                  Row {
                    objectName: "stationQuickFilters"
                    visible: root.radioAvailable && root.stationMode === "library"
                    Layout.alignment: Qt.AlignLeft
                    spacing: Style.space(stationsDeck.narrowDeck ? 3 : 5)
                    Repeater {
                      model: parent.visible ? root.libraryFilters : []
                      PlayerButton {
                        required property string modelData
                        required property int index
                        objectName: "stationFilter" + modelData
                        text: modelData
                        tooltipText: modelData + " · Alt+" + (index + 1)
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData + " stations"
                        Accessible.description: "Filter library, Alt+" + (index + 1)
                        Accessible.checkable: true
                        Accessible.checked: active
                        height: Style.space(stationsDeck.shortDeck ? 30 : 34)
                        horizontalPadding: Style.space(stationsDeck.narrowDeck ? 8 : 13)
                        verticalPadding: 0
                        radius: height / 2
                        fontFamily: root.displayFamily
                        fontSize: Style.font.body * 1.1
                        active: root.libraryFilter === modelData
                        focusable: true
                        foreground: root.listInk
                        accent: root.listAccent
                        color: Util.alpha(root.listAccent, active ? 0.21 : hot ? 0.12 : 0.04)
                        borderSpec: Border.flat(Util.alpha(root.listAccent, active || activeFocus ? 0.85 : 0.24), 1)
                        onClicked: root.chooseFilter(modelData)
                      }
                    }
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
                      compactCards: root.macStationCards && root.compactMac
                      onContentYChanged: root.checkRadioScroll(launchGrid)
                      visible: root.stationGridLayout
                      anchors.fill: searchFlick
                    }

                    StationList {
                      id: searchFlick
                      visible: !root.stationGridLayout
                      service: root.service
                      reorderable: !!root.service && typeof root.service.setStationOrder === "function"
                        && !root.filteringLibrary && !root.service.creatingStation
                      onContentYChanged: root.checkRadioScroll(searchFlick)
                      cacheBuffer: root.prefetchLibrary ? Math.ceil(height / 2) : 0
                      onReordered: index => root.stationCursor = index
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      anchors.bottom: libraryPrompt.visible ? libraryPrompt.top : parent.bottom
                      anchors.bottomMargin: libraryPrompt.visible ? Style.space(8) : 0
                      clip: true
                      reuseItems: true
                      spacing: Style.space(4)
                      property bool openedOnce: false
                      Component.onCompleted: if (visible) openedOnce = true
                      onVisibleChanged: if (visible) openedOnce = true
                      rows: openedOnce ? root.filteredStations : []
                      boundsBehavior: Flickable.StopAtBounds
                      ScrollBar.vertical: ScrollBar { id: searchScrollBar; policy: ScrollBar.AsNeeded; interactive: true }

                      delegate: Item {
                        id: searchResult
                        ListView.onPooled: visible = false
                        ListView.onReused: visible = true
                        required property int index
                        required property var station
                        width: searchFlick.width - (searchScrollBar.visible ? searchScrollBar.width + Style.space(4) : 0)
                        height: Style.space(root.compactMac ? 45 : 55)
                        readonly property bool currentStation: !!(root.service && station.path === root.service.stationPath)
                        readonly property bool selected: index === root.stationCursor

                        Rectangle {
                          anchors.fill: parent
                          visible: searchResult.currentStation || searchResult.selected
                          radius: Style.space(9)
                          gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Util.alpha(root.listAccent, searchResult.currentStation ? 0.37 : 0.22) }
                            GradientStop { position: 0.43; color: Util.alpha(root.listSecondary, searchResult.currentStation ? 0.28 : 0.13) }
                            GradientStop { position: 1; color: Util.alpha(root.accent, searchResult.currentStation ? 0.14 : 0.08) }
                          }
                          border.width: 1
                          border.color: Util.alpha(root.listAccent, searchResult.currentStation ? 0.58 : 0.34)
                        }

                        Rectangle {
                          anchors.left: parent.left
                          anchors.right: parent.right
                          anchors.bottom: parent.bottom
                          height: 1
                          color: Util.alpha(root.listInk, 0.09)
                          visible: !searchResult.currentStation && !searchResult.selected
                        }

                        RowLayout {
                          anchors.fill: parent
                          anchors.rightMargin: Style.space(5)
                          spacing: Style.space(6)
                          StationHandle {
                            visible: !root.desktopStationControls && searchFlick.reorderable && searchFlick.count > 1
                            view: searchFlick
                            rowIndex: searchResult.index
                            tone: root.listMuted
                          }
                          Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: searchResult.height
                            StationTile {
                              repairService: root.service
                              anchors.fill: parent
                              objectName: "stationResult_" + searchResult.index
                              playlistNumber: searchResult.index + 1
                              rowTitle: searchResult.station.name || "Station"
                              rowDetail: Api.stationDetail(searchResult.station, root.filteringLibrary && root.radioAvailable)
                              broadcastBadge: searchResult.station.badge || ""
                              stationRow: true
                              winampColors: root.winamp ? root.skin : null
                              stationKey: searchResult.station.path || ""
                              thumbnail: searchResult.station.thumbnail || ""
                              cachedThumbnail: searchResult.station.cachedThumbnail
                                || (root.service && root.service.savedStationCover ? root.service.savedStationCover(thumbnail, true) : "")
                              foreground: root.listInk
                              accent: root.listAccent
                              active: searchResult.selected
                              background: "transparent"
                              borderSpec: Border.none()
                              currentStation: searchResult.currentStation
                              playingStation: currentStation && !!(root.service && root.service.playing)
                              Accessible.ignored: root.desktopStationControls
                              onClicked: if (!root.desktopStationControls) root.playStation(searchResult.station.path)
                            }
                            MouseArea {
                              id: rowBody
                              objectName: "stationRowBody_" + searchResult.index
                              anchors.fill: parent
                              visible: root.desktopStationControls
                              preventStealing: searchFlick.reorderable
                              cursorShape: held && pressed ? Qt.ClosedHandCursor
                                : searchFlick.reorderable ? Qt.OpenHandCursor : Qt.ArrowCursor
                              property point pressPoint
                              property bool held: false
                              onPressed: mouse => {
                                held = false
                                pressPoint = mapToItem(null, mouse.x, mouse.y)
                              }
                              onPositionChanged: mouse => {
                                if (!pressed || !searchFlick.reorderable) return
                                const point = mapToItem(null, mouse.x, mouse.y)
                                const dy = point.y - pressPoint.y
                                if (!held && Math.abs(dy) >= rowBody.drag.threshold) {
                                  searchFlick.startMove(searchResult.index, searchResult.height)
                                  held = searchFlick.movingIndex >= 0
                                }
                                if (held) searchFlick.moveTo(dy)
                              }
                              onReleased: if (held) searchFlick.finishMove()
                              onCanceled: {
                                if (held) searchFlick.reload()
                                held = false
                              }
                              onClicked: if (!held) root.selectResult(searchResult.index)
                            }
                          }
                          TransportButton {
                            winampColors: root.winamp ? root.skin : null
                            objectName: "stationPlay_" + searchResult.index
                            visible: root.desktopStationControls
                            Layout.alignment: Qt.AlignVCenter
                            controlSize: Style.space(38)
                            glyphText: "󰐊"
                            focusable: true
                            foreground: root.listInk
                            accent: root.listAccent
                            tooltipText: "Play " + (searchResult.station.name || "station")
                              + (searchResult.station.live ? " · " + searchResult.station.location : "")
                            onClicked: root.playStation(searchResult.station.path)
                          }

                          TransportButton {
                            winampColors: root.winamp ? root.skin : null
                            Layout.alignment: Qt.AlignVCenter
                            controlSize: Style.space(40)
                            glyphSize: Style.font.icon * 1.35
                            objectName: "stationPin_" + searchResult.index
                            glyphText: root.service && root.service.isPinned(searchResult.station.path)
                              ? "󰐃" : "󰤱"
                            foreground: root.listSecondary
                            accent: root.listSecondary
                            tooltipText: root.service && root.service.isPinned(searchResult.station.path)
                              ? "Unpin from My list" : "Pin to My list"
                            focusable: true
                            Accessible.name: tooltipText + ", " + searchResult.station.name
                            Accessible.checkable: true
                            Accessible.checked: !!root.service && root.service.isPinned(searchResult.station.path)
                            onClicked: root.pinResult(searchResult.station)
                          }
                        }
                      }
                    }

                    BorderSurface {
                      id: libraryPrompt
                      visible: root.connected && !root.loadingStations && !root.filteredStations.length
                        && root.libraryFilter === "All" && !root.radioFailed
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
                          text: root.personalStations ? "Add music from your own library"
                            : root.radioAvailable ? "Search by call sign, city or frequency, or add a Pandora station."
                            : "Add new stations on Pandora’s website"
                          color: root.listInk
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.body
                          wrapMode: Text.Wrap
                        }

                        PlayerButton {
                          objectName: "addStationEmptyButton"
                          text: root.personalStations ? "Add music" : "Add station"
                          iconText: "󰐕"
                          foreground: root.listInk
                          accent: root.accent
                          fontFamily: root.displayFamily
                          radius: Style.space(8)
                          bordered: true
                          background: Util.alpha(root.accent, 0.18)
                          onClicked: root.focusAddStation()
                        }
                      }
                    }

                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      anchors.verticalCenter: searchFlick.verticalCenter
                      width: Math.min(parent.width - Style.space(24), Style.space(460))
                      visible: !root.filteredStations.length
                      textFormat: Text.PlainText
                      text: root.waitingForRadio ? "Searching live radio…" : root.loadingStations ? "Loading stations…"
                        : !root.connected ? "Sign in through Preferences to load your stations."
                        : root.service?.reconnecting ? "Waiting for a connection. Saved stations will stay here."
                        : root.radioFailed ? "Radio search unavailable. Please retry."
                        : root.stationFilter.trim() ? "No stations match your search."
                        : root.libraryFilter === "Pinned" ? "Pin stations to keep them here."
                        : root.libraryFilter === "Recent" ? "Stations you play will appear here."
                        : "No stations are available."
                      horizontalAlignment: Text.AlignHCenter
                      wrapMode: Text.WordWrap
                      color: root.listMuted
                      font.family: root.displayFamily
                      font.pixelSize: Style.font.title * 1.20
                    }
                  }

                }
              }

              Loader {
                anchors.fill: parent
                active: root.opened && root.currentTab === "setup"
                sourceComponent: PlayerSettings {
                  objectName: "playerSettings"
                  headingColor: root.foreground
                  account: root.account
                  onManageStations: {
                    root.focusSearch()
                    root.stationFilter = ""
                    root.libraryFilter = "All"
                    root.stationMode = "manage"
                  }
                  onNativeSignInStarted: root.returnAfterNativeSignIn = true
                  updater: root.updater
                  service: root.service
                  foreground: root.listInk
                  muted: root.listMuted
                  accent: root.winamp ? root.listInk : root.accent
                  accentAlt: root.winamp ? root.listInk : root.accentAlt
                  background: root.winamp ? root.skin[9] : root.background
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
          height: Math.max(playbackMessage.implicitHeight, retryStation.visible ? retryStation.implicitHeight : 0) + Style.space(20)
          baseColor: root.useOmarchyTheme ? root.background : Qt.darker(root.background, 1.5)
          accent: Commons.Color.urgent
          emphasized: true
          objectName: "playbackErrorBanner"
          visible: root.playbackError !== "" && root.currentTab !== "setup"
            && (!!root.service?.savedPlaybackRetry || !root.failedRadio || root.currentTab === "nowplaying")
          z: 2

          Text {
            id: playbackMessage
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            width: parent.width - Style.space(20) - (retryStation.visible ? retryStation.width + Style.space(8) : 0)
            text: root.playbackError
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: root.foreground
            font.family: root.displayFamily
            font.pixelSize: Style.font.body
          }
          PlayerButton {
            id: retryStation
            objectName: "retryBroadcast"
            visible: root.failedRadio || !!root.service?.savedPlaybackRetry
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            text: "Retry"
            focusable: true
            bordered: true
            foreground: root.foreground
            accent: root.accent
            onClicked: {
              keyRoot.forceActiveFocus()
              if (root.service.savedPlaybackRetry) root.service.retrySavedPlayback()
              else root.service.play()
            }
          }
        }

        Item {
          id: playerFooter
          objectName: "playerFooter"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          // Stop clears track metadata but can leave a resumable station.
          // Reclaim space only for a compact, empty launch screen.
          visible: !root.winamp && (!root.compactMac || root.hasTrack || !!root.service?.stationPath)
          anchors.bottomMargin: root.compactMac || !visible ? 0 : Style.space(7)
          height: !visible ? 0 : Math.max(Style.space(root.compactMac ? 72 : 96),
            root.compactLive ? 0 : footerTrackRow.implicitHeight + Style.space(18))

          Rectangle {
            visible: root.winamp
            anchors.fill: parent
            color: root.skinCase
            Image {
              anchors.fill: parent
              source: parent.visible && root.skin[7] ? Qt.resolvedUrl("winamp/" + root.skin[7]) : ""
            }
            border.width: 2
            border.color: "#9292a5"
            Rectangle {
              anchors.fill: parent
              anchors.margins: 3
              color: "transparent"
              border.color: "#101019"
            }
          }

          Item {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(15)
            anchors.topMargin: Style.space(9)
            anchors.bottomMargin: Style.space(9)

            // Keep the footer's layout and input geometry, but paint only
            // the three populated groups. Empty gaps reveal the album art.
            Item {
              id: liveStatusSlot
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, footerTransportGroup.x - Style.space(12))
              height: parent.height
              visible: root.compactLive
            }
            DeckSurface {
              objectName: "playerTrackPlate"
              visible: !root.compactLive
              anchors.fill: footerTrackGroup
              anchors.margins: -Style.space(5)
              baseColor: root.surface
              accent: root.accentAlt
              secondaryAccent: root.detailAccent
              themed: true
              litEdge: true
              radius: Style.space(12)
            }
            DeckSurface {
              objectName: "playerTransportPlate"
              visible: !root.liveRadio
              anchors.fill: footerTransportGroup
              anchors.margins: -Style.space(4)
              baseColor: root.surface
              accent: root.accentAlt
              secondaryAccent: root.detailAccent
              themed: true
              litEdge: true
              emphasized: root.browseTarget === "player" && !root.sidebarCollapsed
              radius: Style.space(12)
            }
            DeckSurface {
              objectName: "playerVolumePlate"
              anchors.fill: footerVolumeGroup
              anchors.margins: -Style.space(5)
              baseColor: root.surface
              accent: root.accentAlt
              secondaryAccent: root.detailAccent
              themed: true
              litEdge: true
              radius: Style.space(12)
            }

            // Use the available space up to the centered controls. Measure both
            // lines so a long album can expand the plate without moving Play.
            Item {
              id: footerTrackGroup
              visible: !root.compactLive
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              readonly property bool tight: footerTransportGroup.x < Style.space(235)
              readonly property real coverSize: Style.space(workspace.roomy ? 66 : tight ? 42 : 53)
              readonly property var credits: root.liveRadio && root.hasTrack
                ? [root.service.radioCaption, root.service.radioSong || root.service.artist].filter(Boolean) : root.immersive && root.service
                ? [root.service.artist, root.service.album].filter(Boolean) : []
              TextMetrics {
                id: creditMeasure
                text: footerTrackGroup.credits.length > 0 ? footerTrackGroup.credits.join("  •  ") : footerCredits.fallback
                font: footerCredits.font
              }
              readonly property real naturalWidth: coverSize + footerTrackRow.spacing
                + Math.max(footerTitle.implicitWidth, Math.ceil(creditMeasure.advanceWidth)) + Style.space(6)
              width: Math.max(0, Math.min(footerTransportGroup.x - Style.space(18),
                Math.max(Math.min(Style.space(245), playerFooter.width * 0.25), naturalWidth)))
              height: footerTrackRow.implicitHeight

              RowLayout {
                id: footerTrackRow
                anchors.fill: parent
                spacing: Style.space(footerTrackGroup.tight ? 6 : 10)

                AlbumFrame {
                  Layout.preferredWidth: footerTrackGroup.coverSize
                  Layout.preferredHeight: footerTrackGroup.coverSize
                  radius: Style.space(8)
                  color: root.surface
                  foreground: root.foreground
                  accent: root.accent
                  accentAlt: root.accentAlt
                  tinted: true

                  CoverTransition {
                    id: footerArtImage
                    stationLogo: root.liveRadio
                    surround: root.surface
                    cornerRadius: Style.space(6)
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    requestedSource: root.opened && root.service ? root.service.artUrl : ""
                    decodeSize: 128
                  }

                  Loader {
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    active: visible && root.liveRadio && !footerArtImage.hasArtwork
                    sourceComponent: RadioCover {
                      objectName: "footerArtImageRadioCover"
                      stationKey: root.service ? root.service.stationPath : ""
                      badge: root.service ? root.service.radioBadge || "" : ""
                      cornerRadius: Style.space(6)
                      baseColor: root.background
                      foreground: root.foreground
                      accent: root.accent
                    }
                  }
                  FallbackCover {
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    visible: !root.liveRadio && !footerArtImage.hasArtwork
                    baseColor: root.background
                    accent: root.accent
                    accentAlt: root.accentAlt
                  }
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(3)

                  FullLabel {
                    id: footerTitle
                    objectName: "footerTrackTitle"
                    staticLines: 2
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.service && root.service.title ? root.service.title : root.idleTitle
                    color: root.foreground
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.title * (footerTrackGroup.tight ? 1.08 : 1.28)
                    font.weight: Font.DemiBold
                  }

                  FullLabel {
                    id: footerCredits
                    objectName: "footerTrackCredits"
                    staticLines: 3
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: footerTrackGroup.credits.length > 1 && creditMeasure.advanceWidth > width
                      ? footerTrackGroup.credits.join("\n") : creditMeasure.text
                    readonly property string fallback: root.service && root.service.artist ? root.service.artist
                      : root.service && root.service.hasMedia ? ""
                      : root.sessionPending ? "" : root.connected ? "Choose a station to play" : "Sign in to play"
                    color: root.muted
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.body * (footerTrackGroup.tight ? 1.02 : 1.12)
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
              id: footerTransportGroup
              anchors.centerIn: parent
              width: root.liveRadio ? Style.space(72) : Math.max(0, Math.min(Style.space(320), parent.width
                - Math.min(Style.space(245), playerFooter.width * 0.25) * 2 - Style.space(40)))
              spacing: Style.space(4)

              Item {
                id: playerTransportRow
                objectName: "playerTransportRow"
                Layout.fillWidth: true
                Layout.preferredHeight: playerPlayButton.height

                readonly property var fit: DesktopTransport.fit(width,
                  Style.space(workspace.roomy ? 60 : root.compactMac ? 44 : 52),
                  Style.space(workspace.roomy ? 45 : root.compactMac ? 33 : 38), Style.space(10))
                readonly property real gap: root.tv ? Style.space(10) : fit.gap
                readonly property real secondarySize: root.tv ? Style.space(workspace.roomy ? 45 : 38) : fit.secondary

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
                  visible: !root.liveRadio
                  anchors.right: playerPlayButton.left
                  anchors.rightMargin: playerTransportRow.gap
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: playerTransportRow.gap

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    id: playerThumbDownButton
                    anchors.verticalCenter: parent.verticalCenter
                    focusable: !root.tv
                    controlSize: playerTransportRow.secondarySize
                    glyphSize: root.tv ? Style.font.icon * 1.55 : Math.min(controlSize * 0.78, Style.font.icon * 1.55)
                    objectName: "playerThumbDownButton"
                    glyphText: "󰔒"
                    foreground: root.connected && root.service && root.service.thumbedDown ? Commons.Color.urgent : root.muted
                    accent: Commons.Color.urgent
                    tooltipText: root.service && root.service.thumbedDown ? "Remove thumbs down"
                      : root.tv ? "Thumbs down (Ban this song)" : "Thumbs down"
                    enabled: root.tv ? root.connected && root.service && root.service.hasMedia && root.service.canRate !== false
                      : DesktopTransport.canRate(root.service)
                    onClicked: if (enabled) root.service.ban()
                  }

                  SnoozeButton {
                    winampColors: root.winamp ? root.skin : null
                    id: playerSnoozeButton
                    objectName: "playerSnoozeButton"
                    anchors.verticalCenter: parent.verticalCenter
                    player: root.service
                    tooltipText: root.tv ? "Tired of this song" : "Snooze (Tired of this song)"
                    enabled: root.tv ? !!(player && player.canSnooze) : DesktopTransport.canSnooze(player)
                    focusable: !root.tv
                    controlSize: playerTransportRow.secondarySize
                    glyphSize: root.tv ? Style.font.icon * 1.55 : Math.min(controlSize * 0.78, Style.font.icon * 1.55)
                    foreground: root.foreground
                    accent: root.accent
                  }
                }

                TransportButton {
                  winampColors: root.winamp ? root.skin : null
                  id: playerPlayButton
                  objectName: "playerPlayButton"
                  anchors.centerIn: parent
                  glyphText: root.service && (root.service.playing || root.service.reconnecting || root.service.startingRadio) ? "󰏤" : "󰐊"
                  focusable: !root.tv
                  controlSize: root.liveRadio ? Style.space(root.compactMac ? 48 : 60)
                    : root.tv ? Style.space(workspace.roomy ? 60 : 52) : playerTransportRow.fit.play
                  glyphSize: root.tv ? Style.font.iconLarge * 1.62 : Math.min(controlSize * 0.72, Style.font.iconLarge * 1.62)
                  foreground: root.foreground
                  accent: root.accent
                  accentAlt: lyricsStage.darkSky ? Qt.tint(root.accentAlt, "#8492ffee") : root.accentAlt
                  primary: true
                  tooltipText: root.failedRadio ? "Retry broadcast" : root.service && root.service.reconnecting ? "Cancel automatic resume"
                    : root.service && (root.service.playing || root.service.startingRadio) ? "Pause" : "Play"
                  enabled: !!root.service && root.service.canTogglePlayback !== false
                  onClicked: if (enabled) root.service.togglePlayback()
                }

                Row {
                  visible: !root.liveRadio
                  anchors.left: playerPlayButton.right
                  anchors.leftMargin: playerTransportRow.gap
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: playerTransportRow.gap

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    id: playerNextButton
                    anchors.verticalCenter: parent.verticalCenter
                    focusable: !root.tv
                    controlSize: playerTransportRow.secondarySize
                    glyphSize: root.tv ? Style.font.icon * 1.55 : Math.min(controlSize * 0.78, Style.font.icon * 1.55)
                    objectName: "playerNextButton"
                    glyphText: "󰒭"
                    foreground: root.foreground
                    accent: root.accent
                    tooltipText: root.service && root.service.status && root.service.status.skipReason
                      || (root.tv ? "Skip" : "Skip forward")
                    enabled: root.tv ? root.connected && root.service && root.service.canGoNext
                      : DesktopTransport.canSkip(root.service)
                    onClicked: if (enabled) root.service.next()
                  }

                  TransportButton {
                    winampColors: root.winamp ? root.skin : null
                    id: playerThumbUpButton
                    anchors.verticalCenter: parent.verticalCenter
                    focusable: !root.tv
                    controlSize: playerTransportRow.secondarySize
                    glyphSize: root.tv ? Style.font.icon * 1.55 : Math.min(controlSize * 0.78, Style.font.icon * 1.55)
                    objectName: "playerThumbUpButton"
                    glyphText: root.service && root.service.loved ? "󰔓" : "󰔔"
                    foreground: root.connected && root.service && root.service.loved ? Commons.Color.urgent : root.muted
                    accent: Commons.Color.urgent
                    tooltipText: root.service && root.service.loved ? "Remove thumbs up" : "Thumbs up this song"
                    enabled: root.tv ? root.connected && root.service && root.service.hasMedia && root.service.canRate !== false
                      : DesktopTransport.canRate(root.service)
                    onClicked: if (enabled) root.service.toggleLove()
                  }
                }
              }

              ProgressTrack {
                Layout.fillWidth: true
                visible: !root.liveRadio && !!(root.service && root.service.hasMedia && root.service.lengthSeconds > 0)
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
              id: footerVolumeGroup
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: root.liveRadio ? Math.min(Style.space(260), footerTransportGroup.x - Style.space(16))
                : Math.min(Style.space(245), playerFooter.width * 0.25)
              spacing: Style.space(6)

              TransportButton {
                winampColors: root.winamp ? root.skin : null
                controlSize: Style.space(root.liveRadio ? 40 : 34)
                focusable: true
                objectName: "playerMuteButton"
                glyphText: volumeSlider.value <= 0.001 ? "󰝟" : "󰕾"
                foreground: root.volumeAccent
                accent: root.volumeAccent
                tooltipText: volumeSlider.value <= 0.001 ? "Unmute" : "Mute"
                enabled: root.connected && !!(root.service && root.service.volumeSupported)
                onClicked: {
                  root.toggleMute()
                  // A focused shell button consumes the next Space as another click.
                  focus = false
                }
              }

              PlaybackSlider {
                id: volumeSlider
                objectName: "playerVolumeSlider"
                Layout.fillWidth: true
                Accessible.name: "Volume"
                activeFocusOnTab: true
                Layout.preferredHeight: Style.space(root.liveRadio ? 40 : 34)
                Keys.onLeftPressed: released(value - step)
                Keys.onRightPressed: event => {
                  if (event.modifiers === Qt.NoModifier) released(value + step)
                  else event.accepted = false
                }
                trackHeight: Style.space(5)
                knobSize: Style.space(16)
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

      Loader {
        anchors.fill: parent
        active: root.shortcutHelpOpen
        focus: active
        onLoaded: item.selectSection(0)
        z: 40
        sourceComponent: ShortcutGuide {
          foreground: root.foreground
          background: root.background
          accent: root.accentAlt
          secondaryAccent: root.accent
          onDismissed: root.dismissShortcutHelp()
        }
      }
    }
  }
}
