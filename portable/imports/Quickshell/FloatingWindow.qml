import QtQuick

Window {
  id: playerWindow
  objectName: "fullWindow"
  transientParent: null
  // Let Windows own caption hit testing, resize borders, Snap and the system menu.
  readonly property bool windowsDesktop: Qt.platform.os === "windows" && !AppPlatform.mobile && !AppPlatform.tv
  flags: windowsDesktop
    ? Qt.Window | Qt.WindowTitleHint | Qt.WindowSystemMenuHint | Qt.WindowMinMaxButtonsHint | Qt.WindowCloseButtonHint
    : AppPlatform.mobile || AppPlatform.tv ? Qt.Window : Qt.Window | Qt.FramelessWindowHint
  readonly property bool cocoa: Qt.platform.os === "osx"
  property bool displayFullscreen: false
  // On macOS Qt maps Ctrl to Command and Meta to the physical Control key.
  Shortcut {
    enabled: playerWindow.cocoa
    sequence: "Ctrl+M"
    autoRepeat: false
    onActivated: if (playerWindow.visibility !== Window.FullScreen && !playerWindow.displayFullscreen)
      playerWindow.showMinimized()
  }
  // A compositor close (including either stock Super close binding) must
  // not quit playback. If no system tray can restore us, minimize instead.
  onClosing: function(event) {
    if (!cocoa && !AppPlatform.mobile && !AppPlatform.tv
        && !AppPlatform.trayAvailable && !AppPlatform.quitInProgress) {
      event.accepted = false
      showMinimized()
    }
  }
  property real implicitWidth: 1440
  property real implicitHeight: 900
  property size minimumSize
  readonly property real availableWidth: screen ? screen.desktopAvailableWidth : implicitWidth
  readonly property real availableHeight: screen ? screen.desktopAvailableHeight : implicitHeight
  Component.onCompleted: if (AppPlatform.tv && visible) showFullScreen()
  onVisibleChanged: if (AppPlatform.tv && visible && visibility !== Window.FullScreen) showFullScreen()
  // Leave room for the native frame on smaller and high-DPI displays.
  readonly property real clientWidth: windowsDesktop ? Math.max(1, availableWidth - 32) : availableWidth
  readonly property real clientHeight: windowsDesktop ? Math.max(1, availableHeight - 64) : availableHeight
  width: AppPlatform.mobile || AppPlatform.tv ? availableWidth : Math.min(implicitWidth, clientWidth)
  height: AppPlatform.mobile || AppPlatform.tv ? availableHeight : Math.min(implicitHeight, clientHeight)
  minimumWidth: AppPlatform.mobile || AppPlatform.tv ? 0 : Math.min(minimumSize.width, clientWidth)
  minimumHeight: AppPlatform.mobile || AppPlatform.tv ? 0 : Math.min(minimumSize.height, clientHeight)
}
