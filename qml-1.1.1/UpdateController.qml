import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import "Api.js" as Api

Item {
  id: root

  required property string currentVersion
  property alias automaticChecks: preferences.automaticChecks
  property string latestVersion: ""
  property string message: ""
  property bool failed: false
  readonly property bool busy: process.running
  readonly property bool updateAvailable: isNewer(latestVersion, currentVersion)
  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/release-update"))

  function isNewer(candidate, installed) {
    var version = /^(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})$/
    if (!version.test(candidate) || !version.test(installed)) return false
    var latest = candidate.split(".").map(Number)
    var current = installed.split(".").map(Number)
    for (var i = 0; i < 3; ++i) {
      if (latest[i] !== current[i]) return latest[i] > current[i]
    }
    return false
  }

  function check() {
    if (busy || !currentVersion) return
    failed = false
    message = "Checking GitHub for a release…"
    process.exec(["timeout", "25", helper, "check"])
  }

  readonly property string releaseUrl: updateAvailable
    ? "https://github.com/micro23/Micro-Pandora/releases/tag/v" + latestVersion : ""

  TextEdit {
    id: releaseLink
    visible: false
    textFormat: TextEdit.PlainText
    readOnly: true
    text: root.releaseUrl
  }

  function copyReleaseLink() {
    if (!releaseUrl) return
    releaseLink.selectAll()
    releaseLink.copy()
    releaseLink.deselect()
    message = "Copied the link for Micro-Pandora " + latestVersion + "."
  }

  function checked(version) {
    latestVersion = version
    message = updateAvailable ? "Micro-Pandora " + latestVersion + " is available."
      : "You’re up to date."
    if (!updateAvailable || preferences.lastNotified === latestVersion) return
    preferences.lastNotified = latestVersion
    Quickshell.execDetached(["notify-send", "--app-name=Micro-Pandora",
      "Micro-Pandora update available", "See the release and installation instructions in Micro-Pandora Preferences."])
  }

  Core.Settings {
    id: preferences
    location: Qt.resolvedUrl("file://" + Quickshell.stateDir + "/micro-pandora-updates.ini")
    category: "Updates"
    property bool automaticChecks: true
    property string lastNotified: ""
  }

  Timer {
    interval: 5500
    running: root.automaticChecks && root.currentVersion !== ""
    onTriggered: root.check()
  }

  Timer {
    interval: 12 * 60 * 60 * 1000
    running: root.automaticChecks && root.currentVersion !== ""
    repeat: true
    onTriggered: root.check()
  }

  Process {
    id: process
    stdout: StdioCollector { id: output; waitForEnd: true }
    stderr: StdioCollector { id: errors; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) {
        root.failed = true
        root.message = errors.text.trim().slice(0, 200) || "Could not finish. Try again."
      } else {
        root.checked(output.text.trim())
      }
    }
  }
}
