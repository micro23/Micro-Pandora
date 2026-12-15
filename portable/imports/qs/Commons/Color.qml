pragma Singleton
import QtQuick

QtObject {
  readonly property string portableMode: typeof AppPlatform === "undefined" ? "dark" : AppPlatform.themeMode
  property color background: portableMode === "light" ? "#f4f5f8" : "#1a1b26"
  property color foreground: portableMode === "light" ? "#20212a" : "#c0caf5"
  property color muted: portableMode === "light" ? "#5d6270" : "#a9b1d6"
  property color accent: portableMode === "light" ? "#365fba" : "#7aa2f7"
  property color urgent: "#f7768e"
  property color warning: "#e0af68"
  readonly property string currentThemePath: ""
  readonly property var tooltip: portableMode === "light"
    ? ({text: foreground, background: "#ffffff", border: "#c5cad5"})
    : ({text: foreground, background: "#24283b", border: "#414868"})
  signal shellValuesChanged()
}
