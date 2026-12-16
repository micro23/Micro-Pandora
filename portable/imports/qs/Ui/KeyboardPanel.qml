import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root
  property Item anchorItem
  property var bar
  property var owner
  property bool open
  property Item focusTarget
  property int contentWidth
  property int contentHeight
  property int padding: Style.spacing.popupPadding
  property var borderSpec: Border.none()
  property color cardColor: Commons.Color.background
  default property alias content: contentHolder.data
  readonly property var screen: Window.window ? Window.window.screen : null
  readonly property real screenW: screen ? screen.width : 0
  readonly property real screenH: screen ? screen.height : 0
  readonly property string barPos: "top"
  readonly property real barH: 0
  readonly property real barW: 0
  readonly property point anchorScreenPos: Qt.point(0, 0)
  readonly property real anchorW: 0
  readonly property real anchorH: 0
  function fittedContentWidth(ideal) { return Math.min(ideal, screenW > 0 ? screenW - 30 : ideal) }
  function fittedContentHeight(ideal, cap) { return Math.min(Math.max(125, ideal + padding * 2), cap) }

  property Window popupWindow: Window {
    id: miniWindow
    objectName: "miniWindow"
    transientParent: null
    visible: root.open
    title: "Micro-Pandora"
    flags: Qt.Tool | Qt.WindowStaysOnTopHint | (Qt.platform.os === "osx" ? Qt.FramelessWindowHint
      : Qt.WindowTitleHint | Qt.WindowCloseButtonHint)
    color: root.cardColor
    width: root.contentWidth
    height: root.contentHeight
    minimumWidth: width
    maximumWidth: width
    onClosing: function(event) { if (root.owner) root.owner.close() }
    onActiveChanged: {
      if (active) deactivateClose.stop()
      else if (visible) deactivateClose.restart()
    }
    onVisibleChanged: {
      if (!visible) return
      requestActivate()
      if (root.focusTarget) root.focusTarget.forceActiveFocus()
    }
    Timer {
      id: deactivateClose
      interval: 100
      onTriggered: if (miniWindow.visible && !miniWindow.active && root.owner) root.owner.close()
    }
    Shortcut {
      sequence: "Escape"
      context: Qt.WindowShortcut
      onActivated: if (root.owner) root.owner.close()
    }
    BorderSurface {
      anchors.fill: parent
      color: root.cardColor
      borderSpec: root.borderSpec
      radius: Style.cornerRadius
      Item {
        id: contentHolder
        anchors.fill: parent
        anchors.margins: root.padding
      }
    }
  }
}
