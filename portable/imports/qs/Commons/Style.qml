pragma Singleton
import QtQuick

QtObject {
  readonly property int cornerRadius: 10
  readonly property int normalBorderWidth: 1
  readonly property bool reduceMotion: false
  readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  readonly property QtObject font: QtObject {
    readonly property string family: "JetBrainsMonoNL Nerd Font Mono"
    readonly property int caption: 10
    readonly property int bodySmall: 11
    readonly property int body: 12
    readonly property int title: 14
    readonly property int display: 24
    readonly property int displayLarge: 28
    readonly property int icon: 14
    readonly property int iconLarge: 18
  }
  readonly property QtObject bar: QtObject {
    readonly property int iconSlot: 27
    readonly property int iconCanvas: 16
    readonly property int iconFont: 13
  }
  readonly property QtObject spacing: QtObject {
    readonly property int controlHeight: 36
    readonly property int md: 8
    readonly property int controlGap: 8
    readonly property int controlPaddingX: 10
    readonly property int controlPaddingY: 6
    readonly property int popupPadding: 14
  }
  function duration(ms) { return reduceMotion ? 0 : ms }
  function space(px) { return Math.round(px) }
  function spaceReal(px) { return px }
  function selectedStateColor(foreground, accent) { return foreground }
  function focusFillFor(foreground, accent) { return Util.alpha(foreground, 0.08) }
  function hoverFillFor(foreground, accent) { return Util.alpha(foreground, 0.08) }
  function pressedFillFor(foreground, accent) { return Util.alpha(foreground, 0.22) }
  function selectedFillFor(foreground, accent) { return Util.alpha(foreground, 0.18) }
}
