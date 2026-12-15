pragma Singleton
import QtQuick

QtObject {
  readonly property string stateDir: AppPlatform.stateDirectory
  readonly property var screens: Qt.application.screens
  function env(name) { return name === "HOME" ? AppPlatform.stateDirectory : "" }
  function execDetached(command) {
    if (command[0] === "notify-send") AppPlatform.notify(command[2], command[3])
  }
}
