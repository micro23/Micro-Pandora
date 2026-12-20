import QtQuick
import qs.Commons
import qs.Commons as Commons
import "player" as Player

Item {
  id: host
  property alias service: player
  property alias panel: panel
  property alias mini: mini
  signal presentPlayer()
  function serviceFor(id) { return player }
  function isPluginOpen(id) { return panel.opened }
  readonly property bool miniActive: mini.opened && !panel.opened
  function hide(id) { panel.close() }
  function quitPlayer() { AppPlatform.requestQuit() }
  function hideToTray() {
    if (AppPlatform.trayAvailable || panel.playerWindow.cocoa) panel.close()
    else {
      // Without a tray there must still be a way to restore the player.
      const win = panel.playerWindow
      win.showMinimized()
    }
  }
  function summon(id, payload) {
    mini.close()
    panel.open(payload)
    if (Qt.platform.os === "osx") presentPlayer()
  }
  function toggle(id, payload) { if (panel.opened) panel.close(); else summon(id, payload) }
  Player.Service { id: player; shell: host; manifest: AppManifest }
  Player.Panel { id: panel; shell: host; service: player; manifest: AppManifest }
  Player.BarWidget {
    id: mini
    bar: QtObject {
      readonly property var shell: host
      readonly property color foreground: Commons.Color.foreground
      readonly property color barForeground: foreground
      readonly property color background: Commons.Color.background
      readonly property string fontFamily: Style.font.family
    }
  }
  Connections {
    target: AppPlatform
    function onTrayAction(action) {
      if (action === "full") {
        if (Qt.platform.os === "osx") {
          mini.close()
          panel.opened = true
          host.presentPlayer()
        } else player.openFullPlayer()
      }
      if (action === "mini") {
        if (Qt.platform.os === "osx") mini.open()
        else mini.toggle()
      }
      if (action === "hide") panel.close()
      if (action === "toggle") player.togglePlayback()
      if (action === "next") player.next()
      if (action === "stop") player.stopPlayback()
      if (action === "settings") player.openFullPlayer("", "setup")
    }
  }
  Component.onCompleted: {
    const win = panel.playerWindow
    if (win.cocoa || win.windowsDesktop) {
      // Release the initial screen-size bindings before restoring a user size.
      win.width = win.width
      win.height = win.height
      AppPlatform.restorePlayerWindow(win)
    }
    panel.open("{}")
  }
}
