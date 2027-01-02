import QtQuick
import qs.Commons
import qs.Ui

Button {
  id: root
  property var winampColors: null
  property int playlistNumber: 0
  property bool desktopEditor: false
  signal selectRow()
  // Keep touch and accessibility activation on the existing button path.
  MouseArea {
    anchors.fill: parent
    z: 20
    enabled: root.desktopEditor
    acceptedButtons: Qt.LeftButton
    onClicked: mouse => {
      if (mouse.source === Qt.MouseEventNotSynthesized) root.selectRow()
      else root.clicked()
    }
    onDoubleClicked: mouse => {
      if (mouse.source === Qt.MouseEventNotSynthesized) root.clicked()
    }
  }
  readonly property bool playlist: !!winampColors && stationRow
  readonly property real numberWidth: Style.space(playlistNumber < 100 ? 42 : playlistNumber < 1000 ? 52 : 62)
  readonly property bool highlightedRow: (currentStation && !desktopEditor) || active || hot || activeFocus
  readonly property color rowInk: winampColors ? winampColors[highlightedRow ? 12 : 10] : foreground
  readonly property color rowAccent: winampColors ? rowInk : accent

  // Pooled ListView delegates still hold their previous station's URL.
  // Hide them until reassigned so they cannot fetch a retired signature.
  ListView.onPooled: visible = false
  ListView.onReused: visible = true

  property alias repairService: cover.repairService
  property alias stationKey: cover.stationKey
  property alias broadcastBadge: cover.broadcastBadge
  property string thumbnail: ""
  property string cachedThumbnail: ""
  property bool stationRow: false
  property bool currentStation: false
  property bool playingStation: false
  // The drawer gets symmetric art/pin gutters. Library results use the
  // available room beside the artwork and playing indicator instead.
  property string centeredTitle: ""
  property string rowTitle: ""
  property string rowDetail: ""
  property bool pinnedInDrawer: false
  readonly property bool centeredRow: stationRow && centeredTitle !== ""
  readonly property real drawerGutter: Style.space(46)

  Accessible.role: Accessible.Button
  Accessible.selected: active
  Accessible.name: root.centeredTitle || root.rowTitle || root.text
  Accessible.description: [root.playingStation ? "Now playing" : root.currentStation ? "Current station" : "",
    root.pinnedInDrawer ? "Pinned" : "", root.rowDetail].filter(Boolean).join(". ")
  Accessible.onPressAction: if (root.enabled) root.clicked()

  leftAlign: true
  height: Style.space(41)
  fontSize: Style.font.title * 1.22
  radius: winampColors ? 0 : Style.space(8)
  // The shell button subtracts horizontalPadding once when fitting its label.
  // Give the playing indicator a separate trailing slot inside that allowance.
  horizontalPadding: leftPadding + (playingStation ? Style.space(26) : Style.space(8))
  leftPadding: stationRow ? cover.width + Style.space(18) : Style.space(11)
  verticalPadding: Style.space(4)
  iconSize: Style.font.title * 1.16
  fontFamily: "Adwaita Sans"
  background: currentStation ? Util.alpha(accent, centeredRow ? 0.12 : 0.30)
    : active ? Util.alpha(accent, 0.16) : "transparent"
  color: winampColors ? winampColors[highlightedRow ? 11 : 9] : hot ? Util.alpha(accent, 0.20) : background
  borderSpec: activeFocus ? Border.flat(foreground, 2) : Border.flat(Util.alpha(accent, centeredRow
    ? active || activeFocus ? 0.85 : hot ? 0.36 : 0
    : currentStation || active ? 0.55 : bordered ? 0.27 : 0), 1)
  rightPadding: playingStation ? Style.space(26) : Style.space(8)

  StationCover {
    id: cover
    visible: root.stationRow && !root.playlist
    anchors.left: parent.left
    anchors.leftMargin: Style.space(9)
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(Style.space(root.centeredRow ? 32 : 40), root.height - Style.space(10))
    height: width
    tone: root.rowAccent
    thumbnail: root.thumbnail
    cachedThumbnail: root.cachedThumbnail
  }

  Text {
    textFormat: Text.PlainText
    objectName: "playlistNumber_" + root.playlistNumber
    visible: root.playlist
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: root.numberWidth
    horizontalAlignment: Text.AlignRight
    font.pixelSize: Style.space(14)
    color: root.rowInk
    text: root.playlistNumber + "."
  }
  Text {
    textFormat: Text.PlainText
    visible: root.playlist && root.currentStation
    anchors.left: parent.left
    anchors.leftMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    font.pixelSize: Style.space(11)
    color: root.rowInk
    text: root.playingStation ? "▶" : "Ⅱ"
  }
  Column {
    visible: root.centeredRow || root.rowTitle !== ""
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: root.playlist ? root.numberWidth + Style.space(6) : root.centeredRow ? root.drawerGutter : root.leftPadding
    anchors.rightMargin: root.playlist ? Style.space(root.pinnedInDrawer ? 34 : 6) : root.centeredRow ? root.drawerGutter : root.rightPadding
    spacing: Style.space(1)
    FullLabel {
      objectName: "centeredStationName"
      width: parent.width
      textFormat: Text.PlainText
      text: root.centeredTitle || root.rowTitle
      staticLines: root.centeredRow || root.rowDetail || root.height < Style.space(50) ? 1 : 2
      color: root.rowInk
      font.family: root.fontFamily
      font.pixelSize: root.playlist ? Style.space(15) : root.fontSize
      font.weight: root.active || root.currentStation ? Font.DemiBold : Font.Normal
      horizontalAlignment: root.centeredRow && !root.playlist ? Text.AlignHCenter : Text.AlignLeft
    }
    Loader {
      width: parent.width
      active: !!root.rowDetail
      visible: active
      sourceComponent: FullLabel {
        text: root.rowDetail
        staticLines: 1
        textFormat: Text.PlainText
        font.family: root.fontFamily
        font.pixelSize: Style.space(13)
        color: root.rowInk
        opacity: .85
      }
    }
    Row {
      visible: !root.playlist && root.centeredRow && root.currentStation
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(4)
      Loader {
        active: visible
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: PlaybackIndicator {
          width: Style.space(11)
          height: width
          playing: root.playingStation
          tone: root.rowAccent
        }
      }
      Text {
        textFormat: Text.PlainText
        text: root.playingStation ? "Now playing" : "Paused"
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        color: root.rowAccent
      }
    }
  }

  OpticalGlyph {
    visible: root.centeredRow && root.pinnedInDrawer
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: Style.space(13)
    width: Style.space(14)
    height: width
    text: "󰐃"
    color: root.rowAccent
    fontFamily: Style.font.family
    fontSize: Style.font.body
  }

  Rectangle {
    anchors.left: parent.left
    anchors.leftMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(2)
    height: parent.height * 0.55
    radius: width / 2
    color: root.rowAccent
    visible: !root.playlist && (root.currentStation && !root.centeredRow || root.centeredRow && root.active)
    opacity: root.playingStation ? 0.86 : 0.44

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(145); easing.type: Easing.OutCubic }
    }
  }

  Loader {
    active: !root.playlist && root.visible && root.playingStation && !root.centeredRow
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    sourceComponent: PlaybackIndicator {
      width: Style.space(12)
      height: width
      playing: root.playingStation
      tone: root.rowAccent
    }
  }
}
