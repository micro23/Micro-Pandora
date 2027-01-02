import QtQuick

Window {
  id: playerWindow
  objectName: "fullWindow"
  transientParent: null
  // Desktop playback has app-owned chrome; request native sizing where Qt supports it.
  readonly property bool windowsDesktop: Qt.platform.os === "windows" && !AppPlatform.mobile && !AppPlatform.tv
  // Wayland does not offer a portable keep-above request for normal windows.
  readonly property bool canStayAbove: !AppPlatform.mobile && !AppPlatform.tv
    && ["cocoa", "windows", "xcb", "offscreen"].includes(Qt.platform.pluginName)
  property bool winampOnTop: false
  flags: (canStayAbove && winampOnTop ? Qt.WindowStaysOnTopHint : 0) | (windowsDesktop
    ? Qt.Window | Qt.FramelessWindowHint | Qt.WindowSystemMenuHint | Qt.WindowMinMaxButtonsHint | Qt.WindowCloseButtonHint
    : AppPlatform.mobile || AppPlatform.tv ? Qt.Window : Qt.Window | Qt.FramelessWindowHint)
  readonly property bool cocoa: Qt.platform.os === "osx"
  property bool displayFullscreen: false
  // Cocoa can report FullScreen without resizing an inactive frameless window.
  // Give the native transition priority and repair only an unchanged frame.
  function watchWinampFullscreen() {
    if (Qt.platform.pluginName !== "cocoa" || visibility !== Window.Windowed || !screen) return
    fullscreenCheck.original = Qt.rect(x, y, width, height)
    fullscreenCheck.display = screen
    fullscreenCheck.restart()
    fullscreenEntry.restart()
  }
  // Cocoa can undo showNormal() while animating entry into a new Space.
  function deferWinampExit() {
    if (!fullscreenEntry.running) return false
    fullscreenEntry.exitRequested = true
    return true
  }
  Timer {
    id: fullscreenEntry
    interval: 850
    property bool exitRequested: false
    onTriggered: {
      if (exitRequested && playerWindow.visibility === Window.FullScreen)
        playerWindow.showNormal()
      exitRequested = false
    }
  }
  Timer {
    id: fullscreenCheck
    interval: 1400
    property var display: null
    property rect original
    property bool repaired: false
    function finish() {
      stop()
      fullscreenEntry.stop()
      fullscreenEntry.exitRequested = false
      if (repaired && display && playerWindow.screen === display) {
        playerWindow.width = original.width
        playerWindow.height = original.height
        playerWindow.x = original.x
        playerWindow.y = original.y
      }
      repaired = false
      display = null
    }
    onTriggered: {
      if (!display || playerWindow.screen !== display || playerWindow.visibility !== Window.FullScreen
          || playerWindow.width !== original.width || playerWindow.height !== original.height
          || playerWindow.x !== original.x || playerWindow.y !== original.y) return
      repaired = true
      playerWindow.width = display.width
      playerWindow.height = display.height
      playerWindow.x = display.virtualX
      playerWindow.y = display.virtualY
    }
  }
  onScreenChanged: if (fullscreenCheck.display && playerWindow.screen !== fullscreenCheck.display) fullscreenCheck.finish()
  onVisibilityChanged: if (playerWindow.visibility === Window.Windowed || playerWindow.visibility === Window.Hidden) fullscreenCheck.finish()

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

  // Keep both axes independent, even when a frameless platform does not
  // implement startSystemResize(). Reserve the thin outer edge for resizing.
  readonly property bool customFrame: (cocoa || windowsDesktop) && !AppPlatform.mobile && !AppPlatform.tv
  readonly property int resizeEdge: 6
  readonly property int resizeCorner: 12

  function resizedFrame(start, delta, edges, minimum) {
    const w = Math.max(minimum.width, start.width + (edges & Qt.RightEdge ? delta.x : edges & Qt.LeftEdge ? -delta.x : 0))
    const h = Math.max(minimum.height, start.height + (edges & Qt.BottomEdge ? delta.y : edges & Qt.TopEdge ? -delta.y : 0))
    return Qt.rect(start.x + (edges & Qt.LeftEdge ? start.width - w : 0),
                   start.y + (edges & Qt.TopEdge ? start.height - h : 0), w, h)
  }

  Repeater {
    model: playerWindow.customFrame ? [
      { key:"left", l:true, t:false, r:false, b:false, edges:Qt.LeftEdge, cursor:Qt.SizeHorCursor },
      { key:"right", l:false, t:false, r:true, b:false, edges:Qt.RightEdge, cursor:Qt.SizeHorCursor },
      { key:"top", l:false, t:true, r:false, b:false, edges:Qt.TopEdge, cursor:Qt.SizeVerCursor },
      { key:"bottom", l:false, t:false, r:false, b:true, edges:Qt.BottomEdge, cursor:Qt.SizeVerCursor },
      { key:"topLeft", l:true, t:true, r:false, b:false, edges:Qt.TopEdge | Qt.LeftEdge, cursor:Qt.SizeFDiagCursor },
      { key:"topRight", l:false, t:true, r:true, b:false, edges:Qt.TopEdge | Qt.RightEdge, cursor:Qt.SizeBDiagCursor },
      { key:"bottomLeft", l:true, t:false, r:false, b:true, edges:Qt.BottomEdge | Qt.LeftEdge, cursor:Qt.SizeBDiagCursor },
      { key:"bottomRight", l:false, t:false, r:true, b:true, edges:Qt.BottomEdge | Qt.RightEdge, cursor:Qt.SizeFDiagCursor }
    ] : []
    delegate: MouseArea {
      id: resizeTarget
      required property var modelData
      readonly property bool across: modelData.l || modelData.r
      readonly property bool down: modelData.t || modelData.b
      readonly property bool corner: across && down
      objectName: "resize-" + modelData.key
      enabled: playerWindow.visibility === Window.Windowed && !playerWindow.displayFullscreen
      visible: enabled
      z: corner ? 101 : 100
      width: across ? (corner ? playerWindow.resizeCorner : playerWindow.resizeEdge)
                    : Math.max(0, playerWindow.width - 2 * playerWindow.resizeCorner)
      height: down ? (corner ? playerWindow.resizeCorner : playerWindow.resizeEdge)
                   : Math.max(0, playerWindow.height - 2 * playerWindow.resizeCorner)
      x: modelData.l ? 0 : modelData.r ? playerWindow.width - width : playerWindow.resizeCorner
      y: modelData.t ? 0 : modelData.b ? playerWindow.height - height : playerWindow.resizeCorner
      cursorShape: modelData.cursor
      acceptedButtons: Qt.LeftButton
      hoverEnabled: enabled
      preventStealing: true
      property bool nativeGesture: false
      property point origin
      property rect frame
      onPressed: mouse => {
        origin = mapToGlobal(mouse.x, mouse.y)
        frame = Qt.rect(playerWindow.x, playerWindow.y, playerWindow.width, playerWindow.height)
        nativeGesture = playerWindow.startSystemResize(modelData.edges)
      }
      onPositionChanged: mouse => {
        if (!pressed || nativeGesture || !enabled) return
        const point = mapToGlobal(mouse.x, mouse.y)
        const next = playerWindow.resizedFrame(frame, Qt.point(point.x - origin.x, point.y - origin.y),
            modelData.edges, Qt.size(playerWindow.minimumWidth, playerWindow.minimumHeight))
        if (across) { playerWindow.width = next.width; playerWindow.x = next.x }
        if (down) { playerWindow.height = next.height; playerWindow.y = next.y }
      }
    }
  }

}
