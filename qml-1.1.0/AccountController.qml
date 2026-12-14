import QtQuick
import Quickshell.Io
import "Api.js" as Api

Item {
  id: root

  readonly property bool registeringLauncher: launcherCommand.running
  property string message: ""
  property bool failed: false

  function registerLauncher() {
    if (registeringLauncher) return
    message = ""
    launcherCommand.running = true
  }

  Process {
    id: launcherCommand
    command: ["timeout", "8", Api.helperPath(Qt.resolvedUrl("../helpers/setup-deps")), "--launcher"]
    onExited: function(code) {
      root.failed = code !== 0
      root.message = root.failed
        ? "Could not register the launcher. Check the data directory and try again."
        : "Micro-Pandora is available in the app launcher."
    }
  }
}
