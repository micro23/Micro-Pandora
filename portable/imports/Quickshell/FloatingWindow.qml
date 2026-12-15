import QtQuick

Window {
  id: playerWindow
  objectName: "fullWindow"
  transientParent: null
  flags: AppPlatform.mobile || AppPlatform.tv ? Qt.Window : Qt.Window | Qt.FramelessWindowHint
  readonly property bool cocoa: Qt.platform.os === "osx"
  readonly property bool expanded: visibility === Window.Maximized || visibility === Window.FullScreen
  function toggleZoom() {
    if (expanded) showNormal()
    else showMaximized()
  }

  // On macOS Qt maps Ctrl to Command and Meta to the physical Control key.
  Shortcut {
    enabled: playerWindow.cocoa
    sequence: "Ctrl+M"
    autoRepeat: false
    onActivated: if (playerWindow.visibility !== Window.FullScreen) playerWindow.showMinimized()
  }
  Shortcut {
    enabled: playerWindow.cocoa
    sequence: "Ctrl+W"
    autoRepeat: false
    onActivated: playerWindow.close()
  }
  Shortcut {
    enabled: playerWindow.cocoa
    sequence: "Ctrl+Meta+F"
    autoRepeat: false
    onActivated: {
      if (playerWindow.visibility === Window.FullScreen) playerWindow.showNormal()
      else playerWindow.showFullScreen()
    }
  }
  property real implicitWidth: 1440
  property real implicitHeight: 900
  property size minimumSize
  readonly property real availableWidth: screen ? screen.desktopAvailableWidth : implicitWidth
  readonly property real availableHeight: screen ? screen.desktopAvailableHeight : implicitHeight
  Component.onCompleted: if (AppPlatform.tv && visible) showFullScreen()
  onVisibleChanged: if (AppPlatform.tv && visible && visibility !== Window.FullScreen) showFullScreen()
  width: AppPlatform.mobile || AppPlatform.tv ? availableWidth : Math.min(implicitWidth, availableWidth)
  height: AppPlatform.mobile || AppPlatform.tv ? availableHeight : Math.min(implicitHeight, availableHeight)
  minimumWidth: AppPlatform.mobile || AppPlatform.tv ? 0 : Math.min(minimumSize.width, availableWidth)
  minimumHeight: AppPlatform.mobile || AppPlatform.tv ? 0 : Math.min(minimumSize.height, availableHeight)
}
