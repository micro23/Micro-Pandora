import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.Commons as Commons
import "Api.js" as Api

Popup {
  id: root
  objectName: "pandoraStationHelp"
  required property var service
  signal stationAdded(string message)
  property bool allowBrowser: false
  property bool liveRadioAvailable: false
  property color ink: "#eeeeef"
  property color surface: "#1e232c"
  property color accent: "#a9c8ff"
  property string fontFamily: ""
  property Item returnFocus: null
  property bool website: false
  property bool launchFailed: false
  property string submitted: ""
  readonly property bool busy: !!(service && service.creatingStation)
  readonly property bool searching: !!(service && service.musicSearching)
  readonly property bool canSearch: !!(service && service.connected && query.text.trim() && !busy && !searching)
  readonly property bool currentSearch: !!(service && service.musicSearchQuery
    && service.musicSearchQuery === query.text.trim())
  readonly property var selection: results.currentIndex < 0 || !currentSearch
    ? null : service.musicSearchResults[results.currentIndex]
  readonly property bool canCreate: !!(selection && selection.musicId && !busy && !searching && service.connected)
  readonly property color muted: Qt.tint(ink, Commons.Util.alpha(surface, 0.28))

  function present(item, initialQuery) {
    if (visible || !service) return
    returnFocus = item
    website = false
    launchFailed = false
    submitted = service.creatingMusicId
    if (!busy) service.clearMusicSearch()
    query.text = busy ? service.musicSearchQuery : initialQuery || ""
    open()
  }

  function search() {
    if (!canSearch) return
    Qt.inputMethod.hide()
    submitted = ""
    results.chosenId = ""
    service.searchPandoraMusic(query.text)
  }

  function addStation(play) {
    if (!canCreate) return
    Qt.inputMethod.hide()
    submitted = selection.musicId
    service.createPandoraStation(submitted, play)
  }

  function openPandora() {
    if (!visible || !website || !allowBrowser) return
    if (Qt.openUrlExternally("https://www.pandora.com/")) close()
    else launchFailed = true
  }

  Connections {
    target: root.service
    function onStationCreated() {
      if (root.submitted) root.stationAdded(root.service.musicSearchMessage)
      root.submitted = ""
      if (root.visible) root.close()
    }
    function onConnectedChanged() { if (root.visible && !root.service.connected) root.close() }
  }

  parent: Overlay.overlay
  readonly property real keyboard: Qt.inputMethod.visible ? Qt.inputMethod.keyboardRectangle.height : 0
  readonly property real room: parent ? parent.height - keyboard : 600
  width: Math.min(510, (parent ? parent.width : 460) - 24)
  height: Math.min(Math.max(212, room - 28), body.implicitHeight + 2 * padding)
  x: parent ? (parent.width - width) / 2 : 0
  y: Math.max(8, (room - height) / 2)
  padding: room < 380 ? 10 : width < 380 ? 14 : 20
  modal: true
  focus: true
  closePolicy: Popup.CloseOnEscape
  onOpened: {
    query.forceActiveFocus()
    query.selectAll()
  }
  onClosed: {
    if (service && !busy) service.clearMusicSearch()
    if (returnFocus && returnFocus.visible && returnFocus.enabled) returnFocus.forceActiveFocus()
    returnFocus = null
  }

  background: Rectangle {
    radius: 18
    color: root.surface
    border.color: Commons.Util.alpha(root.accent, 0.34)
  }

  component ActionButton: Button {
    id: control
    property bool primary: false
    Layout.preferredHeight: 44
    horizontalPadding: 12
    opacity: enabled ? 1 : 0.5
    contentItem: Text {
      text: control.text
      textFormat: Text.PlainText
      color: control.primary ? root.surface : root.ink
      font.family: root.fontFamily
      font.pixelSize: 15
      font.weight: Font.DemiBold
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
      radius: 10
      color: control.primary ? root.accent : Commons.Util.alpha(root.ink, control.hovered ? 0.15 : 0.08)
      opacity: control.down ? 0.72 : 1
      border.width: control.visualFocus ? 2 : 0
      border.color: root.ink
    }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
  }

  contentItem: ColumnLayout {
    id: body
    Accessible.role: Accessible.Dialog
    Accessible.name: root.liveRadioAvailable ? "Add a Pandora or live radio station" : "Add a Pandora station"
    spacing: root.room < 380 ? 6 : 12
    RowLayout {
      Layout.fillWidth: true
      Text {
        Layout.fillWidth: true
        text: "Add station"
        textFormat: Text.PlainText
        color: root.ink
        font.family: root.fontFamily
        font.pixelSize: 22
        font.weight: Font.DemiBold
      }
      ActionButton {
        objectName: "pandoraStationDismiss"
        text: root.busy ? "Close" : "Cancel"
        onClicked: root.close()
      }
    }

    RowLayout {
      visible: !root.website
      Layout.fillWidth: true
      spacing: 8
      TextField {
        id: query
        objectName: "pandoraStationQuery"
        Layout.fillWidth: true
        Layout.minimumWidth: 1
        Layout.preferredHeight: 46
        maximumLength: 128
        enabled: !root.busy
        placeholderText: root.liveRadioAvailable ? "Artist, song or radio station" : "Artist, song or genre"
        Accessible.name: root.liveRadioAvailable ? "Search by artist, song, genre or radio station" : "Search Pandora by artist, song or genre"
        placeholderTextColor: root.muted
        color: root.ink
        selectionColor: Commons.Util.alpha(root.accent, 0.42)
        selectedTextColor: root.ink
        font.family: root.fontFamily
        font.pixelSize: 16
        leftPadding: 12
        rightPadding: 12
        selectByMouse: true
        background: Rectangle {
          radius: 10
          color: Commons.Util.alpha(root.ink, 0.06)
          border.color: query.activeFocus ? root.accent : Commons.Util.alpha(root.ink, 0.25)
        }
        onTextEdited: if (text.trim() !== root.service.musicSearchQuery) root.service.clearMusicSearch()
        onAccepted: root.search()
        Keys.onDownPressed: if (results.count) results.forceActiveFocus()
      }
      ActionButton {
        objectName: "pandoraStationSearch"
        text: "Search"
        enabled: root.canSearch
        onClicked: root.search()
      }
    }

    Text {
      objectName: "pandoraStationStatus"
      Layout.fillWidth: true
      visible: !root.website
      textFormat: Text.PlainText
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: 15
      wrapMode: Text.Wrap
      text: root.busy ? "Adding station…" : root.searching ? (root.liveRadioAvailable ? "Searching…" : "Searching Pandora…")
        : !root.currentSearch && root.liveRadioAvailable ? "Search Pandora or find live radio by call sign, city or frequency."
        : !root.currentSearch ? "Search Pandora to start a new station."
        : root.service.musicSearchError || (root.selection && root.selection.musicId === root.submitted && root.service.createStationError)
          || (results.count ? "Choose a result to add a station." : "No matches. Try a different artist, song or genre.")
    }

    ListView {
      id: results
      objectName: "pandoraStationResults"
      visible: !root.website && count > 0
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.preferredHeight: Math.min(5, count) * 64
      Layout.minimumHeight: 0
      enabled: !root.busy
      clip: true
      spacing: 4
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar {}
      model: root.currentSearch ? root.service.musicSearchResults : []
      // Pandora results can arrive after live matches. Preserve the exact
      // selected station when they do, including after focus moves to Add.
      property string chosenId: ""
      function choose(index) {
        if (index < 0 || index >= count) return
        currentIndex = index
        chosenId = model[index].musicId
        positionViewAtIndex(index, ListView.Contain)
      }
      onModelChanged: {
        if (!model.length) return
        const index = chosenId ? model.findIndex(row => row.musicId === chosenId) : 0
        currentIndex = Math.max(0, index)
        if (index > 0) positionViewAtIndex(index, ListView.Contain)
      }
      Keys.onUpPressed: {
        if (currentIndex <= 0) query.forceActiveFocus()
        else choose(currentIndex - 1)
      }
      Keys.onDownPressed: choose(currentIndex + 1)
      Keys.onReturnPressed: saveButton.forceActiveFocus()
      Keys.onEnterPressed: saveButton.forceActiveFocus()
      delegate: ItemDelegate {
        id: row
        required property var modelData
        required property int index
        objectName: "pandoraStationResult" + index
        width: results.width - 10
        height: Math.max(60, contentItem.implicitHeight + 16)
        padding: 8
        readonly property bool selected: results.currentIndex === index
        readonly property string kind: modelData.type === "artist" ? "Artist" : modelData.type === "song" ? "Song"
          : modelData.type === "genre" ? "Genre" : modelData.type === "live" ? Api.stationScope(modelData) : "Station"
        Accessible.name: modelData.title + ", " + detail.text
        Accessible.selected: selected
        focusPolicy: Qt.NoFocus
        onClicked: {
          results.choose(index)
          results.forceActiveFocus()
          Qt.inputMethod.hide()
        }
        background: Rectangle {
          radius: 10
          color: Commons.Util.alpha(root.accent, row.selected ? 0.18 : row.hovered ? 0.11 : 0.04)
          border.color: row.selected ? root.accent : "transparent"
          border.width: results.activeFocus && row.selected ? 2 : 1
        }
        contentItem: RowLayout {
          spacing: 10
          StationCover {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            tone: root.accent
            stationKey: row.modelData.type === "live" ? row.modelData.musicId : ""
            broadcastBadge: Api.broadcastBadge(row.modelData)
            cachedThumbnail: row.modelData.cachedThumbnail || (stationKey && root.service.savedStationCover
              ? root.service.savedStationCover(stationKey, true) : "")
            decodeSize: 128
            thumbnail: row.modelData.thumbnail || ""
            cardSurface: Qt.tint(root.surface, row.background.color)
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
              Layout.fillWidth: true
              text: row.modelData.title
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              color: root.ink
              font.family: root.fontFamily
              font.pixelSize: 16
              font.weight: Font.DemiBold
            }
            Text {
              id: detail
              Layout.fillWidth: true
              text: row.kind + (row.modelData.subtitle ? " · " + row.modelData.subtitle : "")
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: 13
            }
          }
          Rectangle {
            Layout.preferredWidth: 16
            Layout.preferredHeight: 16
            radius: 8
            color: "transparent"
            border.color: row.selected ? root.accent : root.muted
            Rectangle {
              visible: row.selected
              anchors.centerIn: parent
              width: 10
              height: 10
              radius: 5
              color: root.accent
            }
          }
        }
      }
    }

    Text {
      Layout.fillWidth: true
      objectName: "pandoraStationHelpMessage"
      visible: root.website
      text: root.launchFailed ? "Your browser didn’t open. Visit www.pandora.com in your browser instead."
        : root.allowBrowser ? "This will open the Pandora website. Add stations there using the same account."
        : "To add a station, visit www.pandora.com in your browser and use the same Pandora account."
      textFormat: Text.PlainText
      color: root.ink
      font.family: root.fontFamily
      font.pixelSize: 16
      wrapMode: Text.WordWrap
    }
    RowLayout {
      Layout.fillWidth: true
      spacing: 8
      ActionButton {
        objectName: "pandoraStationFallback"
        visible: !root.website
        enabled: !root.busy
        text: root.width < 396 ? "Help" : "Website help"
        Accessible.name: "Get help adding a station on the Pandora website"
        onClicked: {
          root.website = true
          Qt.inputMethod.hide()
          back.forceActiveFocus()
        }
      }
      ActionButton {
        id: back
        objectName: "pandoraStationBack"
        visible: root.website
        text: "Back"
        onClicked: {
          root.website = false
          query.forceActiveFocus()
        }
      }
      Item { Layout.fillWidth: true }
      ActionButton {
        objectName: "pandoraStationOpenBrowser"
        visible: root.website && root.allowBrowser
        primary: true
        text: "Open Pandora"
        onClicked: root.openPandora()
      }
      ActionButton {
        id: saveButton
        objectName: "pandoraStationSave"
        visible: !root.website
        enabled: root.canCreate
        primary: true
        text: "Add"
        Accessible.description: "Save this station without changing playback"
        onClicked: root.addStation(false)
      }
      ActionButton {
        objectName: "pandoraStationCreate"
        visible: !root.website
        enabled: root.canCreate
        text: "Add & play"
        onClicked: root.addStation(true)
      }
    }
  }
}
