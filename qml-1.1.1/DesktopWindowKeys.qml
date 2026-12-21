import QtQuick

Item {
  id: root
  signal closeWindow()
  signal quitPlayer()
  readonly property bool mac: Qt.platform.os === "osx"

  Shortcut {
    context: Qt.WindowShortcut
    enabled: root.enabled
    autoRepeat: false
    // Qt maps Ctrl to Command on macOS. Meta means Super elsewhere.
    // Use the same hide-to-tray path in fullscreen, where macOS can
    // disable the standard Hide menu item. Playback stays active.
    sequences: root.mac ? ["Ctrl+W", "Ctrl+H"] : ["Meta+W", "Ctrl+W", "Meta+H"]
    onActivated: root.closeWindow()
  }
  Shortcut {
    context: Qt.WindowShortcut
    enabled: root.enabled
    autoRepeat: false
    // Stock Omarchy and Windows can consume Super before the app sees it.
    sequences: root.mac ? ["Ctrl+Q"] : ["Meta+Q", "Ctrl+Shift+Q"]
    onActivated: root.quitPlayer()
  }
}
