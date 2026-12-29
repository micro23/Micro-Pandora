import QtQuick
import qs.Commons
import qs.Ui

Button {
  id: root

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
  radius: Style.space(8)
  // The shell button subtracts horizontalPadding once when fitting its label.
  // Give the playing indicator a separate trailing slot inside that allowance.
  horizontalPadding: leftPadding + (playingStation ? Style.space(26) : Style.space(8))
  leftPadding: stationRow ? cover.width + Style.space(18) : Style.space(11)
  verticalPadding: Style.space(4)
  iconSize: Style.font.title * 1.16
  fontFamily: "Adwaita Sans"
  background: currentStation ? Util.alpha(accent, centeredRow ? 0.12 : 0.30)
    : active ? Util.alpha(accent, 0.16) : "transparent"
  color: hot ? Util.alpha(accent, 0.20) : background
  borderSpec: activeFocus ? Border.flat(foreground, 2) : Border.flat(Util.alpha(accent, centeredRow
    ? active || activeFocus ? 0.85 : hot ? 0.36 : 0
    : currentStation || active ? 0.55 : bordered ? 0.27 : 0), 1)
  rightPadding: playingStation ? Style.space(26) : Style.space(8)

  StationCover {
    id: cover
    visible: root.stationRow
    anchors.left: parent.left
    anchors.leftMargin: Style.space(9)
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(Style.space(root.centeredRow ? 32 : 40), root.height - Style.space(10))
    height: width
    tone: root.accent
    thumbnail: root.thumbnail
    cachedThumbnail: root.cachedThumbnail
  }

  Column {
    visible: root.centeredRow || root.rowTitle !== ""
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: root.centeredRow ? root.drawerGutter : root.leftPadding
    anchors.rightMargin: root.centeredRow ? root.drawerGutter : root.rightPadding
    spacing: Style.space(1)
    FullLabel {
      objectName: "centeredStationName"
      width: parent.width
      textFormat: Text.PlainText
      text: root.centeredTitle || root.rowTitle
      staticLines: root.centeredRow || root.rowDetail || root.height < Style.space(50) ? 1 : 2
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.weight: root.active || root.currentStation ? Font.DemiBold : Font.Normal
      horizontalAlignment: root.centeredRow ? Text.AlignHCenter : Text.AlignLeft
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
        color: root.foreground
        opacity: .85
      }
    }
    Row {
      visible: root.centeredRow && root.currentStation
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(4)
      Loader {
        active: visible
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: PlaybackIndicator {
          width: Style.space(11)
          height: width
          playing: root.playingStation
          tone: root.accent
        }
      }
      Text {
        textFormat: Text.PlainText
        text: root.playingStation ? "Now playing" : "Paused"
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        color: root.accent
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
    color: root.accent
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
    color: root.accent
    visible: root.currentStation && !root.centeredRow || root.centeredRow && root.active
    opacity: root.playingStation ? 0.86 : 0.44

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(145); easing.type: Easing.OutCubic }
    }
  }

  Loader {
    active: root.visible && root.playingStation && !root.centeredRow
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    sourceComponent: PlaybackIndicator {
      width: Style.space(12)
      height: width
      playing: root.playingStation
      tone: root.accent
    }
  }
}
