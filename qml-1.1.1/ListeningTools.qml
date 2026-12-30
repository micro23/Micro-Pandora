import QtQuick
import QtQuick.Controls as C
import QtQuick.Layouts

C.Popup {
  id: tools
  objectName: "listeningTools"
  required property var playerService
  readonly property var modelState: playerService?.listening ?? null
  readonly property var prefs: modelState?.preferences ?? null
  readonly property string home: "Listening tools"
  property string page: home
  property real now: Date.now()
  readonly property double deadline: playerService?.status.sleepUntil || 0
  onDeadlineChanged: now = Date.now()
  readonly property int minutes: Math.max(0, Math.ceil((deadline - now) / 60000))
  readonly property bool light: playerService?.themeMode === "light"
  readonly property color ink: light ? "#15202d" : "#f5f7fc"
  readonly property color muted: light ? "#455367" : "#bccadd"
  readonly property color accent: light ? "#005c5a" : "#8de6d4"
  readonly property color surface: light ? "#f7f9fc" : "#121923"
  readonly property bool focusedView: page === "Lyrics" || page === "Minimal player"
  parent: C.Overlay.overlay
  modal: true
  focus: true
  padding: width < 360 ? 12 : 20
  width: Math.min(580, parent ? parent.width - 12 : 0)
  height: Math.max(0, Math.min(page === home && !playerService?.hasMedia ? (width < 440 ? 690 : 650) : 760,
    parent ? parent.height - (parent.height < 500 ? 28 : 96) : 0))
  x: parent ? (parent.width - width) / 2 : 0
  y: parent ? (parent.height - height) / 2 : 0
  background: Rectangle { radius: 22; color: tools.surface }
  C.Overlay.modal: Rectangle { color: "#99030911" }
  closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
  onClosed: page = home
  onVisibleChanged: syncLyrics()
  onPageChanged: syncLyrics()
  function syncLyrics() {
    if (modelState) modelState.readingLyrics = visible && page === "Lyrics"
  }
  Component.onDestruction: if (modelState && visible) modelState.readingLyrics = false
  Connections {
    target: tools.modelState
    function onRequested(page) {
      tools.now = Date.now()
      tools.page = page
      tools.open()
    }
    function onScopeChanged() { tools.close() }
  }
  Timer {
    running: tools.visible && !!tools.playerService?.status.sleepUntil
    interval: 10000
    repeat: true
    onTriggered: tools.now = Date.now()
  }

  component Copy: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: tools.muted
    font.pointSize: 12
    lineHeight: 1.15
  }
  component Action: C.Button {
    id: button
    property bool chosen: false
    Layout.fillWidth: true
    implicitHeight: Math.max(44, implicitContentHeight + 20)
    padding: 10
    focusPolicy: Qt.StrongFocus
    Accessible.name: text
    Accessible.selected: chosen
    Accessible.description: enabled ? "" : "Unavailable"
    opacity: enabled ? 1 : 0.72
    background: Rectangle {
      color: button.down ? Qt.alpha(tools.accent, 0.28) : button.chosen
        ? Qt.alpha(tools.accent, 0.16) : Qt.alpha(tools.ink, button.hovered ? 0.12 : 0.07)
      border.width: button.visualFocus ? 3 : button.chosen ? 1 : 0
      border.color: tools.accent
      radius: 12
    }
    contentItem: Text {
      text: button.text
      textFormat: Text.PlainText
      font.pointSize: 12
      font.weight: button.chosen ? Font.DemiBold : Font.Medium
      color: button.chosen ? tools.accent : tools.ink
      wrapMode: Text.Wrap
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
  }
  component Field: C.TextField {
    Layout.fillWidth: true
    implicitHeight: Math.max(46, contentHeight + 20)
    padding: 10
    color: tools.ink
    placeholderTextColor: tools.muted
    font.pointSize: 12
    Accessible.name: placeholderText
    maximumLength: 60
    background: Rectangle {
      color: "transparent"
      radius: 10
      border.color: parent.activeFocus ? tools.accent : tools.muted
    }
  }
  component PageScroll: C.ScrollView {
    id: scroll
    contentWidth: availableWidth
    C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff
    clip: true
  }
  component Transport: RowLayout {
    Action {
      objectName: "toolsPlayPause"
      text: tools.playerService.playing || tools.playerService.reconnecting ? "Pause" : "Play"
      enabled: tools.playerService.hasMedia
      onClicked: tools.playerService.togglePlayback()
    }
    Action {
      text: "Next"
      enabled: tools.playerService.canGoNext
      onClicked: tools.playerService.next()
    }
  }
  contentItem: ColumnLayout {
    spacing: 12
    RowLayout {
      Action {
        visible: tools.page !== tools.home
        Layout.fillWidth: false
        text: "Back"
        onClicked: tools.page = tools.home
      }
      Copy {
        text: tools.page
        color: tools.ink
        font.pointSize: 16
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
      }
      Action {
        objectName: "toolsClose"
        Layout.fillWidth: false
        text: "Done"
        onClicked: tools.close()
      }
    }
    Loader {
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.minimumHeight: 0
      active: tools.visible && !!tools.modelState
      sourceComponent: tools.page === tools.home ? menu : tools.page === "Recently played" ? recent
        : tools.page === "Stations" ? library : tools.page === "Lyrics" ? lyrics
        : tools.page === "Minimal player" ? minimal : tools.page === "Visualizers" ? effects
        : tools.page === "Music queue" ? musicQueue : preferences
    }
    Loader {
      Layout.fillWidth: true
      active: tools.visible && tools.focusedView && !!tools.playerService
      visible: active
      sourceComponent: Transport {}
    }
  }
  Component {
    id: menu
    PageScroll {
      ColumnLayout {
        width: parent.width
        spacing: 10
        RowLayout {
          visible: tools.playerService.hasMedia
          spacing: 12
          Image {
            Layout.preferredWidth: 58
            Layout.preferredHeight: 58
            source: tools.playerService.artUrl
            fillMode: Image.PreserveAspectFit
            visible: status === Image.Ready
            asynchronous: true
            sourceSize: Qt.size(160, 160)
          }
          ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Copy {
              color: tools.ink
              font.bold: true
              text: tools.playerService.radioTitle || tools.playerService.title
            }
            Copy { text: tools.playerService.radioArtist || tools.playerService.artist }
          }
          Action {
            Layout.fillWidth: false
            text: tools.playerService.playing || tools.playerService.reconnecting ? "Pause" : "Play"
            onClicked: tools.playerService.togglePlayback()
          }
        }
        Copy {
          objectName: "timerStatus"
          text: tools.minutes ? "Sleep timer · " + tools.minutes + " min left" : "Sleep timer"
          font.bold: true
          color: tools.accent
        }
        GridLayout {
          Layout.fillWidth: true
          columns: width >= 400 ? 4 : 2
          Repeater {
            model: [15, 30, 60, 90]
            Action {
              required property int modelData
              objectName: "sleep" + modelData
              text: modelData + " min"
              enabled: tools.playerService.connected
              onClicked: { tools.now = Date.now(); tools.modelState.sleep(modelData) }
            }
          }
        }
        Action {
          visible: !!tools.playerService.status.sleepUntil
          text: "Cancel timer"
          onClicked: tools.modelState.sleep(0)
        }
        Copy {
          text: "Playback and library"
          color: tools.accent
          font.bold: true
          Layout.topMargin: 6
        }
        Repeater {
          model: ["Minimal player", "Lyrics", "Recently played", "Stations", "Music queue", "Visualizers", "Preferences & diagnostics"]
          Action {
            id: menuAction
            required property string modelData
            text: modelData
            contentItem: RowLayout {
              Copy {
                color: tools.ink
                text: menuAction.text
                font.weight: Font.Medium
              }
              Copy {
                Layout.fillWidth: false
                color: tools.muted
                text: "›"
                font.pointSize: 15
              }
            }
            objectName: "open" + modelData.replace(/ /g, "")
            visible: modelData !== "Music queue" || tools.playerService.personalActive
            enabled: modelData === "Music queue" || modelData === "Visualizers" || modelData === "Preferences & diagnostics"
              || (modelData === "Stations" ? tools.playerService.connected
              : modelData === "Recently played" ? tools.modelState.recent.length > 0 : tools.playerService.hasMedia)
            onClicked: tools.page = modelData
          }
        }
      }
    }
  }
  Component {
    id: minimal
    PageScroll {
      ColumnLayout {
        width: parent.width
        spacing: 14
        Image {
          Layout.alignment: Qt.AlignHCenter
          Layout.preferredWidth: Math.min(300, parent.width * 0.78, tools.height * 0.37)
          Layout.preferredHeight: Layout.preferredWidth
          source: tools.playerService.artUrl
          asynchronous: true
          fillMode: Image.PreserveAspectFit
          visible: status === Image.Ready
        }
        Copy {
          text: tools.playerService.radioTitle || tools.playerService.title
          color: tools.ink
          font.pointSize: 19
          font.bold: true
          horizontalAlignment: Text.AlignHCenter
        }
        Copy {
          text: [tools.playerService.radioArtist || tools.playerService.artist, tools.playerService.album,
                 tools.playerService.stationName].filter(Boolean).join("\n")
          horizontalAlignment: Text.AlignHCenter
        }
      }
    }
  }
  Component {
    id: lyrics
    ColumnLayout {
      PageScroll {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(lyricTitle.implicitHeight, Math.max(36, tools.height * 0.13))
        Copy {
          id: lyricTitle
          width: parent.width
          text: tools.playerService.radioTitle || tools.playerService.title
          color: tools.accent
        }
      }
      Copy {
        visible: !lines.count
        text: !tools.playerService.lyricsOn ? "Lyrics are turned off." :
          tools.playerService.lyricState === "loading" ? "Finding lyrics…" : "No lyrics available for this track."
      }
      Action {
        visible: !tools.playerService.lyricsOn
        text: "Enable lyrics"
        onClicked: tools.playerService.lyricsOn = true
      }
      Copy {
        visible: !!lines.count
        text: tools.playerService.liveRadio ? "Live radio · scroll to read" : "Synced lyrics · adjust timing below"
      }
      LyricReader {
        id: lines
        objectName: "lyricReader"
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.minimumHeight: 0
        model: tools.playerService.lyricLines
        position: tools.playerService.lyricPositionSeconds + tools.playerService.lyricsOffsetSeconds
        playing: tools.playerService.playing && !tools.playerService.reconnecting
        live: tools.playerService.liveRadio
        ink: tools.ink
        accent: tools.accent
      }
      Action {
        text: "Follow current line"
        visible: lines.count > 0 && !lines.live && !lines.following
        onClicked: lines.resume()
      }
      RowLayout {
        visible: !!lines.count && !tools.playerService.liveRadio
        Action { text: "Earlier"; onClicked: tools.playerService.nudgeLyricsOffset(0.25) }
        Action {
          text: tools.playerService.lyricsOffsetSeconds.toFixed(2) + " s"
          Accessible.name: "Reset lyric timing"
          onClicked: tools.playerService.setLyricsOffset(0)
        }
        Action { text: "Later"; onClicked: tools.playerService.nudgeLyricsOffset(-0.25) }
      }
    }
  }
  Component {
    id: recent
    ColumnLayout {
      Copy { text: "Last 25 songs in this session. Select a song to open its station." }
      ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        model: tools.modelState.recent
        clip: true
        spacing: 6
        delegate: Action {
          required property var modelData
          width: ListView.view.width
          text: [modelData.title, modelData.artist, modelData.station].filter(Boolean).join("\n")
          enabled: tools.playerService.stations.some(s => s.path === modelData.path)
          onClicked: { tools.playerService.activateStation(modelData.path); tools.close() }
        }
      }
      Action {
        text: "Clear history"
        enabled: tools.modelState.recent.length > 0
        onClicked: tools.modelState.recent = []
      }
    }
  }
  Component {
    id: effects
    PageScroll {
      ColumnLayout {
        width: parent.width
        spacing: 10
        Copy { text: "Audio response"; color: tools.accent; font.bold: true }
        RowLayout {
          Repeater {
            model: [0.65, 1, 1.5]
            Action {
              required property real modelData
              required property int index
              text: ["Soft", "Normal", "Bold"][index]
              chosen: Math.abs(tools.prefs.visualIntensity - modelData) < 0.01
              Accessible.checkable: true
              Accessible.checked: chosen
              onClicked: tools.prefs.visualIntensity = modelData
            }
          }
        }
        Copy { text: "Favorites for Random"; color: tools.accent; font.bold: true }
        Copy { text: "Choose the effects to shuffle. With no favorites, all seven play." }
        GridLayout {
          Layout.fillWidth: true
          columns: 2
          Repeater {
            model: ["Spectrum", "Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism"]
            Action {
              required property string modelData
              required property int index
              readonly property string key: String(index < 3 ? index : index + 1)
              readonly property var selectedKeys: tools.prefs.favoriteEffects.split(",").filter(Boolean)
              chosen: selectedKeys.includes(key)
              text: (chosen ? "✓ " : "") + modelData
              Accessible.checkable: true
              Accessible.checked: chosen
              objectName: "favorite" + modelData
              onClicked: tools.prefs.favoriteEffects = (chosen ? selectedKeys.filter(k => k !== key)
                : selectedKeys.concat([key])).join(",")
            }
          }
        }
      }
    }
  }
  Component {
    id: library
    ColumnLayout {
      id: organizer
      property string group: ""
      property bool editing: false
      readonly property var selection: tools.modelState.collections.find(g => g.name === group)
      readonly property var rows: tools.playerService.orderedStations
      readonly property var members: new Set(selection?.paths || [])
      readonly property int boundary: tools.playerService.pinnedStations.length
      Copy {
        text: !tools.modelState.scope ? "Move stations within their pinned or unpinned group."
          : organizer.editing ? "Select stations to add or remove them." : "Choose a collection or create one below."
      }
      C.ComboBox {
        id: groups
        background: Rectangle {
          radius: 10
          color: Qt.alpha(tools.accent, 0.12)
          border.color: groups.visualFocus ? tools.accent : "transparent"
        }
        indicator: Text {
          anchors.right: parent.right
          anchors.rightMargin: 12
          anchors.verticalCenter: parent.verticalCenter
          color: tools.accent
          text: "▾"
        }
        contentItem: Copy {
          leftPadding: 8
          rightPadding: 24
          color: tools.ink
          text: groups.displayText
          verticalAlignment: Text.AlignVCenter
        }
        visible: !!tools.modelState.scope
        Layout.fillWidth: true
        implicitHeight: Math.max(44, implicitContentHeight + 12)
        Accessible.name: "Collection"
        model: ["All stations"].concat(tools.modelState.collections.map(g => g.name))
        currentIndex: organizer.group ? model.indexOf(organizer.group) : 0
        onActivated: index => { organizer.group = index ? model[index] : ""; organizer.editing = false }
      }
      RowLayout {
        visible: !organizer.selection && !!tools.modelState.scope
        Field { id: name; placeholderText: "Collection name"; Layout.minimumWidth: 0 }
        Action {
          text: "Create"
          Layout.fillWidth: false
          enabled: name.text.trim() !== "" && name.text.trim().toLowerCase() !== "all stations"
            && !tools.modelState.collections.some(g => g.name.toLowerCase() === name.text.trim().toLowerCase())
          onClicked: {
            if (tools.modelState.createCollection(name.text)) {
              organizer.group = name.text.trim()
              organizer.editing = true
              name.clear()
            }
          }
        }
      }
      RowLayout {
        visible: !!organizer.selection
        Action {
          text: organizer.editing ? "Show collection" : "Edit collection"
          onClicked: organizer.editing = !organizer.editing
        }
        Action {
          visible: organizer.editing
          text: "Delete collection"
          onClicked: confirm.open()
          C.Dialog {
            id: confirm
            modal: true
            parent: C.Overlay.overlay
            anchors.centerIn: parent
            title: "Delete collection?"
            standardButtons: C.Dialog.Cancel | C.Dialog.Ok
            onAccepted: {
              tools.modelState.saveCollections(tools.modelState.collections.filter(g => g.name !== organizer.group))
              organizer.group = ""
              organizer.editing = false
            }
          }
        }
      }
      Action {
        objectName: "showCurrentStation"
        text: "Show current station"
        visible: !organizer.editing && !!tools.playerService.stationPath
          && organizer.rows.some(row => row.path === tools.playerService.stationPath)
        onClicked: {
          const path = tools.playerService.stationPath
          if (organizer.selection && !organizer.members.has(path)) organizer.group = ""
          stationList.forceLayout()
          // Resolve against the current model after a collection or order change.
          const target = stationList.model.findIndex(row => row.path === path)
          if (target < 0) return
          stationList.currentIndex = target
          stationList.positionViewAtIndex(target, ListView.Center)
          stationList.currentItem?.focusStation()
        }
      }
      ListView {
        id: stationList
        objectName: "organizedStationList"
        currentIndex: -1
        keyNavigationEnabled: false
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        spacing: 8
        clip: true
        model: organizer.selection && !organizer.editing
          ? organizer.rows.filter(s => organizer.members.has(s.path)) : organizer.rows
        Copy {
          visible: !stationList.count
          width: parent.width
          text: organizer.selection ? "Edit this collection to add a station."
            : tools.playerService.status.stationRefreshActive ? "Loading stations…"
            : tools.playerService.status.stationsPending ? "Waiting for the station library."
            : "No saved stations."
        }
        delegate: RowLayout {
          required property var modelData
          required property int index
          readonly property bool included: organizer.members.has(modelData.path)
          function focusStation() { stationAction.forceActiveFocus(Qt.ShortcutFocusReason) }
          width: ListView.view.width
          Action {
            id: stationAction
            Layout.minimumWidth: 0
            chosen: organizer.editing ? parent.included : parent.modelData.path === tools.playerService.stationPath
            text: (organizer.editing ? (parent.included ? "Remove · " : "Add · ") :
              (chosen ? "Current · " : "") + (parent.modelData.path.startsWith("FM:") ? "Live · " : ""))
              + parent.modelData.name
            onClicked: {
              if (organizer.editing) tools.modelState.toggleMember(organizer.group, parent.modelData.path)
              else { tools.playerService.activateStation(parent.modelData.path); tools.close() }
            }
          }
          Action {
            visible: !organizer.selection
            Layout.fillWidth: false
            Layout.preferredWidth: 44
            text: "↑"
            Accessible.name: "Move " + parent.modelData.name + " up"
            enabled: parent.index > 0 && parent.index !== organizer.boundary
            onClicked: tools.modelState.move(parent.modelData.path, -1)
          }
          Action {
            visible: !organizer.selection
            Layout.fillWidth: false
            Layout.preferredWidth: 44
            text: "↓"
            Accessible.name: "Move " + parent.modelData.name + " down"
            enabled: parent.index + 1 < stationList.count && parent.index + 1 !== organizer.boundary
            onClicked: tools.modelState.move(parent.modelData.path, 1)
          }
        }
      }
    }
  }
  Component {
    id: musicQueue
    ColumnLayout {
      id: browser
      property bool allLocal: false
      RowLayout {
        Action {
          text: "Queue"
          chosen: !browser.allLocal
          onClicked: browser.allLocal = false
        }
        Action {
          objectName: "browseLocal"
          text: tools.playerService.status.indexBusy ? "Reading…" : chosen ? "Refresh local files" : "All local files"
          chosen: browser.allLocal
          enabled: !tools.playerService.status.indexBusy
          onClicked: {
            browser.allLocal = true
            tools.playerService.nativeBackend.send("music-browse", null)
          }
        }
      }
      Copy {
        visible: browser.allLocal
        text: "Picked files and folders · up to 10,000 songs. Search by file name or available tags."
          + (tools.playerService.status.indexSkipped ? " Some sources are unavailable." : "")
      }
      Field { id: query; objectName: "localMusicSearch"; placeholderText: "Search songs, artists, albums or folders" }
      ListView {
        id: tracks
        objectName: "localMusicResults"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        readonly property var terms: query.text.trim().toLowerCase().split(/\s+/)
        readonly property var rows: browser.allLocal ? tools.modelState.localMusic : tools.modelState.queue
        // Normalize once per catalog change instead of once per keystroke.
        readonly property var labels: rows.map(row => row.label.toLowerCase())
        model: !query.text.trim() ? rows : rows.filter((row, index) => {
          const label = labels[index]
          return terms.every(term => label.includes(term))
        })
        delegate: Action {
          required property var modelData
          width: ListView.view.width
          text: modelData.label
          chosen: !browser.allLocal && modelData.index === tools.playerService.status.musicIndex
          onClicked: browser.allLocal ? tools.playerService.nativeBackend.send("music-local",
            {index: modelData.index, catalog: tools.playerService.status.localIndexId})
            : tools.playerService.nativeBackend.send("music-index",
              {index: modelData.index, queue: tools.playerService.status.queueId})
        }
        Copy {
          visible: !tracks.count
          text: browser.allLocal && tools.playerService.status.indexBusy ? "Reading local music…"
            : query.text.trim() ? "No matching tracks." : browser.allLocal ? "No local files found." : "Choose a source or browse local files."
        }
      }
    }
  }
  Component {
    id: preferences
    PageScroll {
      ColumnLayout {
        width: parent.width
        spacing: 12
        Copy { text: "Local radio"; font.bold: true; color: tools.accent }
        Copy { text: "Use a city or region when browsing Local. Leave blank for the default directory." }
        Field { id: region; objectName: "radioRegion"; placeholderText: "City or region"; text: tools.prefs.localRegion }
        Action {
          objectName: "saveRegion"
          text: "Save region"
          enabled: region.text.trim() !== tools.prefs.localRegion
          onClicked: tools.prefs.localRegion = region.text.trim()
        }
        Action {
          visible: tools.playerService.themeMode !== undefined
          text: "Automatic theme · " + (chosen ? "On" : "Off")
          chosen: tools.prefs.scheduledTheme
          Accessible.checkable: true
          Accessible.checked: chosen
          onClicked: tools.modelState.schedule(!chosen)
        }
        Copy { visible: tools.playerService.themeMode !== undefined; text: "Light from 7 am to 7 pm, dark overnight." }
        Copy { text: "Playback diagnostics"; font.bold: true; color: tools.accent }
        Copy {
          id: diagnostics
          objectName: "playbackDiagnostics"
          readonly property var snapshot: tools.playerService.status
          property string details: ""
          function refresh() {
            if (typeof AppPlatform !== "undefined" && AppPlatform.playbackDetails)
              details = AppPlatform.playbackDetails(tools.parent.Window.window)
          }
          Component.onCompleted: refresh()
          Timer {
            interval: 1000
            repeat: true
            running: tools.visible && diagnostics.visible && Qt.application.state === Qt.ApplicationActive
              && tools.page === "Preferences & diagnostics"
            onTriggered: diagnostics.refresh()
          }
          text: ["Micro-Pandora " + (typeof AppInstalledVersion !== "undefined" && AppInstalledVersion
              ? AppInstalledVersion : tools.playerService.manifest?.version || ""),
            tools.modelState.playbackState,
            details,
            tools.modelState.lastFrameRate ? "Last visualizer sample · " + tools.modelState.lastFrameRate : "",
            tools.playerService.personalActive ? "Personal Library" : snapshot.connected ? "Signed in" : "Signed out",
            tools.modelState.lastStartMs > 0 ? "Last start · " + tools.modelState.lastStartMs + " ms" : "",
            tools.modelState.failures.length ? "Recent issues · " + tools.modelState.failures.join(", ") : "",
            tools.modelState.updateStatus,
            snapshot.sourceKbps ? (snapshot.sourceKbpsEstimated ? "About " : "") + snapshot.sourceKbps + " kbps" : "",
            "Longest decoder gap · " + (snapshot.decoderGapMs || 0) + " ms",
            "Saved stations · " + tools.playerService.stations.length].filter(Boolean).join("\n")
        }
        Action {
          text: tools.playerService.updater?.busy ? "Checking…" : "Check for updates"
          visible: !!tools.playerService.updater?.currentVersion && !tools.playerService.updater?.iosManualUpdates
          enabled: !tools.playerService.updater?.busy && !tools.playerService.updater?.installing
          onClicked: tools.playerService.updater.check(true)
        }
        Copy { text: "Account and privacy"; font.bold: true; color: tools.accent }
        Copy { text: "Listening history stays on this device. Clearing it keeps your stations and pins." }
        Action {
          text: "Clear listening history"
          onClicked: {
            tools.modelState.recent = []
            tools.modelState.failures = []
            tools.modelState.clearStationHistory()
            cleared.text = "Listening history cleared."
          }
        }
        Action {
          text: "Clear cached station artwork"
          visible: !!tools.playerService.status.hasStationCache && !tools.playerService.personalActive
          onClicked: {
            if (tools.playerService.nativeBackend.send("clear-station-cache", null))
              cleared.text = "Requested station artwork cleanup."
          }
        }
        Copy { id: cleared; visible: text !== ""; color: tools.accent }
        Copy {
          visible: !!tools.playerService.status.hasStationCache && !tools.playerService.personalActive
          text: "Station artwork can download again when the library refreshes."
        }
      }
    }
  }
}
