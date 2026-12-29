import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "Api.js" as Api

Item {
  id: manager
  required property var panel
  readonly property bool compact: width < Style.space(500)
  readonly property var service: panel.service
  StationEditState {
    id: edits
    owner: manager.service?.listening?.scope || ""
    onOwnerChanged: if (draft) draft.clear()
  }
  readonly property alias target: edits.target
  readonly property alias removing: edits.removing
  property alias checkedRows: edits.checkedRows
  readonly property alias pending: edits.pending
  readonly property bool hasRadio: pending.some(row => !!row.live)
  readonly property bool mixed: hasRadio && pending.some(row => !row.live)
  function toggle(station) { edits.toggle(station) }
  readonly property bool busy: !!service && service.editBusy
  readonly property color warning: panel.foreground.hslLightness > 0.5 ? "#ff969e" : "#aa2533"

  function cancel() {
    if (busy) return
    edits.cancel()
    draft.clear()
    if (service) service.editError = ""
  }
  function begin(station, remove, batch) {
    if (busy) return
    service.editError = ""
    edits.begin(station, remove, batch)
    draft.text = station.name
    if (!remove) {
      draft.forceActiveFocus()
      draft.selectAll()
    }
  }
  function submit() {
    if (!target || busy || !confirm.enabled) return
    service.editStation(target, removing ? "remove" : "rename", removing ? "" : draft.text.trim())
  }
  onVisibleChanged: if (!visible) {
    cancel()
    checkedRows = []
  }
  Connections {
    target: manager.service
    function onStationEdited() {
      const next = edits.acknowledge()
      if (next) manager.service.editStation(next, "remove", "")
      else draft.clear()
    }
    function onConnectedChanged() {
      if (!manager.service.connected) {
        edits.clear()
        draft.clear()
      }
    }
  }

  component Action: PlayerButton {
    property bool destructive: false
    fontFamily: manager.panel.displayFamily
    fontSize: Style.font.title
    foreground: destructive ? manager.warning : manager.panel.foreground
    accent: destructive ? manager.warning : manager.panel.accentAlt
    color: Util.alpha(accent, hot ? 0.28 : 0.11)
    horizontalPadding: Style.space(13)
    radius: Style.space(9)
    opacity: enabled ? 1 : 0.5
    Layout.preferredHeight: Style.space(manager.compact ? 44 : 36)
  }

  ListView {
    id: list
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: batchBar.top
    anchors.bottomMargin: Style.space(6)
    clip: true
    visible: !manager.target
    model: manager.visible ? manager.panel.filteredStations : []
    spacing: Style.space(6)
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
    Text {
      textFormat: Text.PlainText
      anchors.centerIn: parent
      visible: list.count === 0
      text: manager.panel.stationFilter ? "No matching stations" : "No stations to manage"
      color: manager.panel.muted
    }
    delegate: Rectangle {
      required property var modelData
      required property int index
      id: row
      // A disconnected broadcast keeps its path for Retry. Once retries
      // end there's no stream to stop and the saved row can be removed.
      readonly property bool inUse: manager.service.stationPath === modelData.path
        && (!modelData.live || manager.service.canStop)
      width: list.width - Style.space(manager.compact ? 4 : 16)
      height: Style.space(manager.compact ? 110 : 66)
      radius: Style.space(12)
      color: Util.alpha(manager.panel.accentAlt, 0.08)
      GridLayout {
        columns: manager.compact ? 3 : 5
        anchors.fill: parent
        anchors.margins: Style.space(10)
        columnSpacing: Style.space(10)
        CheckBox {
          Layout.rowSpan: manager.compact ? 2 : 1
          objectName: "check-" + row.modelData.path
          Accessible.name: "Select " + row.modelData.name
          enabled: !row.modelData.locked && !row.inUse
          checked: manager.checkedRows.some(s => s.path === row.modelData.path)
          onClicked: manager.toggle(row.modelData)
        }
        StationCover {
          repairService: manager.service
          tone: manager.panel.accentAlt
          stationKey: row.modelData.path || ""
          broadcastBadge: Api.broadcastBadge(row.modelData)
          thumbnail: row.modelData.thumbnail || ""
          cachedThumbnail: manager.service && manager.service.savedStationCover ? manager.service.savedStationCover(thumbnail, true) : ""
          Layout.preferredWidth: Style.space(manager.compact ? 36 : 46)
          Layout.alignment: Qt.AlignLeft
          Layout.preferredHeight: Layout.preferredWidth
        }
        FullLabel {
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          text: row.modelData.name
          textFormat: Text.PlainText
          font.family: manager.panel.displayFamily
          font.pixelSize: Style.font.title * 1.08
          staticLines: 2
          color: manager.panel.foreground
        }
        Action {
          Layout.column: manager.compact ? 1 : 3
          Layout.row: manager.compact ? 1 : 0
          objectName: "rename-" + row.modelData.path
          text: row.modelData.locked ? "Locked" : "Rename"
          Accessible.name: "Rename " + row.modelData.name
          Accessible.description: row.modelData.locked ? "This station is locked" : ""
          enabled: !row.modelData.locked
          onClicked: manager.begin(row.modelData, false)
        }
        Action {
          Layout.row: manager.compact ? 1 : 0
          Layout.column: manager.compact ? 2 : 4
          objectName: "remove-" + row.modelData.path
          text: row.inUse ? "In use" : "Remove"
          Accessible.name: "Remove " + row.modelData.name
          Accessible.description: row.inUse ? "Switch stations before removing this one"
            : row.modelData.locked ? "This station is locked" : "Opens a confirmation"
          enabled: !row.modelData.locked && !row.inUse
          destructive: true
          onClicked: manager.begin(row.modelData, true)
        }
      }
    }
  }

  RowLayout {
    id: batchBar
    anchors.bottom: parent.bottom
    width: parent.width
    visible: !manager.target
    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      color: manager.panel.muted
      font.pixelSize: Style.font.title
      wrapMode: Text.Wrap
      text: manager.checkedRows.length ? manager.checkedRows.length + " selected" :
        (list.count ? (manager.compact ? "Select stations" : "Select stations to remove them together") : "")
    }
    Action {
      text: "Clear"
      visible: manager.checkedRows.length > 0
      onClicked: manager.checkedRows = []
    }
    Action {
      objectName: "removeSelectedStations"
      text: "Remove selected"
      Accessible.name: "Remove selected stations"
      Accessible.description: manager.checkedRows.length + " selected"
      enabled: manager.checkedRows.length > 0
      destructive: true
      onClicked: manager.begin(manager.checkedRows[0], true, true)
    }
  }

  ColumnLayout {
    anchors.centerIn: parent
    width: Math.min(parent.width, Style.space(490))
    visible: !!manager.target
    spacing: Style.space(14)
    StationCover {
      repairService: manager.service
      visible: manager.pending.length < 2
      Layout.alignment: Qt.AlignHCenter
      Layout.preferredWidth: Math.max(0, Math.min(Style.space(124), manager.height - Style.space(215)))
      Layout.preferredHeight: Layout.preferredWidth
      tone: manager.panel.accentAlt
      stationKey: manager.target ? manager.target.path || "" : ""
      broadcastBadge: Api.broadcastBadge(manager.target)
      thumbnail: manager.target ? manager.target.thumbnail || "" : ""
      cachedThumbnail: manager.service && manager.service.savedStationCover ? manager.service.savedStationCover(thumbnail, true) : ""
    }
    FullLabel {
      Layout.fillWidth: true
      text: manager.pending.length > 1 ? "Remove " + manager.pending.length + " stations?" : manager.target ? (manager.removing ? "Remove “" + manager.target.name + "”?" : "Rename “" + manager.target.name + "”") : ""
      textFormat: Text.PlainText
      horizontalAlignment: Text.AlignHCenter
      staticLines: 2
      color: manager.panel.foreground
      font.family: manager.panel.displayFamily
      font.pixelSize: Style.font.title * 1.35
      font.bold: true
    }
    ListView {
      visible: manager.pending.length > 1
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(36, Math.min(manager.height - 180, 145))
      clip: true
      model: manager.pending
      ScrollBar.vertical: ScrollBar {}
      delegate: Text {
        required property var modelData
        width: ListView.view.width
        height: Math.max(Style.space(26), implicitHeight)
        text: modelData.name
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        color: manager.panel.foreground
        wrapMode: Text.Wrap
      }
    }
    TextField {
      id: draft
      objectName: "stationNameInput"
      visible: !manager.removing
      enabled: !manager.busy
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(46)
      foreground: manager.panel.foreground
      accent: manager.panel.accentAlt
      maximumLength: 128
      Accessible.name: "New station name"
      onAccepted: manager.submit()
    }
    Text {
      Layout.fillWidth: true
      text: manager.service && manager.service.editError || (manager.mixed
        ? "Live radio stations will be removed from this device. Pandora stations will be removed from your account on every device."
        : manager.hasRadio ? (manager.removing ? "This will remove the selected stations from this device."
          : "This name is saved on this device.")
        : manager.removing
        ? "Removal changes your Pandora library on every device."
        : "The new name will appear across your Pandora account.")
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      horizontalAlignment: Text.AlignHCenter
      color: manager.service && manager.service.editError ? manager.warning : manager.panel.muted
      font.pixelSize: Style.font.title
    }
    RowLayout {
      Layout.alignment: Qt.AlignHCenter
      spacing: Style.space(12)
      Action {
        objectName: "cancelStationEdit"
        text: "Cancel"
        enabled: !manager.busy
        onClicked: manager.cancel()
      }
      Action {
        id: confirm
        objectName: "confirmStationEdit"
        text: manager.busy ? "Saving…" : !manager.removing ? "Save name"
          : manager.hasRadio ? "Remove" : "Remove from Pandora"
        destructive: manager.removing
        enabled: !!manager.target && !manager.busy && (manager.removing ||
          (draft.text.trim().length > 0 && draft.text.trim() !== manager.target.name))
        onClicked: manager.submit()
      }
    }
  }
}
