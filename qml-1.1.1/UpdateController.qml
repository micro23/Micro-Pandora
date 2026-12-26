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
  readonly property bool omarchyPlugin: Qt.platform.os === "linux" && typeof AppPlatform === "undefined"
  readonly property bool canInstall: Qt.platform.os === "windows" || Qt.platform.os === "osx" || omarchyPlugin
    || (Qt.platform.os === "linux" && typeof AppPlatform !== "undefined" && AppPlatform.nativeLinuxUpdateAvailable)
  readonly property bool updateAvailable: isNewer(latestVersion, installedVersion || currentVersion)
  readonly property string helper: Api.helperPath(Qt.resolvedUrl("../helpers/release-update"))

  function validVersion(value) {
    return /^(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})$/.test(value)
  }

  function isNewer(candidate, installed) {
    if (!validVersion(candidate) || !validVersion(installed)) return false
    var latest = candidate.split(".").map(Number)
    var current = installed.split(".").map(Number)
    for (var i = 0; i < 3; ++i) {
      if (latest[i] !== current[i]) return latest[i] > current[i]
    }
    return false
  }

  property bool manualCheck: false
  signal manualResult(string result)

  // Use one deadline for startup, successful polls and retries. The wall
  // clock catches a missed check when a sleeping laptop becomes active.
  readonly property bool automaticEnabled: automaticChecks && currentVersion !== ""
  property int retryMinutes: 0
  property double nextCheckAt: 0

  function schedule(delay) {
    poll.stop()
    nextCheckAt = automaticEnabled && delay > 0 ? Date.now() + delay : 0
    if (nextCheckAt) {
      poll.interval = delay
      poll.start()
    }
  }

  function checkIfDue() {
    if (automaticEnabled && nextCheckAt && Date.now() >= nextCheckAt) check()
  }

  function check(manual) {
    if (installing || !currentVersion) return
    // A manual click can join an automatic check already in progress.
    if (manual) manualCheck = true
    if (busy) return
    schedule(0)
    failed = false
    message = Qt.platform.os === "windows" ? "Checking for and downloading updates…" : "Checking GitHub for a release…"
    process.exec(["timeout", "25", helper, "check"])
  }

  function install() {
    if (busy || !canInstall || !updateAvailable) return
    failed = false
    installing = true
    message = "Installing Micro-Pandora " + latestVersion + "…"
    process.exec(omarchyPlugin
      ? ["timeout", "600", helper, "install-omarchy", "--version", latestVersion]
      : ["timeout", "600", helper, "install", latestVersion])
  }

  readonly property string releaseUrl: updateAvailable
    ? "https://github.com/micro23/Micro-Pandora/releases/tag/v" + latestVersion : ""

  function checked(version) {
    latestVersion = version
    if (updateAvailable) {
      message = "Micro-Pandora " + latestVersion + (canInstall ? " is ready to install."
        : Qt.platform.os === "ios" ? " is available. Update your iPhone build through Xcode."
        : " is available. Open Release notes for downloads.")
    } else if (!installedVersion) message = "Micro-Pandora " + currentVersion + " is up to date."
    else message = "Update installed. Restart to load the new version."
    if (!updateAvailable || preferences.lastNotified === latestVersion) return
    preferences.lastNotified = latestVersion
    Quickshell.execDetached(["notify-send", "--app-name=Micro-Pandora",
      "Micro-Pandora update available", canInstall ? "Install it from Preferences → App updates."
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

  Component.onCompleted: schedule(5500)
  onAutomaticEnabledChanged: {
    retryMinutes = 0
    schedule(5500)
  }
  Timer {
    id: poll
    onTriggered: if (root.automaticEnabled) root.check()
  }
  Connections {
    target: Qt.application
    function onStateChanged() {
      if (Qt.application.state === Qt.ApplicationActive) root.checkIfDue()
    }
  }

  Process {
    id: process
    stdout: StdioCollector { id: output; waitForEnd: true }
    stderr: StdioCollector { id: errors; waitForEnd: true }
    onExited: function(code) {
      const checking = !root.installing
      const result = output.text.trim()
      const invalidVersion = checking && code === 0 && !root.validVersion(result)
      if (code !== 0 || invalidVersion) {
        // A failed discovery invalidates the worker's pinned offer. Do not
        // leave an Install button for an asset it can no longer verify.
        if (checking) root.latestVersion = ""
        root.installing = false
        root.failed = true
        root.message = invalidVersion ? "The update service returned an invalid version."
          : errors.text.trim() || "Could not finish. Try again."
      } else if (!checking) {
        root.installed(result)
      } else {
        root.checked(result)
      }
      // Only retry discovery. Installation always requires another click.
      if (checking && root.failed && root.automaticEnabled) {
        root.retryMinutes = Math.min(120, Math.max(5, root.retryMinutes * 3))
        root.schedule(root.retryMinutes * 60000)
      } else {
        root.retryMinutes = 0
        root.schedule(12 * 60 * 60 * 1000)
      }
      if (root.manualCheck) {
        root.manualCheck = false
        root.manualResult(root.message)
      }
    }
  }
}
