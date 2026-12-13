import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Flickable {
  id: root

  required property var account
  property var updater: null
  property var service: null
  required property color foreground
  required property color muted
  required property color accent
  required property color accentAlt
  required property color background
  readonly property bool hasThemePreference: !!(service && service.useOmarchyTheme !== undefined)
  readonly property bool useOmarchyTheme: hasThemePreference && service.useOmarchyTheme
  readonly property color formSurface: useOmarchyTheme
    ? Qt.tint(background, Util.alpha(foreground, 0.045))
    : Qt.tint(background, Qt.rgba(0, 0, 0, 0.34))
  readonly property string displayFamily: "Adwaita Sans"
  readonly property var nativeBackend: service ? service.nativeBackend : null
  readonly property bool directSignIn: !!(nativeBackend && !service.connected)
  signal nativeSignInStarted()

  function submitDirect() {
    if (!directSignIn || !nativeBackend.canSignIn) return
    if (nativeBackend.login(directEmail.text, directPassword.text)) {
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
    width: Math.min(root.width - Style.space(24), Style.space(850))
    anchors.horizontalCenter: parent.horizontalCenter
    y: Style.space(18)
    columns: width >= Style.space(730) ? 2 : 1
    columnSpacing: Style.space(14)
    rowSpacing: Style.space(12)

    DeckSurface {
      objectName: "playerAppearance"
      visible: root.hasThemePreference
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.preferredHeight: appearance.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: appearance
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(10)

        CardHeading {
          Layout.fillWidth: true
          title: "Player theme"
          symbol: "󰏘"
          tone: root.accent
        }

        RowLayout {
          spacing: Style.space(8)

          Repeater {
            model: ["Album cover", "Omarchy theme"]

            Button {
              required property int index
              required property string modelData
              readonly property bool followsOmarchy: index === 1

              objectName: followsOmarchy ? "omarchyThemeOption" : "albumThemeOption"
              text: modelData
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.displayFamily
              radius: Style.space(8)
              bordered: true
              focusable: true
              selected: root.useOmarchyTheme === followsOmarchy
              Accessible.role: Accessible.RadioButton
              Accessible.checkable: true
              Accessible.checked: selected
              onClicked: if (root.hasThemePreference) root.service.useOmarchyTheme = followsOmarchy
            }
          }
        }
      }
    }

    DeckSurface {
      objectName: "nativePandoraAccount"
      Layout.fillHeight: true
      Layout.preferredWidth: Style.space(450)
      Layout.fillWidth: true
      Layout.preferredHeight: nativeSignIn.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: nativeSignIn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(11)

        CardHeading {
          Layout.fillWidth: true
          title: "Pandora account"
          symbol: "󰍂"
          tone: root.accent
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: !root.nativeBackend || !root.nativeBackend.ready ? "Starting the Pandora player…"
            : root.nativeBackend.signingOut ? "Signing out of Pandora…"
            : root.nativeBackend.restoring ? "Restoring your Pandora session…"
            : root.service.connected ? "Signed in. Choose a station in Micro-Pandora."
            : root.nativeBackend.checkingConnection ? "Checking Pandora without sending account details…"
            : root.nativeBackend.connectionChecked ? "Pandora is reachable. Sign in to check your account."
            : root.nativeBackend.pairing ? "Signing in…"
            : "Your password goes directly to Pandora. The desktop keyring can save your session so you stay signed in."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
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
          Layout.preferredHeight: Style.space(40)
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
          Layout.preferredHeight: Style.space(40)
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

        Flow {
          Layout.fillWidth: true
          Layout.preferredHeight: implicitHeight
          visible: root.directSignIn
          spacing: Style.space(10)

          Button {
            objectName: "nativeSignInButton"
            enabled: !!(root.directSignIn && root.nativeBackend.canSignIn && directEmail.text.trim() && directPassword.length)
            text: root.nativeBackend && root.nativeBackend.pairing ? "Signing in…" : "Sign in with Pandora"
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            onClicked: root.submitDirect()
          }

          Button {
            objectName: "checkPandoraConnectionButton"
            visible: root.directSignIn
            enabled: !!(root.directSignIn && root.nativeBackend.canSignIn)
            text: root.nativeBackend && root.nativeBackend.checkingConnection ? "Checking…" : "Check connection"
            foreground: root.foreground
            accent: root.accentAlt
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            tooltipText: "Check Pandora without sending your email or password"
            onClicked: root.nativeBackend.checkConnection()
          }
        }

        Button {
          objectName: "nativeSignOutButton"
          visible: !!(root.nativeBackend && (root.service.connected || root.nativeBackend.snapshot.savedSession
            || root.nativeBackend.signingOut))
          enabled: !!(root.nativeBackend && root.nativeBackend.ready && !root.nativeBackend.signingOut
            && !root.nativeBackend.restoring && !root.nativeBackend.pairing)
          text: root.nativeBackend && root.nativeBackend.signingOut ? "Signing out…" : "Sign out"
          foreground: root.foreground
          accent: root.accentAlt
          fontFamily: root.displayFamily
          radius: Style.space(8)
          bordered: true
          focusable: true
          onClicked: root.nativeBackend.signOut()
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.nativeBackend ? root.nativeBackend.error || root.nativeBackend.sessionNotice : ""
          color: root.nativeBackend && root.nativeBackend.error ? Commons.Color.urgent : root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }
      }
    }

    DeckSurface {
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.preferredWidth: Style.space(350)
      Layout.preferredHeight: launcher.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: launcher
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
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
          text: "Open Micro-Pandora from the Omarchy launcher as well as the music note in your bar."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        Button {
          objectName: "registerLauncherButton"
          text: "Add to app launcher"
          enabled: !!root.account && !root.account.registeringLauncher
          foreground: root.foreground
          accent: root.accentAlt
          fontFamily: root.displayFamily
          radius: Style.space(8)
          bordered: true
          focusable: true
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
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }
      }
    }

    DeckSurface {
      objectName: "lyricsPrivacyCard"
      visible: !!root.service
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.preferredHeight: lyricsPrefs.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: lyricsPrefs
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(10)

        CardHeading {
          Layout.fillWidth: true
          title: "Synced lyrics"
          symbol: "󰎈"
          tone: root.accentAlt
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: "When Lyrics is on and the full player is open, Micro-Pandora sends the playing track's artist, title, album, and duration over HTTPS to lrclib.net. Turning Lyrics off or closing the full player stops and cancels lookups."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        Button {
          objectName: "settingsLyricsButton"
          text: root.service && root.service.lyricsOn ? "Lyrics enabled" : "Lyrics disabled"
          enabled: !!root.service
          foreground: root.service && root.service.lyricsOn ? root.foreground : root.muted
          accent: root.accentAlt
          fontFamily: root.displayFamily
          radius: Style.space(8)
          bordered: true
          focusable: true
          background: root.service && root.service.lyricsOn ? Util.alpha(root.accentAlt, 0.14) : "transparent"
          Accessible.checkable: true
          Accessible.checked: !!(root.service && root.service.lyricsOn)
          onClicked: if (root.service) root.service.lyricsOn = !root.service.lyricsOn
        }
      }
    }

    DeckSurface {
      objectName: "appUpdates"
      visible: !!root.updater
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.preferredHeight: updates.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      emphasized: !!(root.updater && root.updater.updateAvailable)
      radius: Style.space(15)

      ColumnLayout {
        id: updates
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(10)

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
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.updater ? root.updater.message : ""
          color: root.updater && root.updater.failed ? Commons.Color.urgent : root.foreground
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          Button {
            objectName: "checkUpdatesButton"
            text: "Check for updates"
            enabled: !!(root.updater && root.updater.currentVersion && !root.updater.busy)
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.displayFamily
            radius: Style.space(8)
            focusable: true
            bordered: true
            onClicked: root.updater.check()
          }

          Button {
            visible: !!(root.updater && root.updater.updateAvailable)
            enabled: visible && !root.updater.busy
            objectName: "copyReleaseButton"
            text: "Copy release link"
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.displayFamily
            radius: Style.space(8)
            focusable: true
            bordered: true
            background: Util.alpha(root.accent, 0.17)
            onClicked: root.updater.copyReleaseLink()
          }
        }

        Button {
          objectName: "automaticUpdatesButton"
          text: root.updater && root.updater.automaticChecks
            ? "Automatic checks on" : "Automatic checks off"
          enabled: !!root.updater
          foreground: root.muted
          accent: root.accent
          fontFamily: root.displayFamily
          radius: Style.space(8)
          bordered: true
          focusable: true
          tooltipText: "Check GitHub for updates in the background"
          Accessible.checkable: true
          Accessible.checked: !!(root.updater && root.updater.automaticChecks)
          onClicked: root.updater.automaticChecks = !root.updater.automaticChecks
        }
      }
    }
  }
  component FieldLabel: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.displayFamily
    font.pixelSize: Style.font.bodySmall
    font.weight: Font.DemiBold
  }

  component AccountField: TextField {
    id: input
    font.family: root.displayFamily
    background: BorderSurface {
      radius: Style.space(8)
      color: Qt.tint(root.formSurface, Util.alpha(root.foreground, input.activeFocus ? 0.055 : 0.028))
      borderSpec: Border.flat(Util.alpha(root.accent, input.activeFocus ? 0.59 : 0.18), 1)
    }
  }

  component CardHeading: RowLayout {
    id: heading
    required property string title
    required property string symbol
    required property color tone
    spacing: Style.space(9)

    Rectangle {
      Layout.preferredWidth: Style.space(34)
      Layout.preferredHeight: Style.space(34)
      radius: Style.space(9)
      color: Util.alpha(heading.tone, 0.13)
      border.width: 1
      border.color: Util.alpha(heading.tone, 0.25)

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
      font.pixelSize: Style.font.display
      font.weight: Font.DemiBold
      elide: Text.ElideRight
    }
  }
}
