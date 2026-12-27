import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Api.js" as Api
import "DesktopTransportPolicy.js" as DesktopTransport
import "../mini" as Mini
// Omarchy keeps the existing service alive when it reloads the bar. These
// services published the same restricted controls at version-specific URLs.
import "../qml-1.1.0/mini" as Mini110
import "../qml-1.0.3/mini" as Mini103

BarWidget {
  id: root
  moduleName: "io.github.micro23.micro-pandora"

  // Ask the host to mirror fullscreen coverage into this third-party widget.
  // The popup is an overlay, so close it when the bar is covered.
  property bool acceptsUnderFullscreen: true
  // Omarchy 4.5 does not expose the bar's fullscreen signal.
  Connections {
    target: root
    ignoreUnknownSignals: true
    function onUnderFullscreenChanged() { if (root.underFullscreen) root.close() }
  }

  readonly property var pandora: {
    const host = bar && bar.shell
    const direct = host && typeof host.serviceFor === "function" ? host.serviceFor(moduleName) : null
    return direct || Mini.MiniPlayerLink.controls
      || Mini110.MiniPlayerLink.controls || Mini103.MiniPlayerLink.controls
  }
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color muted: Commons.Color.muted
  readonly property string displayFamily: "Adwaita Sans"
  readonly property string barText: pandora
    ? Api.barTrackText(pandora.title, pandora.artist,
      pandora.showTrackTitle, pandora.showArtistName, pandora.playing,
      pandora.showPausedTrack) : ""
  readonly property bool miniPlayerEnabled:
    String(root.setting("showMiniPlayer", "On")) !== "Off"
  readonly property bool iconOnly: !pandora || vertical || !pandora.hasMedia
    || barText === ""
  property bool popupOpen: false
  property real volumeBeforeMute: 0.5
  readonly property bool panelOpen: bar && bar.shell
    && typeof bar.shell.isPluginOpen === "function"
    && bar.shell.isPluginOpen(moduleName)
  readonly property bool opened: popupOpen

  function setting(key, fallback) {
    if (settings && settings[key] !== undefined && settings[key] !== null)
      return settings[key]
    return fallback
  }

  function open() {
    if (miniPlayerEnabled) openMiniPopup()
    else openFullPanel()
  }
  function close() {
    popupOpen = false
  }
  function toggle() {
    if (!miniPlayerEnabled) {
      openFullPanel()
      return
    }
    if (popupOpen) close()
    else openMiniPopup()
  }
  function closeForPopoutSwitch() { popupOpen = false }

  function thisScreenName() {
    var win = root.QsWindow ? root.QsWindow.window : null
    return win && win.screen ? String(win.screen.name || "") : ""
  }

  function hideFullPanel() {
    var host = bar ? bar.shell : null
    if (host && typeof host.isPluginOpen === "function" && host.isPluginOpen(moduleName)
        && typeof host.hide === "function")
      host.hide(moduleName)
  }

  function stopAndClose() {
    if (pandora) pandora.stopAndQuit()
    popupOpen = false
    hideFullPanel()
  }

  function openMiniPopup() {
    if (pandora && typeof pandora.activatePlayer === "function") pandora.activatePlayer()
    hideFullPanel()
    popupOpen = true
  }

  function openFullPanel(page) {
    if (pandora) {
      pandora.openFullPlayer(thisScreenName(), page || "")
      return
    }
    var host = bar ? bar.shell : null
    if (!host) return
    close()
    if (typeof host.summon === "function") host.summon(moduleName, JSON.stringify({page: page || ""}))
    else if (typeof host.show === "function") host.show(moduleName)
  }

  function setVolumeValue(value) {
    if (!pandora) return
    if (value > 0.001) volumeBeforeMute = value
    pandora.setVolume(value)
  }

  function toggleMute() {
    if (!pandora || !pandora.volumeSupported) return
    if (pandora.volume > 0.001) {
      volumeBeforeMute = pandora.volume
      pandora.setVolume(0)
    } else pandora.setVolume(volumeBeforeMute || 0.5)
  }

  function syncSettings() {
    if (pandora) pandora.applySettings(settings)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onSettingsChanged: syncSettings()
  onPanelOpenChanged: if (panelOpen && popupOpen) close()
  onPopupOpenChanged: if (popupOpen) shortcutFocus.focus = true
  onPandoraChanged: {
    syncSettings()
    if (pandora) pandora.registerPlayerSurface(root)
  }
  onMiniPlayerEnabledChanged: if (!miniPlayerEnabled) popupOpen = false

  Component.onCompleted: {
    if (pandora && pandora.connected) console.debug("Micro-Pandora mini player attached to active playback service")
    else if (!pandora) console.debug("Micro-Pandora mini player awaiting playback service")
    syncSettings()
    if (pandora) pandora.registerPlayerSurface(root)
  }
  Component.onDestruction: if (pandora) {
    pandora.unregisterPlayerSurface(root)
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconOnly ? "󰝚" : ""
    hasVisualContent: true
    slotSize: Style.bar.iconSlot
    opticalSize: Style.bar.iconCanvas
    fontSize: root.iconOnly ? Math.round(Style.bar.iconFont * 0.9) : Style.font.body
    active: root.pandora && root.pandora.playing
    foreground: root.bar ? root.bar.barForeground : root.foreground
    activeColor: foreground
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: "Micro-Pandora"
    Accessible.description: root.barText
    Accessible.onPressAction: root.toggle()
    Keys.onReturnPressed: root.toggle()
    Keys.onEnterPressed: root.toggle()
    Keys.onSpacePressed: root.toggle()
    tooltipText: !root.popupOpen && (root.iconOnly || barLabel.implicitWidth > scrollClip.width)
      ? (root.barText || "Micro-Pandora") : ""

    Rectangle {
      anchors.fill: parent
      visible: button.activeFocus
      radius: Style.space(5)
      color: "transparent"
      border.width: 1
      border.color: button.foreground
    }

    readonly property real fittedWidth: Math.ceil(barGlyph.width
      + barContent.spacing + barLabel.implicitWidth + scaledHorizontalMargin * 2)
    readonly property real barTextCap: root.pandora ? root.pandora.maxBarTextWidth : 240

    readonly property real screenWidth: root.QsWindow.window && root.QsWindow.window.screen
      ? root.QsWindow.window.screen.width : fittedWidth

    fixedWidth: root.vertical ? root.barSize
      : (root.iconOnly ? Style.bar.iconSlot
        : Api.barSlotWidth(barTextCap > 0 ? Style.space(barTextCap) : 0,
          Math.min(fittedWidth, screenWidth), root.barSize))
    fixedHeight: root.vertical && root.iconOnly ? Style.bar.iconSlot : -1
    clip: true

    Row {
      id: barContent
      anchors.centerIn: parent
      spacing: Style.space(6)
      visible: !root.iconOnly
      enabled: false

      OpticalGlyph {
        id: barGlyph
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(16)
        height: Style.space(16)
        text: "󰝚"
        color: button.foreground
        fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
        fontSize: Style.font.body
      }

      Item {
        id: scrollClip
        width: Math.max(0, button.width - barGlyph.width
          - barContent.spacing - button.scaledHorizontalMargin * 2)
        height: barGlyph.height
        anchors.verticalCenter: parent.verticalCenter
        clip: true

        FullLabel {
          id: barLabel
          renderType: Text.NativeRendering
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: root.barText
          color: button.foreground
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          width: scrollClip.width
          autoScroll: !Style.reduceMotion && !!root.pandora && root.pandora.scrollBarText
            && !root.popupOpen && !root.iconOnly
        }
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) {
        if (root.pandora && root.pandora.connected && root.pandora.canTogglePlayback !== false) root.pandora.togglePlayback()
      } else if (mouseButton === Qt.RightButton) {
        root.openFullPanel()
      } else root.toggle()
    }
    onWheelMoved: function(delta) { root.wheelNext(delta) }
  }

  function wheelNext(delta) {
    if (delta < 0 && root.pandora && root.pandora.canGoNext) root.pandora.next()
  }

  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: miniKeyRoot
    contentWidth: fittedContentWidth(Style.space(472))
    contentHeight: fittedContentHeight(contentColumn.implicitHeight, Style.space(560))

    // The mini player is a full-screen overlay that forwards bar clicks but
    // not scrolls, so catch wheel over the bar icon here while it is open.
    // Children land inside the card, so move this to the overlay's root.
    Item {
      id: barWheelCatcher
      z: -1
      width: popup.screenW
      height: popup.screenH
      Component.onCompleted: Qt.callLater(function() {
        var p = barWheelCatcher.parent
        while (p && p.parent) p = p.parent
        if (p) barWheelCatcher.parent = p
      })

      WheelHandler {
        id: barWheel
        enabled: root.popupOpen
        onWheel: function(event) {
          if (event.angleDelta.y === 0) return
          var pos = barWheel.point.position
          var x = pos.x, y = pos.y
          if (popup.barPos === "bottom") y -= popup.screenH - popup.barH
          else if (popup.barPos === "right") x -= popup.screenW - popup.barW
          var a = popup.anchorScreenPos
          if (x >= a.x && x <= a.x + popup.anchorW
              && y >= a.y && y <= a.y + popup.anchorH)
            root.wheelNext(event.angleDelta.y)
        }
      }
    }

    readonly property bool useOmarchyTheme: !!(root.pandora && root.pandora.useOmarchyTheme)
    readonly property var artPalette: (!useOmarchyTheme && root.pandora && root.pandora.artPalette) || ({})
    readonly property bool lightTheme: Commons.Color.background.hslLightness > 0.55
    property color foreground: artPalette.foreground
      || (useOmarchyTheme ? Commons.Color.foreground : lightTheme ? "#f4f4f6" : root.foreground)
    property color muted: artPalette.muted || (useOmarchyTheme
      ? Qt.tint(foreground, Util.alpha(surface, 0.30))
      : Qt.tint(foreground, Qt.rgba(0, 0, 0, 0.27)))
    property color accent: artPalette.accent
      || (!useOmarchyTheme && lightTheme ? Qt.tint(Commons.Color.accent, Qt.rgba(1, 1, 1, 0.55)) : Commons.Color.accent)
    property color accentAlt: artPalette.accentAlt || Qt.tint(accent, Util.alpha(foreground, 0.36))
    property color volumeAccent: artPalette.volumeAccent || accentAlt
    property color artAccent: artPalette.artAccent || accentAlt
    property color detailAccent: artPalette.detailAccent || accent
    property color surface: artPalette.background
      ? Qt.tint(artPalette.background, Qt.rgba(0, 0, 0, 0.35))
      : !useOmarchyTheme && lightTheme ? "#15171d" : Commons.Color.background
    readonly property bool connected: !!(root.pandora && root.pandora.connected)
    readonly property bool picking: connected && !(root.pandora.playerAvailable === undefined
      ? root.pandora.title : root.pandora.playerAvailable)
    onConnectedChanged: if (connected) console.debug("Micro-Pandora mini player connected")
    readonly property bool sessionPending: !connected && !!(root.pandora && root.pandora.sessionPending)
    readonly property bool playing: !!(root.pandora && root.pandora.playing)
    readonly property bool liveRadio: !!root.pandora && root.pandora.liveRadio === true

    Behavior on surface { enabled: !popup.liveRadio; ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on foreground { enabled: !popup.liveRadio; ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on muted { enabled: !popup.liveRadio; ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on accent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on accentAlt { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on volumeAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on artAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
    Behavior on detailAccent { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }

    borderSpec: Border.flat(Util.alpha(popup.accentAlt, 0.31), 1)

    AlbumBackdrop {
      anchors.fill: miniKeyRoot
      anchors.margins: -(popup.padding - Style.space(1))
      baseColor: popup.surface
      secondaryColor: Qt.tint(popup.surface, Util.alpha(popup.artPalette.backgroundAlt || popup.accent, 0.28))
      animateColors: !popup.liveRadio
      showArtwork: !popup.liveRadio && !popup.useOmarchyTheme
      artSource: root.popupOpen && root.pandora && root.pandora.artUrl
        ? root.pandora.backdropUrl || root.pandora.artUrl : ""
      radius: Math.max(0, Style.cornerRadius - Style.space(1))
      z: -1
    }

    FocusScope {
      id: miniKeyRoot
      anchors.fill: parent
      focus: true

      // Reopening the card starts in shortcut mode, even after tabbing to a control.
      Item { id: shortcutFocus; focus: true }
      DesktopWindowKeys {
        enabled: root.popupOpen
        onCloseWindow: root.close()
        onQuitPlayer: root.stopAndClose()
      }

      Keys.onPressed: function(event) {
        if (popup.picking && stations.count && event.modifiers === Qt.NoModifier
            && stations.navigate(event.key, event.isAutoRepeat)) {
          event.accepted = true
        } else if (popup.connected && Api.handleMediaKey(event, root.pandora, root.toggleMute)) {
          event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
          root.close()
          event.accepted = true
        } else if (event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier) {
          if (!event.isAutoRepeat && miniPlayButton.enabled && popup.connected) root.pandora.togglePlayback()
          event.accepted = true
        } else if (event.key === Qt.Key_M && event.modifiers === Qt.NoModifier && !event.isAutoRepeat) {
          root.toggleMute()
          event.accepted = true
        } else if (event.key === Qt.Key_Right && (event.modifiers & Qt.ControlModifier)) {
          if (!event.isAutoRepeat && popup.connected && root.pandora.canGoNext) root.pandora.next()
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          if (popup.connected && root.pandora.volumeSupported) root.pandora.adjustVolume(0.05)
          event.accepted = true
        } else if (event.key === Qt.Key_Down) {
          if (popup.connected && root.pandora.volumeSupported) root.pandora.adjustVolume(-0.05)
          event.accepted = true
        } else if (event.key === Qt.Key_L && event.modifiers === Qt.NoModifier && !event.isAutoRepeat && popup.connected && root.pandora.hasMedia && root.pandora.canRate !== false) {
          if (root.pandora) root.pandora.toggleLove()
          event.accepted = true
        } else if ((event.key === Qt.Key_F || event.key === Qt.Key_Slash)
                   && event.modifiers === Qt.NoModifier && !event.isAutoRepeat) {
          root.openFullPanel("stations")
          event.accepted = true
        } else if (event.key === Qt.Key_P && event.modifiers === Qt.NoModifier && !event.isAutoRepeat) {
          root.openFullPanel("setup")
          event.accepted = true
        }
      }

      Flickable {
        id: miniScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        interactive: contentHeight > height
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds

        Connections {
          target: miniKeyRoot.Window.window
          function onActiveFocusItemChanged() {
            const item = target.activeFocusItem
            if (!miniScroll.interactive || !item || !item.activeFocusOnTab) return
            const top = item.mapToItem(contentColumn, 0, 0).y
            if (top < miniScroll.contentY) miniScroll.contentY = Math.max(0, top)
            else if (top + item.height > miniScroll.contentY + miniScroll.height)
              miniScroll.contentY = Math.min(miniScroll.contentHeight - miniScroll.height, top + item.height - miniScroll.height)
          }
        }

      Column {
        id: contentColumn
        width: miniScroll.width
        spacing: Style.space(11)

      RowLayout {
        width: parent.width
        spacing: Style.space(5)

        Rectangle {
          visible: miniKeyRoot.width >= Style.space(330)
          Layout.preferredWidth: Style.space(31)
          Layout.preferredHeight: Style.space(31)
          radius: Style.space(8)
          color: Util.alpha(popup.accentAlt, 0.14)
          border.color: Util.alpha(popup.accentAlt, 0.28)
          border.width: 1

          OpticalGlyph {
            anchors.centerIn: parent
            width: Style.space(17)
            height: width
            text: "󰝚"
            color: popup.accentAlt
            fontFamily: Style.font.family
            fontSize: Style.font.iconLarge
          }
        }

        FullLabel {
          Layout.fillWidth: true
          Layout.leftMargin: Style.space(3)
          textFormat: Text.PlainText
          text: "Micro-Pandora"
          color: popup.foreground
          font.family: root.displayFamily
          font.pixelSize: Style.font.title * 1.18
          font.weight: Font.DemiBold
        }

        TransportButton {
          focusable: true
          glyphText: "󰒓"
          controlSize: Style.space(38)
          glyphSize: Style.font.icon * 1.26
          foreground: popup.muted
          accent: popup.accentAlt
          tooltipText: "Pandora preferences"
          onClicked: root.openFullPanel("setup")
        }

        TransportButton {
          focusable: true
          glyphText: "󰘖"
          controlSize: Style.space(38)
          glyphSize: Style.font.icon * 1.26
          foreground: popup.accentAlt
          accent: popup.accentAlt
          bordered: true
          tooltipText: "Open full player"
          onClicked: root.openFullPanel()
        }

        TransportButton {
          focusable: true
          glyphText: "󰅖"
          controlSize: Style.space(38)
          glyphSize: Style.font.icon * 1.26
          foreground: popup.muted
          accent: Commons.Color.urgent
          objectName: "miniQuitPlayer"
          tooltipText: "Quit Micro-Pandora and stop playback"
          onClicked: root.stopAndClose()
        }
      }

      DeckSurface {
        width: parent.width
        height: Math.max(setupPrompt.implicitHeight, connectingLabel.implicitHeight) + Style.space(22)
        visible: !popup.connected
        baseColor: popup.surface
        accent: popup.accentAlt
        themed: true

        Text {
          id: connectingLabel
          anchors.centerIn: parent
          visible: popup.sessionPending
          text: "Connecting to Pandora…"
          textFormat: Text.PlainText
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          color: popup.foreground
        }

        PlayerButton {
          id: setupPrompt
          visible: !popup.sessionPending
          focusable: true
          anchors.centerIn: parent
          objectName: "miniConnectButton"
          text: root.pandora ? "Pandora sign-in" : "Open full player"
          iconText: "󰍂"
          foreground: popup.foreground
          accent: popup.accent
          enabled: !!(root.bar && root.bar.shell)
          onClicked: root.openFullPanel(root.pandora ? "setup" : "")
        }
      }

      Text {
        width: parent.width
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.pandora && root.pandora.reconnecting ? "Waiting for service…"
          : root.pandora ? root.pandora.lastError || "" : ""
        font.family: root.displayFamily
        font.pixelSize: Style.font.body
        color: Commons.Color.urgent
        wrapMode: Text.Wrap
      }

      Column {
        width: parent.width
        visible: popup.picking
        spacing: Style.space(6)

        RowLayout {
          width: parent.width
          FullLabel {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: stations.count ? "Choose a station" : "Your stations"
            color: popup.foreground
            font.family: root.displayFamily
            font.pixelSize: Style.font.body * 1.12
            font.weight: Font.DemiBold
            staticLines: 2
          }
          PlayerButton {
            focusable: true
            text: stations.count ? "Browse all" : "Find stations"
            iconText: "󰍉"
            foreground: popup.accentAlt
            accent: popup.accent
            onClicked: root.openFullPanel("stations")
          }
        }

        GridView {
          id: stations
          objectName: "miniStations"
          width: parent.width
          readonly property int columns: width >= Style.space(365) ? 2 : 1
          cellWidth: Math.floor((width - Style.space(8)) / columns)
          cellHeight: Style.space(74)
          height: Math.min(4, Math.ceil(count / columns)) * cellHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: popup.picking && root.popupOpen ? root.pandora.orderedStations || [] : []
          Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
          function navigate(key, repeat) {
            if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
              if (!repeat && currentItem) currentItem.play()
              return true
            }
            const step = key === Qt.Key_Right ? 1 : key === Qt.Key_Left ? -1
              : key === Qt.Key_Up ? -columns : key === Qt.Key_Down ? columns : 0
            if (!step) return false
            currentIndex = Math.max(0, Math.min(count - 1, currentIndex + step))
            positionViewAtIndex(currentIndex, GridView.Contain)
            return true
          }

          delegate: Item {
            id: tile
            required property var modelData
            required property int index
            objectName: "miniStation_" + index
            width: stations.cellWidth
            height: stations.cellHeight
            readonly property bool highlighted: GridView.isCurrentItem || mouse.containsMouse
            readonly property bool pinned: index < (root.pandora && root.pandora.pinnedStations
              ? root.pandora.pinnedStations.length : root.pandora ? root.pandora.pinCount || 0 : 0)
            function play() {
              if (root.pandora && modelData.path) root.pandora.activateStation(modelData.path)
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Play " + modelData.name + (modelData.live ? ", Live radio, " + modelData.location : "")
            Accessible.onPressAction: play()

            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.space(3)
              radius: Style.space(11)
              color: Qt.tint(popup.surface, Util.alpha(popup.accentAlt,
                mouse.pressed ? 0.26 : tile.highlighted ? 0.16 : 0.065))
              border.color: Util.alpha(popup.accentAlt, tile.highlighted ? 0.65 : 0.16)
              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(7)
                spacing: Style.space(9)
                StationCover {
                  Layout.preferredWidth: Style.space(54)
                  Layout.preferredHeight: Layout.preferredWidth
                  thumbnail: tile.modelData.thumbnail || ""
                  cachedThumbnail: root.pandora && root.pandora.savedStationCover
                    ? root.pandora.savedStationCover(thumbnail, true) : ""
                  tone: popup.accentAlt
                  stationKey: tile.modelData.path || label.text
                  broadcastBadge: Api.broadcastBadge(tile.modelData)
                  radius: Style.space(7)
                }
                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(2)
                  Text {
                    textFormat: Text.PlainText
                    visible: tile.pinned || !!tile.modelData.live
                    text: tile.modelData.live ? (tile.pinned ? "My list · LIVE" : "LIVE RADIO") : "My list"
                    color: popup.accentAlt
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.body * 0.82
                  }
                  FullLabel {
                    id: label
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: tile.modelData.name || "Station"
                    textFormat: Text.PlainText
                    color: popup.foreground
                    font.family: root.displayFamily
                    font.pixelSize: Style.font.body
                    font.weight: Font.DemiBold
                    staticLines: 2
                  }
                }
                Rectangle {
                  Layout.preferredWidth: Style.space(24)
                  Layout.preferredHeight: Layout.preferredWidth
                  radius: width / 2
                  color: tile.highlighted ? popup.accentAlt : Util.alpha(popup.accentAlt, 0.12)
                  OpticalGlyph {
                    anchors.centerIn: parent
                    width: parent.width
                    height: width
                    text: "󰐊"
                    fontFamily: Style.font.family
                    fontSize: Style.space(16)
                    color: tile.highlighted ? popup.surface : popup.accentAlt
                  }
                }
              }
              MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tile.play()
              }
            }
          }
        }
      }

      DeckSurface {
        width: parent.width
        height: miniDetails.implicitHeight + Style.space(18)
        visible: popup.connected && !popup.picking
        baseColor: Qt.tint(popup.surface, Util.alpha(popup.accentAlt, 0.07))
        accent: popup.accentAlt
        secondaryAccent: popup.artAccent
        clip: true
        themed: true
        litEdge: true

        RowLayout {
          id: miniDetails
          anchors.fill: parent
          anchors.leftMargin: Style.space(15)
          anchors.rightMargin: Style.space(15)
          spacing: Math.max(Style.space(12), Math.min(Style.space(60), miniKeyRoot.width - Style.space(378)))

          AlbumFrame {
            Layout.preferredWidth: Math.min(Style.space(128), parent.width * 0.37)
            Layout.preferredHeight: Math.min(Style.space(128), parent.width * 0.37)
            radius: Style.space(8)
            color: popup.surface
            foreground: popup.foreground
            accent: popup.accent
            accentAlt: popup.artAccent
            tinted: true
            glow: !popup.useOmarchyTheme && miniArt.hasArtwork
              && (!popup.liveRadio || GraphicsInfo.api !== GraphicsInfo.Software)
            lightLevel: popup.playing ? 0.33 : 0

            CoverTransition {
              id: miniArt
              stationLogo: popup.liveRadio
              surround: popup.liveRadio ? popup.surface : "transparent"
              cornerRadius: Style.space(8)
              anchors.fill: parent
              anchors.margins: Style.space(1)
              requestedSource: root.popupOpen && root.pandora ? root.pandora.artUrl : ""
              decodeSize: 320
              onSourceFailed: source => {
                if (popup.liveRadio && source === requestedSource) root.pandora.rejectRadioLogo(source)
              }
            }

            Loader {
              anchors.fill: parent
              anchors.margins: Style.space(1)
              active: visible && popup.liveRadio && !miniArt.hasArtwork
              sourceComponent: RadioCover {
                objectName: "miniArtRadioCover"
                badge: root.pandora ? root.pandora.radioBadge || "" : ""
                cornerRadius: Style.space(8)
                baseColor: popup.surface
                foreground: popup.foreground
                accent: popup.accent
              }
            }
            FallbackCover {
              anchors.fill: parent
              anchors.margins: Style.space(1)
              visible: !popup.liveRadio && !miniArt.hasArtwork
              baseColor: popup.surface
              accent: popup.accent
              accentAlt: popup.accentAlt
            }
          }

          ColumnLayout {
            id: miniMetadata
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Style.space(5)

            HoverHandler { id: metadataHover }
            PanelToolTip {
              visible: metadataHover.hovered && (miniTitle.overflow || miniArtist.overflow || miniAlbum.overflow || stationText.overflow)
              text: [stationText.text, miniTitle.text, miniArtist.text, miniAlbum.text].filter(Boolean).join("\n")
              width: Math.min(implicitWidth, Math.max(1, popup.contentWidth - Style.space(24)))
            }

            TrackFade {
              trackKey: miniTitle.text + "\n" + (root.pandora ? root.pandora.artist : "")
              target: miniMetadata
              shown: root.popupOpen
            }

            Rectangle {
              Layout.alignment: Qt.AlignLeft
              visible: stationText.text !== ""
              Layout.preferredWidth: Math.min(miniMetadata.width, miniStationContent.implicitWidth + Style.space(16))
              Layout.preferredHeight: Style.space(20)
              radius: height / 2
              color: Util.alpha(popup.accentAlt, 0.12)
              border.color: Util.alpha(popup.accentAlt, 0.28)
              border.width: 1

              Row {
                id: miniStationContent
                anchors.centerIn: parent
                spacing: Style.space(5)

                Rectangle {
                  visible: popup.liveRadio
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(8)
                  height: width
                  radius: width / 2
                  color: popup.playing ? Commons.Color.urgent : popup.muted
                }
                PlaybackIndicator {
                  visible: !popup.liveRadio
                  width: Style.space(12)
                  height: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  active: root.popupOpen && visible
                  playing: popup.playing
                  tone: popup.accentAlt
                }

                FullLabel {
                  id: stationText
                  width: Math.max(0, Math.min(implicitWidth, miniMetadata.width - Style.space(36)))
                  textFormat: Text.PlainText
                  objectName: "miniStationCaption"
                  text: popup.liveRadio ? (popup.playing ? "LIVE RADIO" : "Live radio · " + root.pandora.radioCaption)
                    : root.pandora && Api.metadataIsDistinct(root.pandora.stationName,
                    [miniTitle.text, miniArtist.text, miniAlbum.text]) ? root.pandora.stationName : ""
                  color: popup.accentAlt
                  font.family: root.displayFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }

            FullLabel {
              id: miniTitle
              objectName: "miniTrackTitle"
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignLeft
              textFormat: Text.PlainText
              text: root.pandora && root.pandora.title ? root.pandora.title : "Nothing playing"
              color: popup.foreground
              font.family: root.displayFamily
              font.pixelSize: Style.font.title * (miniKeyRoot.width >= Style.space(330) ? 1.68 : 1.38)
              font.weight: Font.Bold
              font.letterSpacing: -Style.spaceReal(0.4)
              staticLines: 2
            }

            FullLabel {
              id: miniArtist
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignLeft
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.pandora && Api.metadataIsDistinct(root.pandora.artist, [miniTitle.text])
                ? root.pandora.artist : ""
              color: popup.foreground
              font.family: root.displayFamily
              font.pixelSize: Style.font.title
              staticLines: 2
            }

            FullLabel {
              id: miniAlbum
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignLeft
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.pandora && Api.metadataIsDistinct(root.pandora.album, [miniTitle.text, miniArtist.text])
                ? root.pandora.album : ""
              color: popup.muted
              font.family: root.displayFamily
              font.pixelSize: Style.font.body
              staticLines: 2
            }
          }
        }
      }

      DeckSurface {
        width: parent.width
        height: miniControls.implicitHeight + Style.space(20)
        visible: popup.connected && !popup.picking
        baseColor: popup.surface
        accent: popup.accentAlt
        secondaryAccent: popup.detailAccent
        themed: true

        ColumnLayout {
          id: miniControls
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          spacing: Style.space(5)

          ProgressTrack {
            Layout.fillWidth: true
            inlineTimes: false
            visible: !popup.liveRadio && !!(root.pandora && root.pandora.hasMedia && root.pandora.lengthSeconds > 0)
            position: root.pandora ? root.pandora.positionSeconds : 0
            duration: root.pandora ? root.pandora.lengthSeconds : 0
            foreground: popup.foreground
            muted: popup.muted
            accent: popup.accent
            accentAlt: popup.detailAccent
          }

          Item {
            id: miniTransportRow
            objectName: "miniTransportRow"
            Layout.fillWidth: true
            Layout.preferredHeight: miniPlayButton.height

            readonly property var fit: DesktopTransport.fit(width, Style.space(54), Style.space(36), Style.space(9))
            readonly property real gap: fit.gap
            readonly property real secondarySize: fit.secondary

            Row {
              visible: !popup.liveRadio
              anchors.right: miniPlayButton.left
              anchors.rightMargin: miniTransportRow.gap
              anchors.verticalCenter: parent.verticalCenter
              spacing: miniTransportRow.gap

              TransportButton {
                objectName: "miniThumbDownButton"
                focusable: true
                controlSize: miniTransportRow.secondarySize
                glyphSize: Math.min(controlSize * 0.78, Style.font.icon * 1.52)
                anchors.verticalCenter: parent.verticalCenter
                glyphText: "󰔒"
                foreground: root.pandora && root.pandora.thumbedDown ? Commons.Color.urgent : popup.muted
                accent: Commons.Color.urgent
                tooltipText: root.pandora && root.pandora.thumbedDown ? "Remove thumbs down" : "Thumbs down"
                enabled: DesktopTransport.canRate(root.pandora)
                onClicked: if (enabled) root.pandora.ban()
              }

              SnoozeButton {
                objectName: "miniSnoozeButton"
                focusable: true
                player: root.pandora
                tooltipText: "Snooze (Tired of this song)"
                enabled: DesktopTransport.canSnooze(player)
                controlSize: miniTransportRow.secondarySize
                glyphSize: Math.min(controlSize * 0.78, Style.font.icon * 1.52)
                anchors.verticalCenter: parent.verticalCenter
                foreground: popup.foreground
                accent: popup.accent
              }
            }

            TransportButton {
              id: miniPlayButton
              focusable: true
              anchors.centerIn: parent
              objectName: "miniPlayButton"
              glyphText: popup.playing || (root.pandora && (root.pandora.reconnecting || root.pandora.startingRadio)) ? "󰏤" : "󰐊"
              glyphSize: Math.min(controlSize * 0.72, Style.font.iconLarge * 1.44)
              controlSize: miniTransportRow.fit.play
              foreground: popup.foreground
              accent: popup.accent
              accentAlt: popup.volumeAccent
              primary: true
              ringed: true
              tooltipText: root.pandora && root.pandora.reconnecting ? "Cancel automatic resume"
                : popup.playing || (root.pandora && root.pandora.startingRadio) ? "Pause" : "Play"
              enabled: !!root.pandora && root.pandora.canTogglePlayback !== false
              onClicked: if (enabled) root.pandora.togglePlayback()
            }

            Row {
              visible: !popup.liveRadio
              anchors.left: miniPlayButton.right
              anchors.leftMargin: miniTransportRow.gap
              anchors.verticalCenter: parent.verticalCenter
              spacing: miniTransportRow.gap

              TransportButton {
                focusable: true
                controlSize: miniTransportRow.secondarySize
                glyphSize: Math.min(controlSize * 0.78, Style.font.icon * 1.52)
                anchors.verticalCenter: parent.verticalCenter
                objectName: "miniNextButton"
                glyphText: "󰒭"
                foreground: popup.foreground
                accent: popup.accent
                tooltipText: root.pandora && root.pandora.status && root.pandora.status.skipReason || "Skip forward"
                enabled: DesktopTransport.canSkip(root.pandora)
                onClicked: if (enabled) root.pandora.next()
              }

              TransportButton {
                objectName: "miniThumbUpButton"
                focusable: true
                controlSize: miniTransportRow.secondarySize
                glyphSize: Math.min(controlSize * 0.78, Style.font.icon * 1.52)
                anchors.verticalCenter: parent.verticalCenter
                glyphText: root.pandora && root.pandora.loved ? "󰔓" : "󰔔"
                foreground: root.pandora && root.pandora.loved ? Commons.Color.urgent : popup.muted
                accent: Commons.Color.urgent
                tooltipText: root.pandora && root.pandora.loved ? "Remove thumbs up" : "Thumbs up this song"
                enabled: DesktopTransport.canRate(root.pandora)
                onClicked: if (enabled) root.pandora.toggleLove()
              }
            }
          }

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Util.alpha(popup.foreground, 0.10)
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            TransportButton {
              focusable: true
              glyphText: miniVolume.value <= 0.001 ? "󰝟" : "󰕾"
              objectName: "miniMuteButton"
              controlSize: Style.space(36)
              glyphSize: Style.font.icon
              foreground: popup.volumeAccent
              accent: popup.volumeAccent
              enabled: popup.connected && !!(root.pandora && root.pandora.volumeSupported)
              tooltipText: miniVolume.value <= 0.001 ? "Unmute" : "Mute"
              onClicked: root.toggleMute()
            }

            PlaybackSlider {
              id: miniVolume
              objectName: "miniVolumeSlider"
              Layout.fillWidth: true
              Layout.preferredHeight: Style.space(36)
              Accessible.name: "Volume"
              activeFocusOnTab: true
              Keys.onLeftPressed: released(value - step)
              Keys.onRightPressed: function(event) {
                if (event.modifiers === Qt.NoModifier) released(value + step)
                else event.accepted = false
              }
              Rectangle {
                anchors.fill: parent
                radius: Style.space(5)
                color: "transparent"
                border.width: 1
                border.color: popup.foreground
                visible: miniVolume.activeFocus
              }
              bar: root.bar
              trackHeight: Style.space(5)
              knobSize: Style.space(16)
              trackColor: Util.alpha(popup.foreground, 0.16)
              fillColor: popup.volumeAccent
              knobColor: fillColor
              minimum: 0
              maximum: 1
              step: 0.05
              sourceValue: root.pandora ? root.pandora.volume : 0
              enabled: root.pandora && root.pandora.volumeSupported
              liveCommit: true
              onCommitted: function(value) { root.setVolumeValue(value) }
            }

            Text {
              Layout.preferredWidth: Style.space(33)
              textFormat: Text.PlainText
              text: root.pandora && !root.pandora.volumeSupported ? "—" : Math.round(Api.clampUnit(miniVolume.value) * 100) + "%"
              color: popup.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignRight
            }
          }
        }
      }
      }
      }
    }

  }
}
