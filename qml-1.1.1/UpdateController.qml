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
  property bool installing: false
  property string installedVersion: ""
  readonly property bool busy: process.running
  readonly property bool reviewInTerminal: Qt.platform.os === "linux" && typeof AppPlatform === "undefined"
  readonly property bool canInstall: Qt.platform.os === "windows" || Qt.platform.os === "osx" || reviewInTerminal
  readonly property bool updateAvailable: isNewer(latestVersion, installedVersion || currentVersion)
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

  property bool manualCheck: false
  signal manualResult(string result)

  function check(manual) {
    if (installing || !currentVersion) return
    // A manual click can join an automatic check already in progress.
    if (manual) manualCheck = true
    if (busy) return
    failed = false
    message = Qt.platform.os === "windows" ? "Checking for and downloading updates…" : "Checking GitHub for a release…"
    process.exec(["timeout", "25", helper, "check"])
  }

  function install() {
    if (busy || !canInstall || !updateAvailable) return
    failed = false
    if (reviewInTerminal) {
      // Omarchy previews its fetched branch and asks before applying it.
      // Opening the terminal tells us nothing about the user's decision.
      message = "Review the changes in the terminal. Confirm to update or decline to keep your current version."
      Quickshell.execDetached(["omarchy-launch-tui", "omarchy", "plugin", "update", "io.github.micro23.micro-pandora"])
      return
    }
    installing = true
    message = "Installing Micro-Pandora " + latestVersion + "…"
    process.exec(["timeout", "600", helper, "install", latestVersion])
  }

  readonly property string releaseUrl: updateAvailable
    ? "https://github.com/micro23/Micro-Pandora/releases/tag/v" + latestVersion : ""

  function checked(version) {
    latestVersion = version
    if (updateAvailable) {
      message = "Micro-Pandora " + latestVersion + (reviewInTerminal
        ? " is available. Omarchy updates from the default branch, which may include newer changes. Review them before confirming."
        : canInstall ? " is ready to install."
        : Qt.platform.os === "ios" ? " is available. Update your iPhone build through Xcode."
        : " is available. Open Release notes for downloads.")
    } else if (!installedVersion) message = "Micro-Pandora " + currentVersion + " is up to date."
    else message = "Update installed. Restart to load the new version."
    if (!updateAvailable || preferences.lastNotified === latestVersion) return
    preferences.lastNotified = latestVersion
    Quickshell.execDetached(["notify-send", "--app-name=Micro-Pandora",
      "Micro-Pandora update available", reviewInTerminal
        ? "Review changes from Preferences → App updates."
        : canInstall ? "Install it from Preferences → App updates."
        : "Open Release notes in Preferences → App updates to get the download."])
  }

  function installed(result) {
    installing = false
    installedVersion = latestVersion
    failed = false
    message = result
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
        root.installing = false
        root.failed = true
        root.message = errors.text.trim().slice(0, 200) || "Could not finish. Try again."
      } else if (root.installing) {
        root.installed(output.text.trim())
      } else {
        root.checked(output.text.trim())
      }
      if (root.manualCheck) {
        root.manualCheck = false
        root.manualResult(root.message)
      }
    }
  }
}
