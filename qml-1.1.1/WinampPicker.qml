pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import "winamp/Catalog.js" as Winamp

Controls.Button {
  id: picker
  property bool live: false
  readonly property real drawerWidth: live && browsing ? browser.width + 12 : 0
  objectName: live ? "liveSkinPicker" : "winampSkinPicker"
  required property var service
  readonly property int count: Winamp.skins.length
  readonly property int saved: service && Winamp.skins[service.winampSkin] ? service.winampSkin : 0
  property int candidate: 0
  property var livePalette: null
  readonly property var skin: live && livePalette ? livePalette : Winamp.skins[browser.visible ? candidate : saved]
  readonly property bool browsing: browser.visible
  readonly property var matches: {
    const needle = search.text.trim().toLowerCase()
    return Winamp.skins.map((row,i) => i).filter(i => Winamp.skins[i][0].toLowerCase().includes(needle))
  }
  text: "Skin   /   " + Winamp.skins[saved][0]
  implicitHeight: 44
  focusPolicy: Qt.StrongFocus
  Accessible.name: "Browse skins and colors. Current skin " + Winamp.skins[saved][0]
  background: Rectangle {
    color: picker.hovered || picker.visualFocus ? picker.skin[11] : picker.skin[13]
    border.color: picker.skin[14]
    border.width: 2
  }
  contentItem: Text {
    textFormat: Text.PlainText
    text: picker.text + "   ▾"
    color: picker.hovered || picker.visualFocus ? picker.skin[12] : picker.skin[14]
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    font.pixelSize: 16
    fontSizeMode: Text.HorizontalFit
  }
  function applyChoice() {
    if (!browsing || !matches.includes(candidate)) return
    service.winampSkin = candidate
    browser.close()
  }
  function dismiss() { browser.close() }
  onClicked: openBrowser()
  function openBrowser() {
    search.clear()
    candidate = saved
    browser.open()
  }
  onVisibleChanged: if (!visible && browser.visible) browser.close()

  component SkinKey: Controls.Button {
    id: key
    implicitHeight: 44
    background: Rectangle {
      color: key.down || key.visualFocus || key.hovered ? picker.skin[11] : picker.skin[13]
      border.color: picker.skin[14]
      border.width: 2
    }
    contentItem: Text {
      textFormat: Text.PlainText
      color: key.down || key.visualFocus || key.hovered ? picker.skin[12] : picker.skin[14]
      text: key.text
      font.pixelSize: 15
      font.bold: true
      fontSizeMode: Text.HorizontalFit
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
  }

  Controls.Popup {
    id: browser
    parent: Controls.Overlay.overlay
    modal: true
    dim: !picker.live
    focus: true
    padding: 12
    readonly property bool wide: width > 620
    readonly property real keyboard: Qt.inputMethod.visible ? Qt.inputMethod.keyboardRectangle.height : 0
    width: picker.live ? Math.min(316, Math.max(222,parent.width*.27))
                       : Math.min(900, Math.max(1, parent.width - 18))
    height: Math.min(picker.live ? 780 : 660, Math.max(180, parent.height - keyboard - (picker.live ? 16 : 80)))
    x: picker.live ? 6 : Math.round((parent.width-width)/2)
    y: Math.max(6,Math.round((parent.height-height-keyboard)/2))
    onOpened: {
      rows.currentIndex = picker.matches.indexOf(picker.saved)
      rows.positionViewAtIndex(rows.currentIndex,ListView.Center)
      if (picker.live) search.forceActiveFocus()
      else rows.forceActiveFocus()
    }
    onClosed: search.clear()
    background: Rectangle {
      color: picker.skin[2]
      border.color: picker.skin[13]
      border.width: 2
      Image {
        anchors.fill: parent
        source: browser.visible && picker.skin[7] ? Qt.resolvedUrl("winamp/" + picker.skin[7]) : ""
        Rectangle { anchors.fill: parent; anchors.margins: 8; color: picker.skin[2] }
      }
    }
    contentItem: ColumnLayout {
      spacing: 6
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 32
        color: picker.skin[9]
        Text {
          textFormat: Text.PlainText
          anchors.fill: parent
          anchors.margins: 4
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          font.pixelSize: 16
          font.bold: true
          fontSizeMode: Text.HorizontalFit
          color: picker.skin[10]
          text: (picker.candidate >= 41 ? "COLOR" : "SKIN") + "   /   " + picker.skin[0] + "     " + (picker.candidate+1) + " of " + picker.count
        }
      }
      GridLayout {
        columns: browser.wide ? 2 : 1
        columnSpacing: 6
        rowSpacing: 6
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        Rectangle {
          Layout.fillWidth: true
          Layout.fillHeight: browser.wide
          Layout.minimumHeight: 0
          Layout.preferredWidth: browser.wide ? browser.width*.56 : 1
          Layout.preferredHeight: browser.wide ? 1 : Math.min(260,browser.height*.36)
          visible: !picker.live && browser.height > 342
          color: picker.skin[15]
          Loader {
            anchors.fill: parent
            anchors.margins: 6
            active: browser.visible && visible
            sourceComponent: WinampFace {
              objectName: "winampCandidate"
              skin: picker.skin
              skinIndex: picker.candidate
              player: picker.service
              bands: []
              preview: true
            }
          }
        }
        ColumnLayout {
          spacing: 4
          Layout.fillHeight: true
          Layout.fillWidth: true
          Layout.minimumHeight: 0
          Layout.minimumWidth: 0
          Layout.preferredWidth: browser.wide ? browser.width*.35 : 1
          Controls.TextField {
            id: search
            objectName: "winampFilter"
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            placeholderText: "Search skins and colors"
            Accessible.name: placeholderText
            selectByMouse: true
            font.pixelSize: 16
            color: picker.skin[10]
            placeholderTextColor: picker.skin[10]
            selectionColor: picker.skin[11]
            selectedTextColor: picker.skin[12]
            background: Rectangle {
              color: picker.skin[9]
              border.color: search.activeFocus ? picker.skin[4] : picker.skin[13]
              border.width: 2
            }
            onTextChanged: {
              if (!browser.visible) return
              rows.currentIndex = picker.matches.length ? 0 : -1
              if (picker.matches.length) picker.candidate = picker.matches[0]
            }
            onAccepted: {
              if (picker.live) picker.applyChoice()
              else { Qt.inputMethod.hide(); rows.forceActiveFocus() }
            }
            Keys.onDownPressed: rows.forceActiveFocus()
          }
          Rectangle {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.minimumHeight: 0
            color: picker.skin[9]
            Text {
              textFormat: Text.PlainText
              visible: !picker.matches.length
              anchors.centerIn: parent
              text: "No matching skins"
              color: picker.skin[10]
            }
            ListView {
              id: rows
              objectName: "winampMatches"
              anchors.fill: parent
              clip: true
              model: picker.matches
              Keys.onReturnPressed: event => {
                event.accepted = picker.live
                if (picker.live) picker.applyChoice()
              }
              Keys.onEnterPressed: event => {
                event.accepted = picker.live
                if (picker.live) picker.applyChoice()
              }
              boundsBehavior: Flickable.StopAtBounds
              Controls.ScrollBar.vertical: Controls.ScrollBar {}
              onCurrentIndexChanged: if (browser.visible && currentIndex >= 0 && currentIndex < picker.matches.length)
                picker.candidate = picker.matches[currentIndex]
              delegate: Controls.ItemDelegate {
                id: row
                required property int modelData
                required property int index
                objectName: "winampLook" + modelData
                width: rows.width
                height: 44
                highlighted: picker.candidate === modelData
                text: Winamp.skins[modelData][0]
                onClicked: {
                  picker.candidate = modelData
                  rows.currentIndex = index
                  rows.forceActiveFocus()
                  Qt.inputMethod.hide()
                }
                background: Rectangle {
                  color: row.highlighted ? picker.skin[11] : picker.skin[9]
                  border.color: row.hovered ? picker.skin[10] : "transparent"
                }
                contentItem: RowLayout {
                  spacing: 5
                  Repeater {
                    model: [2,4,11]
                    Rectangle {
                      required property int modelData
                      Layout.preferredWidth: 9
                      Layout.preferredHeight: 21
                      color: Winamp.skins[row.modelData][modelData]
                    }
                  }
                  Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: (row.modelData === picker.saved ? "✓  " : "") + row.text
                    color: row.highlighted ? picker.skin[12] : picker.skin[10]
                    font.pixelSize: 16
                    fontSizeMode: Text.HorizontalFit
                    horizontalAlignment: Text.AlignLeft
                  }
                }
              }
            }
          }
        }
      }
      RowLayout {
        Layout.fillWidth: true
        SkinKey {
          objectName: "winampCancel"
          Layout.fillWidth: true
          text: "Cancel"
          onClicked: browser.close()
        }
        SkinKey {
          objectName: "winampApply"
          Layout.fillWidth: true
          text: "Apply skin"
          enabled: picker.matches.includes(picker.candidate)
          onClicked: picker.applyChoice()
        }
      }
    }
  }
}
