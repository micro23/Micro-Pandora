import "winamp/Catalog.js" as Winamp
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell.Io
import "Api.js" as Api
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Flickable {
  id: root

  required property var account
  property var updater: null
  property var service: null
  property bool phoneAppearance: false
  property bool artworkFrame: true
  property bool liveStationEnabled: false
  property bool liveStation: false
  property string carPlayStatus: ""
  property string carPlayHint: ""
  signal frameRequested(bool enabled)
  signal liveStationRequested(bool enabled)
  property color headingColor: foreground
  required property color foreground
  required property color muted
  required property color accent
  required property color accentAlt
  required property color background
  readonly property real readingSize: Style.font.body * (width >= Style.space(760) ? 1.24 : 1.16)
  readonly property bool macDesktop: Qt.platform.os === "osx" && typeof AppPlatform !== "undefined" && !AppPlatform.mobile
  readonly property bool winamp: !!service && (phoneAppearance || !hasThemeModePreference
    ? !!service.winampEnabled && !(service.listening && service.listening.preferences.scheduledTheme)
    : service.themeMode === "winamp")
  readonly property bool hasThemePreference: !!(service && service.useOmarchyTheme !== undefined)
    && (phoneAppearance || typeof AppPlatform === "undefined" || !AppPlatform.mobile)
  readonly property bool hasThemeModePreference: typeof AppPlatform !== "undefined"
    && (phoneAppearance || !AppPlatform.mobile)
    && !!(service && service.themeMode !== undefined)
  readonly property bool useOmarchyTheme: hasThemePreference && service.useOmarchyTheme
  readonly property var skin: Winamp.skins[service && service.winampSkin || 0] || Winamp.skins[0]
  component SettingsSurface: DeckSurface {
    Image {
      anchors.fill: parent
      visible: root.winamp
      source: visible && root.skin[7] ? Qt.resolvedUrl("winamp/" + root.skin[7]) : ""
      Rectangle {
        anchors.fill: parent
        anchors.margins: 6
        color: root.skin[9]
      }
    }
  }
  readonly property color formSurface: winamp ? skin[9] : useOmarchyTheme
    ? Qt.tint(background, Util.alpha(foreground, 0.045))
    : Qt.tint(Qt.darker(background, 1.40), Util.alpha(accentAlt, 0.075))
  readonly property string displayFamily: "Adwaita Sans"
  readonly property var nativeBackend: service ? service.nativeBackend : null
  readonly property bool directSignIn: !!(nativeBackend && nativeBackend.ready && !nativeBackend.restoring && !service.connected)
  readonly property var playback: nativeBackend ? nativeBackend.snapshot : ({})
  readonly property string outputStream: playback.volumeSupported ? String(playback.audioStream || "") : ""
  onDirectSignInChanged: if (directSignIn) contentY = 0
  property string outputQuality: ""
  signal nativeSignInStarted()
  signal manageStations()

  // Look up only this stream, once when Settings opens or the song changes.
  function readOutput() {
    outputQuality = ""
    if (!outputStream || outputProbe.running) return
    outputProbe.stream = outputStream
    outputProbe.command = ["python3", "-ISB", Api.helperPath(Qt.resolvedUrl("../helpers/native_pandora_pulse.py")),
                           "--quality", outputStream]
    outputProbe.running = true
  }
  onOutputStreamChanged: Qt.callLater(readOutput)
  Component.onCompleted: Qt.callLater(readOutput)

  Process {
    id: outputProbe
    property string stream: ""
    stdout: StdioCollector { id: outputText; waitForEnd: true }
    onExited: function(code) {
      if (stream !== root.outputStream) Qt.callLater(root.readOutput)
      else if (code === 0) root.outputQuality = outputText.text.trim()
    }
  }

  function submitDirect() {
    if (!directSignIn || !nativeBackend.canSignIn) return
    if (!directEmail.text.trim()) { directEmail.forceActiveFocus(); return }
    if (!directPassword.length) { directPassword.forceActiveFocus(); return }
    if (nativeBackend.login(directEmail.text.trim(), directPassword.text, keepSignedIn.checked)) {
      directPassword.clear()
      nativeSignInStarted()
    }
  }
  clip: true
  contentWidth: width
  contentHeight: layout.implicitHeight + Style.space(36)
  boundsBehavior: Flickable.StopAtBounds
  Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

  GridLayout {
    id: layout
    readonly property bool splitSignIn: root.directSignIn && columns === 2
    readonly property bool libraryFirst: !!(root.service && root.service.connected && root.hasThemePreference)
    // Desktop starts with everyday listening options or the sign-in form.
    // Keep the phone's independent layout unchanged.
    readonly property int updateOffset: root.updater && root.phoneAppearance ? 1 : 0
    readonly property bool grouped: libraryFirst && !root.phoneAppearance
    readonly property int accountRow: grouped ? 4 : libraryFirst ? 2 : root.directSignIn || !root.hasThemePreference ? 0 : 1
    readonly property int launcherRow: accountRow + (columns === 1 && !root.macDesktop ? 1 : 0)
    readonly property int themeRow: grouped ? 2
      : root.directSignIn && !(root.macDesktop && splitSignIn) ? launcherRow + 1 : 0
    readonly property int lyricsRow: libraryFirst ? 1
      : Math.max(launcherRow, root.hasThemePreference ? themeRow : 0) + 1
    width: Math.max(0, Math.min(root.width - Style.space(30), Style.space(root.directSignIn ? 1000 : 940)))
    anchors.horizontalCenter: parent.horizontalCenter
    y: Style.space(root.phoneAppearance ? 18 : 10)
    columns: width >= Style.space(850) ? 2 : 1
    columnSpacing: Style.space(14)
    rowSpacing: Style.space(12)

    component SectionTitle: Text {
      visible: layout.grouped
      Layout.column: 0
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.leftMargin: Style.space(4)
      textFormat: Text.PlainText
      color: root.headingColor
      font.family: root.displayFamily
      font.pixelSize: root.readingSize * 1.30
      font.weight: Font.DemiBold
      wrapMode: Text.Wrap
    }
    SectionTitle {
      Layout.row: 0
      text: "Listening"
    }
    SectionTitle {
      Layout.row: 3
      Layout.topMargin: Style.space(5)
      text: root.service && root.service.personalActive ? "Application" : "Account and application"
    }

    SettingsSurface {
      objectName: "appUpdates"
      Layout.row: root.phoneAppearance ? 0 : Math.max(layout.lyricsRow, layout.launcherRow) + 1
      Layout.column: 0
      visible: !!root.updater
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.preferredHeight: updates.implicitHeight + Style.space(32)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      emphasized: !!(root.updater && root.updater.updateAvailable)
      radius: root.winamp ? 0 : Style.space(13)

      GridLayout {
        id: updates
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(16)
        columns: width >= Style.space(590) ? 2 : 1
        rowSpacing: Style.space(9)
        columnSpacing: Style.space(20)

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(4)

          CardHeading {
            Layout.fillWidth: true
            title: "App updates"
            symbol: "󰚰"
            tone: root.accent
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.updater && root.updater.currentVersion
              ? "Installed version " + root.updater.currentVersion : ""
            color: root.muted
            font.family: root.displayFamily
            font.pixelSize: root.readingSize * 0.92
          }
        }

        RowLayout {
          spacing: Style.space(7)

          SettingsAction {
            objectName: "checkUpdatesButton"
            text: root.updater && root.updater.busy && !root.updater.installing ? "Checking…" : "Check for updates"
            enabled: !!(root.updater && root.updater.currentVersion && !root.updater.installing)
            accent: root.accent
            onClicked: root.updater.check(true)
          }

          SettingsAction {
            objectName: "automaticUpdatesButton"
            text: root.updater && root.updater.automaticChecks
              ? (Qt.platform.os === "windows" ? "Auto-download on" : "Automatic checks on")
              : (Qt.platform.os === "windows" ? "Auto-download off" : "Automatic checks off")
            enabled: !!root.updater
            accent: root.accentAlt
            tooltipText: Qt.platform.os === "windows" ? "Check and download updates in the background" : "Check GitHub for updates in the background"
            Accessible.checkable: true
            Accessible.checked: !!(root.updater && root.updater.automaticChecks)
            onClicked: root.updater.automaticChecks = !root.updater.automaticChecks
          }
        }

        Text {
          Layout.columnSpan: updates.columns
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.updater ? root.updater.message : ""
          color: root.updater && root.updater.failed ? Commons.Color.urgent : root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        SettingsAction {
          visible: !!(root.updater && root.updater.updateAvailable && root.updater.canInstall)
          enabled: visible && !root.updater.busy
          objectName: "installUpdateButton"
          text: root.updater && root.updater.installing ? "Installing…"
            : Qt.platform.os === "linux" ? "Update app"
            : Qt.platform.os === "windows" ? "Install and restart" : "Install update"
          accent: root.accent
          onClicked: root.updater.install()
        }

        SettingsAction {
          visible: !!(root.updater && root.updater.updateAvailable)
          enabled: visible
          objectName: "releaseNotesButton"
          text: "Release notes"
          accent: root.accentAlt
          onClicked: Qt.openUrlExternally(root.updater.releaseUrl)
        }
      }
    }

    SettingsSurface {
      objectName: "playerAppearance"
      Layout.row: layout.themeRow + layout.updateOffset
      Layout.column: layout.splitSignIn ? 1 : 0
      visible: root.hasThemePreference
      Layout.columnSpan: layout.splitSignIn ? 1 : layout.columns
      Layout.fillHeight: root.macDesktop && layout.splitSignIn
      Layout.fillWidth: true
      Layout.preferredWidth: root.macDesktop && layout.splitSignIn ? Style.space(350) : -1
      Layout.preferredHeight: appearance.implicitHeight + Style.space(32)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      radius: root.winamp ? 0 : Style.space(13)

      GridLayout {
        id: appearance
        columns: width >= Style.space(470) ? 2 : 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(16)
        rowSpacing: Style.space(10)
        columnSpacing: Style.space(16)

        CardHeading {
          Layout.fillWidth: true
          title: "Player theme"
          symbol: "󰏘"
          tone: root.accent
        }

        RowLayout {
          spacing: Style.space(4)
          Layout.fillWidth: root.phoneAppearance

          Repeater {
            model: root.hasThemeModePreference
              ? (root.phoneAppearance ? ["Album", "Light", "Dark"] : ["Album cover", "Light mode", "Dark mode"])
              : ["Album cover", "Omarchy theme"]

            PlayerButton {
              Layout.fillWidth: root.phoneAppearance
              Layout.minimumWidth: root.phoneAppearance ? 0 : implicitWidth
              fontSize: root.readingSize
              verticalPadding: Style.space(7)
              required property int index
              required property string modelData
              readonly property string selectedMode: root.hasThemeModePreference
                ? ["album", "light", "dark"][index] : index === 1 ? "omarchy" : "album"

              objectName: root.hasThemeModePreference ? "themeOption" + selectedMode
                : (index === 1 ? "omarchyThemeOption" : "albumThemeOption")
              text: modelData
              foreground: root.foreground
              accent: root.accent
              color: selected ? (root.formSurface.hslLightness > 0.55
                && Style.selectedStateColor(foreground, accent).hslLightness > 0.55
                  ? Qt.darker(root.accent, 1.22) : Util.alpha(root.accent, 0.37))
                : Util.alpha(root.accent, hot ? 0.18 : 0.045)
              fontFamily: root.displayFamily
              radius: Style.space(8)
              bordered: true
              focusable: true
              selected: !root.winamp && (root.hasThemeModePreference
                ? root.service.themeMode === selectedMode
                : root.useOmarchyTheme === (index === 1))
              Accessible.role: Accessible.RadioButton
              Accessible.checkable: true
              Accessible.checked: selected
              onClicked: {
                if (root.hasThemeModePreference) {
                  if (root.service.listening) root.service.listening.preferences.scheduledTheme = false
                  if (root.phoneAppearance) root.service.winampEnabled = false
                  root.service.themeMode = selectedMode
                }
                else if (root.hasThemePreference) {
                  root.service.winampEnabled = false
                  root.service.useOmarchyTheme = index === 1
                }
              }
            }
          }
        }

        PlayerButton {
          objectName: "themeOptionwinamp"
          text: "Winamp View"
          fontSize: root.readingSize
          fontFamily: root.displayFamily
          foreground: root.foreground
          accent: root.accent
          bordered: true
          focusable: true
          selected: root.winamp
          Layout.minimumHeight: root.phoneAppearance ? 44 : implicitHeight
          Accessible.role: Accessible.RadioButton
          Accessible.checkable: true
          Accessible.checked: selected
          onClicked: {
            if (root.hasThemeModePreference) {
              if (root.service.listening) root.service.listening.preferences.scheduledTheme = false
              // Keep the system media and widget palette on its current mode.
              if (root.phoneAppearance) root.service.winampEnabled = true
              else root.service.themeMode = "winamp"
            } else root.service.winampEnabled = true
          }
        }
        WinampPicker {
          visible: root.winamp
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          service: root.service
        }

        CardHeading {
          visible: !!root.service && root.service.motionChoice !== undefined
          Layout.fillWidth: true
          title: "Visualizer motion"
          symbol: "󰝚"
          tone: root.accent
        }
        RowLayout {
          visible: !!root.service && root.service.motionChoice !== undefined
          Layout.fillWidth: root.phoneAppearance
          spacing: Style.space(4)
          Repeater {
            model: ["Full", "System", "Reduced"]
            PlayerButton {
              required property string modelData
              readonly property string preference: modelData.toLowerCase()
              objectName: "motionOption" + preference
              Layout.fillWidth: root.phoneAppearance
              Layout.minimumWidth: root.phoneAppearance ? 0 : implicitWidth
              Layout.minimumHeight: root.phoneAppearance ? 44 : 0
              text: modelData
              fontFamily: root.displayFamily
              fontSize: root.readingSize
              verticalPadding: Style.space(7)
              radius: Style.space(8)
              accent: root.accent
              foreground: root.foreground
              color: Util.alpha(root.accent, selected ? .37 : hot ? .18 : .045)
              bordered: true
              focusable: true
              selected: !!root.service && root.service.motionChoice === preference
              Accessible.name: "Visualizer motion, " + modelData
              Accessible.description: preference === "system" ? "Follow the system motion preference"
                : preference === "reduced" ? "Keep audio levels without continuous movement" : "Animate all effects"
              Accessible.checkable: true
              Accessible.checked: selected
              onClicked: root.service.motionChoice = preference
            }
          }
        }

        SettingsAction {
          objectName: "listeningToolsButton"
          visible: !!root.service?.listening
          Layout.columnSpan: appearance.columns
          Layout.fillWidth: true
          text: root.service?.status?.sleepUntil ? "Listening tools · Timer on" : "Listening tools · Sleep timer and more"
          accent: root.accent
          onClicked: root.service.listening.requested("Listening tools")
        }

        RowLayout {
          visible: root.phoneAppearance
          Layout.columnSpan: appearance.columns
          Layout.fillWidth: true
          FieldLabel { text: "Frame Now Playing artwork" }
          PreferenceSwitch {
            objectName: "nowPlayingFrame"
            Accessible.name: "Frame Now Playing artwork"
            checked: root.artworkFrame
            onToggled: root.frameRequested(checked)
          }
        }
        CardHeading {
          visible: root.phoneAppearance
          Layout.columnSpan: appearance.columns
          Layout.fillWidth: true
          title: root.carPlayStatus
          symbol: "󰐊"
          tone: root.accentAlt
        }
        RowLayout {
          visible: root.liveStationEnabled
          Layout.columnSpan: appearance.columns
          Layout.fillWidth: true
          FieldLabel { text: "Station Live Activity" }
          PreferenceSwitch {
            objectName: "stationLiveActivity"
            Accessible.name: "Station Live Activity on the Lock Screen and CarPlay Dashboard"
            checked: root.liveStation
            onToggled: root.liveStationRequested(checked)
          }
        }
        Text {
          visible: root.phoneAppearance
          Layout.columnSpan: appearance.columns
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.carPlayHint
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }
      }
    }

    SettingsSurface {
      objectName: "nativePandoraAccount"
      visible: !root.service || !root.service.personalActive
      Layout.row: layout.accountRow + layout.updateOffset
      Layout.columnSpan: root.macDesktop && !layout.splitSignIn ? layout.columns : 1
      Layout.rowSpan: layout.splitSignIn ? layout.lyricsRow + 1 : 1
      Layout.column: 0
      litEdge: root.directSignIn
      emphasized: root.directSignIn
      Layout.fillHeight: true
      Layout.preferredWidth: Style.space(450)
      Layout.fillWidth: true
      Layout.minimumHeight: root.macDesktop ? nativeSignIn.implicitHeight + Style.space(32) : 0
      Layout.preferredHeight: nativeSignIn.implicitHeight + Style.space(32)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      radius: root.winamp ? 0 : Style.space(13)

      ColumnLayout {
        id: nativeSignIn
        readonly property bool compactForm: root.directSignIn && root.height < Style.space(600)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(16)
        spacing: Style.space(nativeSignIn.compactForm ? 6 : 11)

        RowLayout {
          Layout.fillWidth: true
          CardHeading {
            Layout.fillWidth: true
            title: "Pandora account"
            symbol: "󰍂"
            tone: root.accent
          }
          SettingsAction {
            objectName: "nativeSignOutButton"
            visible: !!(root.nativeBackend && (root.service.connected || root.nativeBackend.snapshot.savedSession
              || root.nativeBackend.signingOut))
            enabled: !!(root.nativeBackend && root.nativeBackend.ready && !root.nativeBackend.signingOut
              && !root.nativeBackend.restoring && !root.nativeBackend.pairing)
            text: root.nativeBackend && root.nativeBackend.signingOut ? "Signing out…" : "Sign out"
            accent: root.accentAlt
            onClicked: root.nativeBackend.signOut()
          }
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: !root.nativeBackend || !root.nativeBackend.ready ? "Starting the Pandora player…"
            : root.nativeBackend.signingOut ? "Signing out of Pandora…"
            : root.nativeBackend.restoring ? "Restoring your Pandora session…"
            : root.service.connected ? (root.playback.keepSignedIn
                ? "Automatic sign-in is on. Signing out removes your saved login."
                : "Signed in for this session. Choose “Keep me signed in” next time to sign in automatically.")
            : root.nativeBackend.checkingConnection ? "Checking Pandora without sending account details…"
            : root.nativeBackend.connectionChecked ? "Pandora is reachable. Sign in to check your account."
            : root.nativeBackend.pairing ? "Signing in…"
            : root.playback.restoreRetryable === true
              ? "Your saved sign-in may still be available. Retry it before entering your password again."
            : root.playback.status && root.playback.keepSignedIn === undefined
              ? "The previous player is still running. Log out of your desktop and back in to use automatic sign-in."
            : "Micro-Pandora sends your login directly to Pandora and saves the session in your desktop keyring when available."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        Text {
          objectName: "playbackQuality"
          Layout.fillWidth: true
          visible: !!(root.service && root.service.connected)
          textFormat: Text.PlainText
          text: {
            const s = root.playback
            if (root.service && root.service.liveRadio)
              return ["Live radio", root.service.stationName, s.sourceKbps ? s.sourceKbps + " kbps" : "",
                      root.outputQuality].filter(Boolean).join("  ·  ")
            const lines = [s.highQualityAvailable === false
              ? "Pandora · Standard quality available" : "Pandora · Prefer high quality"]
            if (s.isAd) lines.push("Playing an ad")
            else if (s.trackId) lines.push(s.sourceKbps
              ? "Current song · " + (s.sourceKbpsEstimated ? "≈ " : "") + s.sourceKbps + " kbps"
              : "Current song · Bitrate unavailable")
            if (root.outputQuality) lines.push("Output · " + root.outputQuality)
            if (s.decoderGapMs)
              lines.push("Longest decoder update gap · " + (s.decoderGapMs / 1000).toFixed(1) + " s")
            if (s.accountQualityOff && s.highQualityAvailable !== false)
              lines.push("High quality was off at sign-in. Enable Audio Quality in Pandora’s Content Settings.")
            return lines.join(nativeSignIn.width > Style.space(660) && lines.length <= 3 ? "     •     " : "\n")
          }
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        SettingsAction {
          objectName: "unlockSavedSignIn"
          visible: root.macDesktop && root.directSignIn && root.playback.keychainLocked === true
          enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
          text: "Unlock saved sign-in"
          accent: root.accent
          onClicked: {
            root.nativeSignInStarted()
            root.nativeBackend.restoring = root.nativeBackend.send("restore", "authorize")
          }
        }

        SettingsAction {
          objectName: "retrySavedSignIn"
          visible: root.directSignIn && root.playback.restoreRetryable === true && root.nativeBackend.resumeAllowed
          enabled: visible && root.nativeBackend.canSignIn
          text: "Retry saved sign-in"
          accent: root.accent
          onClicked: root.nativeBackend.retrySavedSignIn()
        }

        FieldLabel {
          visible: root.directSignIn
          text: "Pandora email"
        }

        AccountField {
          id: directEmail
          objectName: "nativeEmailField"
          visible: root.directSignIn
          enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(45)
          placeholderText: "Email address"
          Accessible.name: "Pandora email"
          maximumLength: 320
          inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoPredictiveText
          foreground: root.foreground
          accent: root.accent
          onAccepted: directPassword.forceActiveFocus()
          onVisibleChanged: if (!visible) clear()
        }

        FieldLabel {
          visible: root.directSignIn
          text: "Pandora password"
        }

        AccountField {
          id: directPassword
          objectName: "nativePasswordField"
          visible: root.directSignIn
          enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(45)
          placeholderText: "Password"
          Accessible.name: "Pandora password"
          password: true
          echoMode: TextInput.Password
          font.letterSpacing: text.length ? Style.space(3) : 0
          inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
          maximumLength: 4096
          foreground: root.foreground
          accent: root.accent
          onAccepted: root.submitDirect()
          onVisibleChanged: if (!visible) clear()
        }

        Controls.CheckBox {
          id: keepSignedIn
          objectName: "nativeKeepSignedIn"
          visible: root.directSignIn && root.playback.keepSignedIn !== undefined
          enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
          checked: true
          text: "Keep me signed in"
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          palette.windowText: root.foreground
          palette.highlight: root.accent
          onVisibleChanged: if (!visible) checked = true
        }

        Text {
          visible: keepSignedIn.visible
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: !keepSignedIn.checked ? "When this session expires, sign in again with your Pandora password."
            : "Save my email and password in this device’s secure storage for automatic sign-in when the session expires."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        Flow {
          Layout.fillWidth: true
          Layout.preferredHeight: implicitHeight
          visible: root.directSignIn
          spacing: Style.space(10)

          PlayerButton {
            fontSize: root.readingSize
            verticalPadding: Style.space(7)
            objectName: "nativeSignInButton"
            enabled: !!(root.directSignIn && root.nativeBackend.canSignIn && directEmail.text.trim() && directPassword.length)
            text: root.nativeBackend && root.nativeBackend.pairing ? "Signing in…" : "Sign in with Pandora"
            color: enabled ? (hot ? Qt.tint(root.accentAlt, Util.alpha(foreground, 0.09)) : root.accentAlt) : Util.alpha(root.accentAlt, 0.22)
            foreground: enabled ? (Api.luma(root.accentAlt) > 0.179 ? "#101217" : "#ffffff") : root.foreground
            accent: root.accent
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            onClicked: root.submitDirect()
          }

          SettingsAction {
            objectName: "checkPandoraConnectionButton"
            visible: root.directSignIn
            enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
            text: root.nativeBackend && root.nativeBackend.checkingConnection ? "Checking…" : "Check connection"
            accent: root.accentAlt
            tooltipText: "Check Pandora without sending your email or password"
            onClicked: root.nativeBackend.checkConnection()
          }
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.nativeBackend ? root.nativeBackend.error || root.nativeBackend.sessionNotice : ""
          color: root.nativeBackend && root.nativeBackend.error ? Commons.Color.urgent : root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }
      }
    }

    SettingsSurface {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignTop
      Layout.fillHeight: !root.directSignIn
      Layout.row: layout.launcherRow + layout.updateOffset
      Layout.column: layout.columns - 1
      Layout.preferredWidth: Style.space(350)
      Layout.preferredHeight: launcher.implicitHeight + Style.space(32)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: root.winamp ? 0 : Style.space(13)

      ColumnLayout {
        id: launcher
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(16)
        spacing: Style.space(11)

        CardHeading {
          Layout.fillWidth: true
          title: "App launcher"
          symbol: "󰎇"
          tone: root.accentAlt
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: "Add Micro-Pandora to the Omarchy launcher to open the player from app search."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        SettingsAction {
          objectName: "registerLauncherButton"
          text: "Add to app launcher"
          enabled: !!root.account && !root.account.registeringLauncher
          accent: root.accentAlt
          onClicked: root.account.registerLauncher()
        }

        Text {
          objectName: "launcherStatus"
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.account ? root.account.message : ""
          color: root.account && root.account.failed ? Commons.Color.urgent : root.accentAlt
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }
      }
    }

    SettingsSurface {
      objectName: "lyricsPrivacyCard"
      Layout.row: layout.lyricsRow + layout.updateOffset
      Layout.column: layout.splitSignIn ? 1 : 0
      visible: !!root.service
      Layout.columnSpan: layout.splitSignIn ? 1 : layout.columns
      Layout.fillHeight: root.macDesktop && layout.splitSignIn
      Layout.fillWidth: true
      Layout.preferredHeight: lyricsPrefs.implicitHeight + Style.space(32)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: root.winamp ? 0 : Style.space(13)

      GridLayout {
        id: lyricsPrefs
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(16)
        columns: 2
        rowSpacing: Style.space(8)
        columnSpacing: Style.space(12)

        CardHeading {
          Layout.fillWidth: true
          title: root.phoneAppearance ? "Synced lyrics" : "Lyrics"
          symbol: "󰎈"
          tone: root.accentAlt
        }

        PreferenceSwitch {
          objectName: "settingsLyricsButton"
          Accessible.name: root.phoneAppearance ? "Synced lyrics" : "Lyrics for Pandora and live radio"
          checked: !!(root.service && root.service.lyricsOn)
          enabled: !!root.service
          onToggled: if (root.service) root.service.lyricsOn = checked
        }

        Text {
          Layout.columnSpan: 2
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.service && root.service.personalActive ? "Personal music is not sent to a lyrics service."
            : !root.phoneAppearance ? "Look up lyrics on lrclib.net using the artist and title, plus album and duration when available. "
              + "Pandora lyrics follow the song. Scroll radio lyrics when the station identifies the track."
            : "Lyrics use the artist, title, album and duration sent to lrclib.net over HTTPS. "
            + "Turn off lyrics or close the player to stop lookups."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }

        Rectangle {
          Layout.row: 2
          Layout.columnSpan: 2
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          Layout.topMargin: Style.space(6)
          Layout.bottomMargin: Style.space(6)
          color: Util.alpha(root.foreground, 0.10)
        }

        CardHeading {
          Layout.row: 3
          Layout.column: 0
          Layout.fillWidth: true
          title: root.phoneAppearance ? "Station list" : "Auto-hide station list"
          symbol: "󰀘"
          tone: root.accent
        }

        PreferenceSwitch {
          objectName: "settingsAutoHideStationsButton"
          Layout.row: 3
          Layout.column: 1
          Accessible.name: "Auto-hide station list"
          checked: !root.service || root.service.autoHideStations !== false
          enabled: !!root.service
          onToggled: if (root.service) root.service.autoHideStations = checked
        }

        Text {
          Layout.row: 4
          Layout.columnSpan: 2
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: "Return to Now Playing when a station starts."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }
        Controls.Button {
          id: manage
          objectName: "settingsManageStations"
          Layout.row: 5
          Layout.columnSpan: 2
          Layout.fillWidth: true
          Layout.topMargin: Style.space(5)
          visible: !!root.service && root.service.connected
          hoverEnabled: true
          focusPolicy: Qt.StrongFocus
          text: "Manage stations"
          Accessible.description: "Rename or remove stations"
          padding: 0
          verticalPadding: Style.space(9)
          background: Rectangle {
            radius: Style.space(10)
            color: Util.alpha(root.accent, manage.down ? 0.22 : manage.hovered ? 0.14 : 0.055)
            border.width: manage.visualFocus ? 2 : 1
            border.color: Util.alpha(root.accent, manage.visualFocus ? 1 : manage.hovered ? 0.55 : 0.21)
          }
          contentItem: RowLayout {
            spacing: Style.space(8)
            CardHeading {
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(9)
              title: manage.text
              symbol: "󰐹"
              tone: root.accent
            }
            Text {
              textFormat: Text.PlainText
              visible: manage.width > Style.space(440)
              text: "Rename or remove"
              font.family: root.displayFamily
              font.pixelSize: root.readingSize
              color: root.muted
            }
            Text {
              textFormat: Text.PlainText
              Layout.rightMargin: Style.space(16)
              text: "›"
              font.pixelSize: root.readingSize * 1.7
              color: root.accent
            }
          }
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          onClicked: root.manageStations()
        }
        Text {
          textFormat: Text.PlainText
          Layout.row: 6
          Layout.columnSpan: 2
          Layout.fillWidth: true
          Layout.topMargin: Style.space(10)
          visible: !!(root.service && root.service.musicSourcesAvailable)
          text: root.service && root.service.personalActive ? "Source: Personal Library" : "Source: Pandora"
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
        }
        SettingsAction {
          objectName: "settingsMusicSources"
          Layout.row: 7
          Layout.columnSpan: 2
          Layout.fillWidth: true
          visible: !!(root.service && root.service.musicSourcesAvailable)
          text: "Music Sources"
          Accessible.description: "Switch between Pandora and your own music"
          accent: root.accent
          onClicked: root.service.openMusicSources()
        }

        CardHeading {
          Layout.row: 8
          Layout.column: 0
          Layout.fillWidth: true
          Layout.topMargin: Style.space(12)
          visible: watchOption.visible
          title: "Watch player"
          symbol: "󰋋"
          tone: root.accentAlt
        }
        PreferenceSwitch {
          id: watchOption
          objectName: "settingsWatchButton"
          Layout.row: 8
          Layout.column: 1
          Layout.topMargin: Style.space(12)
          visible: typeof AppPlatform !== "undefined" && AppPlatform.mobile && AppPlatform.widgetsEnabled
          Accessible.name: "Watch player"
          checked: visible && AppPlatform.watchPlayer
          onToggled: AppPlatform.watchPlayer = checked
        }
        Text {
          Layout.row: 9
          Layout.columnSpan: 2
          Layout.fillWidth: true
          visible: watchOption.visible
          textFormat: Text.PlainText
          text: "Show album art and controls in the Apple Watch Smart Stack. Allow Live Activities on iPhone. The card also appears on your Lock Screen alongside Now Playing."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: root.readingSize
          wrapMode: Text.WordWrap
        }
      }
    }


  }

  component SettingsAction: PlayerButton {
    fontFamily: root.displayFamily
    fontSize: root.readingSize
    foreground: root.foreground
    verticalPadding: Style.space(7)
    radius: Style.space(8)
    focusable: true
    bordered: true
    color: Util.alpha(accent, hot || activeFocus ? 0.16 : 0.065)
    borderSpec: Border.flat(Util.alpha(accent, activeFocus ? 0.94 : hot ? 0.61 : 0.35), activeFocus ? 2 : 1)
  }

  component PreferenceSwitch: Controls.Switch {
    id: toggle
    implicitWidth: Style.space(52)
    implicitHeight: Style.space(36)
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    contentItem: Item {}
    indicator: Rectangle {
      anchors.centerIn: parent
      width: Style.space(46)
      height: Style.space(24)
      radius: height / 2
      color: toggle.checked ? root.accentAlt : root.formSurface
      border.width: toggle.visualFocus ? 2 : 1
      border.color: toggle.visualFocus ? root.foreground : Util.alpha(root.foreground, 0.40)
      Rectangle {
        x: Style.space(3) + toggle.visualPosition * (parent.width - width - Style.space(6))
        anchors.verticalCenter: parent.verticalCenter
        width: parent.height - Style.space(6)
        height: width
        radius: width / 2
        color: toggle.checked && root.phoneAppearance
          ? (Api.luma(root.accentAlt) > 0.179 ? "#111318" : "#ffffff")
          : toggle.checked && root.accentAlt.hslLightness > 0.63 ? root.formSurface : root.foreground
      }
    }
  }

  component FieldLabel: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.displayFamily
    font.pixelSize: root.readingSize * 0.92
    font.weight: Font.DemiBold
  }

  component AccountField: TextField {
    id: input
    font.family: root.displayFamily
    font.pixelSize: root.readingSize
    background: BorderSurface {
      radius: Style.space(8)
      color: Qt.tint(root.formSurface, Util.alpha(root.foreground, input.activeFocus ? 0.065 : 0.022))
      borderSpec: Border.flat(Util.alpha(root.accent, input.activeFocus ? 0.89 : 0.37), input.activeFocus ? 2 : 1)
    }
  }

  component CardHeading: RowLayout {
    id: heading
    required property string title
    required property string symbol
    required property color tone
    spacing: Style.space(10)

    Rectangle {
      Layout.preferredWidth: Style.space(34)
      Layout.preferredHeight: Style.space(34)
      radius: Style.space(9)
      color: Util.alpha(heading.tone, 0.10)
      border.width: 1
      border.color: Util.alpha(heading.tone, 0.21)

      OpticalGlyph {
        anchors.centerIn: parent
        width: Style.space(18)
        height: width
        text: heading.symbol
        color: heading.tone
        fontFamily: Style.font.family
        fontSize: Style.font.iconLarge
      }
    }

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: heading.title
      color: root.foreground
      font.family: root.displayFamily
      font.pixelSize: root.readingSize * 1.24
      font.weight: Font.DemiBold
      wrapMode: Text.Wrap
    }
  }
}
