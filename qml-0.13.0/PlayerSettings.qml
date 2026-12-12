import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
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
  readonly property bool unavailableMode: !!(service && service.unavailableMode)
  readonly property bool nativeMode: !!(service && service.nativeMode)
  readonly property var nativeBackend: nativeMode && service ? service.nativeBackend : null
  readonly property bool legacyMode: service && service.effectiveBackend !== undefined ? service.legacyActive : !nativeMode
  readonly property bool directSignIn: !!(nativeBackend && nativeBackend.direct && !service.connected)
  signal nativeSignInStarted()

  function submitDirect() {
    if (!directSignIn || !nativeBackend.canSignIn) return
    if (nativeBackend.login(directEmail.text, directPassword.text)) {
      directPassword.clear()
      nativeSignInStarted()
    }
  }
  readonly property bool formReady: legacyMode && !!(account && account.ready)
  readonly property bool busy: !!(account && account.busy)

  property bool playlistEditorOpen: false
  property var selectedPlaylists: ({})
  property int selectedCount: 0
  property bool confirmDelete: false
  readonly property bool deletingPlaylists: !!(service && service.deletingPlaylists)
  property bool showPlaylistResult: true
  readonly property var playlistResult: showPlaylistResult && service ? service.playlistDeletion : null
  readonly property string playlistMessage: deletingPlaylists ? "Deleting playlists from Pandora…"
    : playlistResult ? playlistResult.message : ""
  readonly property bool playlistMessageFailed: !!(playlistResult && playlistResult.failed)
  property string playlistFilter: ""

  clip: true
  contentWidth: width
  contentHeight: layout.implicitHeight + Style.space(36)
  boundsBehavior: Flickable.StopAtBounds
  Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

  onLegacyModeChanged: if (!legacyMode) {
    if (passwordField) passwordField.clear()
    playlistEditorOpen = false
    confirmDelete = false
    clearSelection()
  }

  onPlaylistEditorOpenChanged: {
    if (!playlistEditorOpen) playlistFilter = ""
  }

  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onPlaylistDeletionChanged() {
      const result = root.service.playlistDeletion
      if (!result) return
      root.showPlaylistResult = true
      root.confirmDelete = false
      const next = Object.assign({}, root.selectedPlaylists)
      for (const id of result.deleted) delete next[id]
      root.selectedPlaylists = next
      root.updateSelectedCount()
    }
    function onStationsChanged() {
      var list = root.getStationsList()
      var valid = {}
      for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].id) valid[String(list[i].id)] = true
      }
      var next = {}
      var changed = false
      for (var k in root.selectedPlaylists) {
        if (valid[k]) next[k] = true
        else changed = true
      }
      if (changed) {
        root.selectedPlaylists = next
        root.updateSelectedCount()
      }
    }
  }

  function getStationsList() {
    if (!service || !Array.isArray(service.stations)) return []
    return service.stations
  }

  function filteredStations() {
    var all = getStationsList()
    if (!playlistFilter) return all
    var query = playlistFilter.toLowerCase()
    var out = []
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      if (s && s.name && s.name.toLowerCase().indexOf(query) !== -1) {
        out.push(s)
      }
    }
    return out
  }

  function isPlaylistSelected(id) {
    return !!selectedPlaylists[String(id)]
  }

  function togglePlaylist(id) {
    var sid = String(id)
    var next = {}
    for (var k in selectedPlaylists) next[k] = true
    if (next[sid]) delete next[sid]
    else next[sid] = true
    selectedPlaylists = next
    updateSelectedCount()
  }

  function selectAllFiltered() {
    var list = filteredStations()
    var next = {}
    for (var k in selectedPlaylists) next[k] = true
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      if (s && s.name !== "QuickMix") {
        next[String(s.id)] = true
      }
    }
    selectedPlaylists = next
    updateSelectedCount()
  }

  function clearSelection() {
    selectedPlaylists = ({})
    updateSelectedCount()
  }

  function updateSelectedCount() {
    var count = 0
    for (var k in selectedPlaylists) count++
    selectedCount = count
  }

  function executeDelete() {
    if (service && typeof service.deletePlaylists === "function")
      service.deletePlaylists(Object.keys(selectedPlaylists))
  }

  function submit() {
    if (!formReady || busy || account.changingWindow) return
    var email = emailField.text.trim()
    if (!email) return
    if (passwordField.text) {
      if (account.save(email, passwordField.text)) passwordField.clear()
    } else if (email === account.email) {
      account.connectAccount()
    }
  }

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
      objectName: "playbackSetup"
      visible: root.unavailableMode
      Layout.fillWidth: true
      Layout.preferredHeight: setupDetails.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: setupDetails
        anchors.fill: parent
        anchors.margins: Style.space(21)
        spacing: Style.space(11)

        CardHeading {
          Layout.fillWidth: true
          title: "Playback setup"
          symbol: "󰎇"
          tone: root.accent
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          objectName: "playbackSetupMessage"
          text: root.service && root.service.preferredSource === "pithos"
            ? "Pithos is unavailable. Check again after installing it, or choose Micro-Pandora under Playback source."
            : "The Pandora sign-in address is invalid. Check the plugin configuration."
              + (root.service && root.service.pithosInstalled ? " You can also select Pithos under Playback source." : "")
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        Button {
          objectName: "checkPlaybackSourcesButton"
          text: "Check again"
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.displayFamily
          radius: Style.space(8)
          bordered: true
          focusable: true
          onClicked: root.service.checkPlaybackSources()
        }
      }
    }

    DeckSurface {
      objectName: "nativePandoraAccount"
      visible: root.nativeMode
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
            : root.nativeBackend.connectionChecked ? "Pandora issued a sign-in cookie. This check did not test your account."
            : root.nativeBackend.direct ? (root.nativeBackend.pairing ? "Signing in…" : "Experimental sign-in sends your credentials directly to Pandora. Only the session token is saved in the desktop keyring.")
            : root.nativeBackend.activationCode ? "Visit this address on a device signed in to Pandora and enter the code to approve Micro-Pandora."
            : root.nativeBackend.pairing ? "Requesting a sign-in code…"
            : "Get a code to approve this player on a device signed in to Pandora. Your stations will appear here after you approve access."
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
          visible: !!(root.nativeBackend && !root.service.connected && !root.nativeBackend.activationCode)
          spacing: Style.space(10)

          Button {
            objectName: "nativeSignInButton"
            enabled: !!(root.nativeBackend && root.nativeBackend.canSignIn &&
              (!root.directSignIn || (directEmail.text.trim() && directPassword.length > 0)))
            text: root.nativeBackend && root.nativeBackend.pairing
              ? (root.directSignIn ? "Signing in…" : "Starting sign-in…") : "Sign in with Pandora"
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            onClicked: {
              if (root.directSignIn) root.submitDirect()
              else if (root.nativeBackend.pair()) root.nativeSignInStarted()
            }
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
          objectName: "pandoraActivationUrl"
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.nativeBackend ? root.nativeBackend.activationUrl : ""
          color: root.foreground
          font.family: root.displayFamily
          font.pixelSize: Style.font.subtitle
          wrapMode: Text.Wrap
        }

        Text {
          objectName: "pandoraActivationCode"
          Layout.fillWidth: true
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.nativeBackend ? root.nativeBackend.activationCode : ""
          color: root.accent
          font.family: root.displayFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: Style.space(2)
          wrapMode: Text.Wrap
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
      objectName: "pithosAccount"
      visible: root.legacyMode
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.preferredWidth: Style.space(450)
      Layout.preferredHeight: signIn.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accent
      themed: true
      emphasized: true
      radius: Style.space(15)

      ColumnLayout {
        id: signIn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(11)

        RowLayout {
          Layout.fillWidth: true

          CardHeading {
            Layout.fillWidth: true
            title: "Pandora account"
            symbol: "󰍂"
            tone: root.accent
          }

          Rectangle {
            visible: root.account && root.account.hasStations
            Layout.preferredWidth: connectionStatus.implicitWidth + Style.space(19)
            Layout.preferredHeight: Style.space(25)
            radius: height / 2
            color: Util.alpha(root.accentAlt, 0.13)
            border.width: 1
            border.color: Util.alpha(root.accentAlt, 0.23)

            Text {
              id: connectionStatus
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Connected"
              color: root.accentAlt
              font.family: root.displayFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
            }
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.account && root.account.hasStations
            ? "Saving different credentials reconnects playback."
            : "Sign in to load your stations. Your password is saved in the desktop keyring."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        FieldLabel {
          text: "Pandora email"
        }

        AccountField {
          id: emailField
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(40)
          enabled: root.formReady && !root.busy
          text: root.account ? root.account.email : ""
          placeholderText: "Email address"
          Accessible.name: "Pandora email"
          maximumLength: 320
          inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoPredictiveText
          foreground: root.foreground
          accent: root.accent
          onAccepted: passwordField.forceActiveFocus()
        }

        FieldLabel {
          text: "Pandora password"
        }

        AccountField {
          id: passwordField
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(40)
          enabled: root.formReady && !root.busy
          placeholderText: "Password"
          Accessible.name: "Pandora password"
          password: true
          rightPadding: revealPassword.visible ? revealPassword.width + Style.space(8) : horizontalPadding
          inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
          maximumLength: 4096
          foreground: root.foreground
          accent: root.accent
          onAccepted: {
            revealed = false
            root.submit()
          }
          onTextChanged: if (!text) revealed = false

          TransportButton {
            id: revealPassword
            anchors.right: parent.right
            anchors.rightMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            visible: passwordField.length > 0
            controlSize: Style.space(29)
            glyphText: passwordField.revealed ? "󰍶" : "󰈈"
            foreground: root.accentAlt
            accent: root.accentAlt
            tooltipText: passwordField.revealed ? "Hide password" : "Show password"
            Accessible.checkable: true
            Accessible.checked: passwordField.revealed
            onClicked: passwordField.revealed = !passwordField.revealed
          }
        }

        Button {
          text: root.busy ? "Connecting…" : passwordField.length ? "Save and connect"
            : root.account && root.account.hasStations ? "Reconnect" : "Connect"
          enabled: root.formReady && !root.busy && !root.account.changingWindow &&
            emailField.text.trim() !== "" && (passwordField.length > 0 || emailField.text.trim() === root.account.email)
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.displayFamily
          radius: Style.space(8)
          horizontalPadding: Style.space(13)
          background: Util.alpha(root.accent, 0.13)
          bordered: true
          focusable: true
          onClicked: root.submit()
        }

        Text {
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
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.preferredWidth: Style.space(350)
      Layout.preferredHeight: backend.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: backend
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(11)

        CardHeading {
          Layout.fillWidth: true
          title: "Playback source"
          symbol: "󰎇"
          tone: root.accentAlt
        }

        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          visible: !!(root.service && (root.service.pithosInstalled || root.service.preferredSource === "pithos"))

          Repeater {
            model: [
              { value: "pandora", label: "Micro-Pandora" },
              { value: "pithos", label: "Pithos" }
            ]
            Button {
              required property var modelData
              objectName: "playbackSource_" + modelData.value
              text: modelData.label
              enabled: modelData.value !== "pithos" || !!(root.service && root.service.pithosInstalled)
              opacity: enabled ? 1 : 0.5
              selected: !!(root.service && root.service.preferredSource === modelData.value)
              foreground: root.foreground
              accent: root.accentAlt
              fontFamily: root.displayFamily
              radius: Style.space(8)
              bordered: true
              focusable: true
              Accessible.role: Accessible.RadioButton
              Accessible.checkable: true
              Accessible.checked: selected
              onClicked: root.service.chooseBackend(modelData.value)
            }
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.nativeMode ? "Micro-Pandora plays your stations directly after you sign in."
            : root.service && root.service.effectiveBackend === "checking" ? "Checking for Pithos…"
            : root.unavailableMode ? "Choose a playback source in Settings."
            : root.account && root.account.checked && root.account.missing.length
              ? "Pithos setup needs " + root.account.missing.join(", ") + "."
              : "Using Pithos for playback and station controls."
          color: root.muted
          font.family: root.displayFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        Flow {
          Layout.fillWidth: true
          spacing: Style.space(8)

          Button {
            visible: root.formReady
            enabled: !root.busy && !root.account.changingWindow
            text: root.account && root.account.showBackend ? "Hide Pithos window" : "Show Pithos window"
            foreground: root.accentAlt
            accent: root.accentAlt
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            onClicked: root.account.setWindowVisible(!root.account.showBackend)
          }

          Button {
            visible: root.legacyMode
            text: "Check setup"
            enabled: !!root.account && !root.busy
            foreground: root.foreground
            accent: root.accentAlt
            fontFamily: root.displayFamily
            radius: Style.space(8)
            bordered: true
            focusable: true
            onClicked: root.account.refresh()
          }
        }

        Button {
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
      }
    }

    DeckSurface {
      objectName: "playlistManager"
      visible: root.legacyMode
      Layout.columnSpan: layout.columns
      Layout.fillWidth: true
      Layout.preferredHeight: playlistColumn.implicitHeight + Style.space(42)
      baseColor: root.formSurface
      accent: root.accentAlt
      themed: true
      radius: Style.space(15)

      ColumnLayout {
        id: playlistColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(21)
        spacing: Style.space(12)

        RowLayout {
          Layout.fillWidth: true

          CardHeading {
            Layout.fillWidth: true
            title: root.playlistEditorOpen ? "Edit playlists" : "Playlists & stations"
            symbol: "󰎇"
            tone: root.accentAlt
          }

          Button {
            visible: root.playlistEditorOpen
            text: "Done"
            foreground: root.foreground
            accent: root.accent
            focusable: true
            bordered: true
            radius: Style.space(8)
            onClicked: {
              root.playlistEditorOpen = false
              root.confirmDelete = false
              root.showPlaylistResult = false
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          visible: !root.playlistEditorOpen
          spacing: Style.space(10)

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "Remove auto-generated or unwanted stations that clutter your Pandora account."
            color: root.muted
            font.family: root.displayFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.WordWrap
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(12)

            Button {
              text: "Edit playlists"
              iconText: "󰏫"
              enabled: root.formReady && root.getStationsList().length > 0
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.displayFamily
              focusable: true
              bordered: true
              radius: Style.space(8)
              onClicked: {
                root.playlistEditorOpen = true
                root.confirmDelete = false
                root.showPlaylistResult = true
              }
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.getStationsList().length + " playlists in library"
              color: root.muted
              font.family: root.displayFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          visible: root.playlistEditorOpen
          spacing: Style.space(10)

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "Check the playlists you want to remove, then click Delete Selected."
            color: root.muted
            font.family: root.displayFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.WordWrap
          }

          Flow {
            Layout.fillWidth: true
            spacing: Style.space(8)

            AccountField {
              id: filterField
              width: Math.max(Style.space(180), parent.width - Style.space(220))
              height: Style.space(38)
              foreground: root.foreground
              accent: root.accent
              placeholderText: "Search playlists…"
              Accessible.name: "Search playlists"
              text: root.playlistFilter
              onTextEdited: root.playlistFilter = text
            }

            Button {
              text: "Select all"
              foreground: root.foreground
              accent: root.accent
              focusable: true
              bordered: true
              radius: Style.space(8)
              onClicked: root.selectAllFiltered()
            }

            Button {
              text: "Clear"
              visible: root.selectedCount > 0
              foreground: root.muted
              accent: root.accentAlt
              focusable: true
              bordered: true
              radius: Style.space(8)
              onClicked: root.clearSelection()
            }

            Rectangle {
              visible: root.selectedCount > 0
              height: Style.space(32)
              width: selectedText.implicitWidth + Style.space(18)
              radius: height / 2
              color: Util.alpha(root.accent, 0.16)
              border.width: 1
              border.color: Util.alpha(root.accent, 0.35)

              Text {
                id: selectedText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.selectedCount + " selected"
                color: root.accent
                font.family: root.displayFamily
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
              }
            }
          }

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Style.space(280)
            radius: Style.space(10)
            color: Qt.rgba(0, 0, 0, 0.25)
            border.width: 1
            border.color: Util.alpha(root.foreground, 0.08)
            clip: true

            Flickable {
              id: listFlick
              anchors.fill: parent
              anchors.margins: Style.space(6)
              contentWidth: width
              contentHeight: itemsCol.implicitHeight
              boundsBehavior: Flickable.StopAtBounds
              Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

              ColumnLayout {
                id: itemsCol
                width: parent.width
                spacing: Style.space(2)

                Repeater {
                  model: root.filteredStations()
                  delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: Style.space(40)
                    radius: Style.space(7)
                    readonly property bool isQuickMix: modelData.name === "QuickMix"
                    readonly property bool isSelected: root.isPlaylistSelected(modelData.id)
                    color: rowMouse.containsMouse
                      ? Util.alpha(root.foreground, 0.07)
                      : isSelected ? Util.alpha(root.accent, 0.12) : "transparent"

                    MouseArea {
                      id: rowMouse
                      anchors.fill: parent
                      hoverEnabled: !rowItem.isQuickMix
                      cursorShape: rowItem.isQuickMix ? Qt.ArrowCursor : Qt.PointingHandCursor
                      enabled: !rowItem.isQuickMix && !root.deletingPlaylists
                      onClicked: root.togglePlaylist(rowItem.modelData.id)
                    }

                    RowLayout {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(10)
                      anchors.rightMargin: Style.space(10)
                      spacing: Style.space(12)

                      Rectangle {
                        Layout.preferredWidth: Style.space(20)
                        Layout.preferredHeight: Style.space(20)
                        radius: Style.space(5)
                        color: rowItem.isQuickMix
                          ? Util.alpha(root.muted, 0.1)
                          : rowItem.isSelected ? root.accent : "transparent"
                        border.width: 1.5
                        border.color: rowItem.isQuickMix
                          ? Util.alpha(root.muted, 0.25)
                          : rowItem.isSelected ? root.accent : root.muted

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: rowItem.isQuickMix ? "󰌾" : "󰄬"
                          color: rowItem.isQuickMix ? root.muted
                            : (root.accent.hslLightness > 0.45 ? "#0b0d10" : "#ffffff")
                          font.family: Style.font.family
                          font.pixelSize: Style.space(12)
                          font.weight: Font.Bold
                          visible: rowItem.isQuickMix || rowItem.isSelected
                        }
                      }

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: rowItem.modelData.name || "Station"
                        color: rowItem.isQuickMix ? root.muted : root.foreground
                        font.family: root.displayFamily
                        font.pixelSize: Style.font.body
                        font.weight: rowItem.isSelected ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                      }

                      Rectangle {
                        visible: rowItem.isQuickMix
                        Layout.preferredHeight: Style.space(22)
                        Layout.preferredWidth: qmLabel.implicitWidth + Style.space(14)
                        radius: height / 2
                        color: Util.alpha(root.muted, 0.12)

                        Text {
                          id: qmLabel
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "Default"
                          color: root.muted
                          font.family: root.displayFamily
                          font.pixelSize: Style.font.caption
                        }
                      }
                    }
                  }
                }

                Text {
                  visible: root.filteredStations().length === 0
                  Layout.fillWidth: true
                  Layout.topMargin: Style.space(20)
                  Layout.bottomMargin: Style.space(20)
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: root.playlistFilter ? "No playlists matching \"" + root.playlistFilter + "\"" : "No playlists found."
                  color: root.muted
                  font.family: root.displayFamily
                  font.pixelSize: Style.font.body
                }
              }
            }
          }

          Text {
            Layout.fillWidth: true
            visible: text !== ""
            textFormat: Text.PlainText
            text: root.playlistMessage
            color: root.playlistMessageFailed ? Commons.Color.urgent : root.accentAlt
            font.family: root.displayFamily
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
          }

          Flow {
            Layout.fillWidth: true
            spacing: Style.space(10)

            Button {
              visible: !root.confirmDelete
              text: root.deletingPlaylists
                ? "Deleting playlists…"
                : root.selectedCount > 0 ? "Delete selected (" + root.selectedCount + ")" : "Delete selected playlists"
              enabled: root.selectedCount > 0 && !root.deletingPlaylists
              foreground: root.selectedCount > 0 ? Commons.Color.urgent : root.muted
              accent: Commons.Color.urgent
              background: root.selectedCount > 0 ? Util.alpha(Commons.Color.urgent, 0.15) : "transparent"
              bordered: true
              focusable: true
              radius: Style.space(8)
              onClicked: root.confirmDelete = true
            }

            Flow {
              visible: root.confirmDelete
              width: parent.width
              spacing: Style.space(10)

              Text {
                width: Math.min(implicitWidth, parent.width)
                height: Style.space(34)
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: "Permanently delete " + root.selectedCount + " playlist" + (root.selectedCount > 1 ? "s" : "") + " from Pandora?"
                color: Commons.Color.urgent
                font.family: root.displayFamily
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
              }

              Button {
                text: root.deletingPlaylists ? "Deleting…" : "Yes, delete"
                enabled: !root.deletingPlaylists
                foreground: "#ffffff"
                accent: Commons.Color.urgent
                background: Commons.Color.urgent
                bordered: true
                focusable: true
                radius: Style.space(8)
                onClicked: root.executeDelete()
              }

              Button {
                text: "Cancel"
                enabled: !root.deletingPlaylists
                foreground: root.foreground
                accent: root.accentAlt
                focusable: true
                bordered: true
                radius: Style.space(8)
                onClicked: root.confirmDelete = false
              }
            }
          }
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
