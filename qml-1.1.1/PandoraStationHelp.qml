import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
  id: root
  objectName: "pandoraStationHelp"
  property bool allowBrowser: false
  property color ink: "#eeeeef"
  property color surface: "#1e232c"
  property color accent: "#a9c8ff"
  property string fontFamily: ""
  property Item returnFocus: null
  property bool launchFailed: false
  readonly property string pandoraUrl: "https://www.pandora.com/"

  function present(item) {
    if (visible) return
    returnFocus = item
    launchFailed = false
    open()
  }

  function openPandora() {
    if (!visible || !allowBrowser) return
    if (Qt.openUrlExternally(pandoraUrl)) close()
    else launchFailed = true
  }

  parent: Overlay.overlay
  anchors.centerIn: parent
  width: Math.min(426, (parent ? parent.width : 460) - 30)
  padding: 20
  modal: true
  focus: true
  closePolicy: Popup.CloseOnEscape
  onOpened: dismiss.forceActiveFocus()
  onClosed: {
    if (returnFocus && returnFocus.visible && returnFocus.enabled) returnFocus.forceActiveFocus()
    returnFocus = null
  }

  background: Rectangle {
    radius: 16
    color: root.surface
    border.color: Qt.tint(root.surface, Qt.alpha(root.accent, 0.34))
  }

  contentItem: ColumnLayout {
    Accessible.role: Accessible.Dialog
    Accessible.name: "Add a Pandora station"
    spacing: 14
    Text {
      Layout.fillWidth: true
      text: "Add a Pandora station"
      textFormat: Text.PlainText
      color: root.ink
      font.family: root.fontFamily
      font.pixelSize: 22
      font.weight: Font.DemiBold
      wrapMode: Text.WordWrap
    }
    Text {
      Layout.fillWidth: true
      objectName: "pandoraStationHelpMessage"
      text: root.allowBrowser
        ? "This will open the Pandora website. Add stations there using the same account."
        : "To add a station, visit www.pandora.com in your browser and use the same Pandora account."
      textFormat: Text.PlainText
      color: root.ink
      font.family: root.fontFamily
      font.pixelSize: 16
      wrapMode: Text.WordWrap
    }
    Text {
      Layout.fillWidth: true
      visible: root.launchFailed
      text: "Your browser didn’t open. Visit www.pandora.com in your browser instead."
      textFormat: Text.PlainText
      color: root.accent
      font.family: root.fontFamily
      font.pixelSize: 15
      wrapMode: Text.WordWrap
    }
    RowLayout {
      Layout.fillWidth: true
      spacing: 10
      Item { Layout.fillWidth: true }
      Button {
        id: dismiss
        objectName: "pandoraStationDismiss"
        Layout.preferredHeight: 42
        text: root.allowBrowser ? "Cancel" : "OK"
        font.family: root.fontFamily
        Keys.onReturnPressed: root.close()
        Keys.onEnterPressed: root.close()
        onClicked: root.close()
      }
      Button {
        objectName: "pandoraStationOpenBrowser"
        Layout.preferredHeight: 42
        visible: root.allowBrowser
        text: "Open Pandora"
        font.family: root.fontFamily
        Keys.onReturnPressed: root.openPandora()
        Keys.onEnterPressed: root.openPandora()
        onClicked: root.openPandora()
      }
    }
  }
}
