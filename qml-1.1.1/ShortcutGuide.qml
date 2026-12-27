pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui

FocusScope {
  id: guide

  required property color foreground
  required property color background
  required property color accent
  required property color secondaryAccent
  property int section: 0
  readonly property string primaryModifier: Qt.platform.os === "osx" ? "⌘" : "Ctrl"
  signal dismissed()

  readonly property var sections: [
    { title: "Player", rows: [
      ["Space", "Play or pause"], ["Media Stop", "Stop playback"], [primaryModifier + " + →", "Skip to the next song"],
      [primaryModifier + " + ↑ / ↓", "Adjust player volume"], ["M", "Mute or restore volume"],
      ["V  /  Alt + V", "Cycle visualizers or open the chooser"], ["L", "Toggle lyrics"], ["PgUp / PgDn", "Scroll live radio lyrics"],
      ["[  /  ]", "Shift lyric timing by 50 ms"], ["\\", "Reset lyric timing"],
      [primaryModifier + " + F", "Toggle full screen"],
      [Qt.platform.os === "osx" ? "⌘ + H  /  ⌘ + W" : Qt.platform.os === "linux" ? "Super + H  /  Ctrl + W" : "Ctrl + W",
       "Hide the player and keep playing"],
      [Qt.platform.os === "osx" ? "⌘ + Q" : "Ctrl + Shift + Q", "Quit Micro-Pandora and stop playback"],
      ["Esc", "Close the active view"], [primaryModifier + " + /", "Open or close shortcuts"]
    ] },
    { title: "Stations", rows: [
      ["F  or  /", "Find stations"], ["P", "Open preferences"],
      [primaryModifier + " + P", "Pin or unpin a station without switching playback"],
      ["Alt + 1 – 5", "All, Pinned, Recent, Local or Nationwide"],
      ["S", "Show or hide the station sidebar"],
      ["Tab  /  F6", "Cycle through My list, stations, and the player"],
      ["↑  /  ↓", "Move within the current section"],
      ["←  /  →", "Move between Search and Add; Right from a station closes the drawer"],
      ["Enter", "Play the highlighted station or open the focused action"]
    ] },
    { title: "Media keys", rows: Qt.platform.os !== "linux" ? [
      ["Play/Pause", "Play or pause from any window"], ["Next", "Skip when Pandora allows it"],
      ["Volume / Mute", "Adjust or mute system audio"]
    ] : [
      ["Play/Pause", "Play or pause from any window"], ["Next / Alt+Play", "Skip when Pandora allows it"],
      ["Shift + Play", "Switch media sources in Omarchy"], ["Volume / Mute", "Adjust or mute desktop audio"]
    ] }
  ]

  function selectSection(index) {
    section = (index + sections.length) % sections.length
    rowsView.contentY = 0
    const tab = tabRepeater.itemAt(section)
    if (tab) tab.forceActiveFocus(Qt.TabFocusReason)
  }

  onVisibleChanged: if (visible) selectSection(0)

  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape || (event.key === Qt.Key_Slash && (event.modifiers & Qt.ControlModifier))) {
      dismissed()
    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      if (closeButton.activeFocus) selectSection(section)
      else closeButton.forceActiveFocus(Qt.TabFocusReason)
    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
      const forward = event.key === (LayoutMirroring.enabled ? Qt.Key_Left : Qt.Key_Right)
      selectSection(section + (forward ? 1 : -1))
    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
      const distance = event.key === Qt.Key_Up || event.key === Qt.Key_Down ? Style.space(39) : rowsView.height
      const up = event.key === Qt.Key_Up || event.key === Qt.Key_PageUp
      rowsView.contentY = Math.max(0, Math.min(rowsView.contentHeight - rowsView.height, rowsView.contentY + (up ? -distance : distance)))
    } else {
      event.accepted = false
      return
    }
    event.accepted = true
  }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Qt.darker(guide.background, 1.37), 0.67)
    MouseArea { anchors.fill: parent; onClicked: guide.dismissed() }
    WheelHandler { onWheel: event => event.accepted = true }
  }

  DeckSurface {
    anchors.centerIn: parent
    width: Math.min(parent.width - Style.space(36), Style.space(662))
    height: Math.min(parent.height - Style.space(34), content.implicitHeight + Style.space(42))
    materialOpacity: 0.98
    baseColor: guide.background
    accent: guide.accent
    secondaryAccent: guide.secondaryAccent
    themed: true
    litEdge: true
    emphasized: true
    radius: Style.space(18)
    Accessible.role: Accessible.Dialog
    Accessible.name: "Keyboard shortcuts"

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

    ColumnLayout {
      id: content
      anchors.fill: parent
      anchors.margins: Style.space(21)
      spacing: Style.space(12)

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(14)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: "Keyboard shortcuts"
          color: guide.foreground
          font.family: "Adwaita Sans"
          font.pixelSize: Style.font.display * 1.28
          font.weight: Font.DemiBold
        }

        TransportButton {
          id: closeButton
          objectName: "closeShortcutGuide"
          focusable: true
          KeyNavigation.priority: KeyNavigation.BeforeItem
          KeyNavigation.tab: tabRepeater.itemAt(guide.section)
          KeyNavigation.backtab: tabRepeater.itemAt(guide.section)
          glyphText: "󰅖"
          foreground: guide.foreground
          accent: guide.accent
          tooltipText: "Close keyboard shortcuts"
          onClicked: guide.dismissed()
        }
      }

      RowLayout {
        spacing: Style.space(5)
        Accessible.role: Accessible.PageTabList
        Accessible.name: "Shortcut categories"

        Repeater {
          id: tabRepeater
          model: guide.sections
          PlayerButton {
            required property int index
            required property var modelData
            objectName: "shortcutCategory_" + index
            text: modelData.title
            fontFamily: "Adwaita Sans"
            fontSize: Style.font.title * 1.10
            horizontalPadding: Style.space(13)
            verticalPadding: Style.space(6)
            radius: Style.space(7)
            active: guide.section === index
            focusable: true
            KeyNavigation.priority: KeyNavigation.BeforeItem
            KeyNavigation.tab: closeButton
            KeyNavigation.backtab: closeButton
            Accessible.role: Accessible.PageTab
            Accessible.name: text
            Accessible.selected: active
            Accessible.onPressAction: guide.selectSection(index)
            foreground: guide.foreground
            accent: guide.accent
            color: Util.alpha(guide.accent, active ? 0.20 : hot ? 0.12 : 0.035)
            borderSpec: Border.flat(Util.alpha(guide.accent, activeFocus ? 0.77 : active ? 0.47 : 0.15), 1)
            onClicked: guide.selectSection(index)
          }
        }
      }

      Flickable {
        id: rowsView
        objectName: "shortcutRows"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: rows.implicitHeight
        contentWidth: width
        contentHeight: rows.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar { id: rowScroll; policy: Controls.ScrollBar.AsNeeded }

        Column {
          id: rows
          width: rowsView.width - (rowScroll.visible ? rowScroll.width + Style.space(4) : 0)

          Repeater {
            model: guide.sections[guide.section].rows
            Item {
              id: row
              required property var modelData
              width: rows.width
              height: Math.max(Style.space(41), actionLabel.implicitHeight + Style.space(12))
              Accessible.role: Accessible.StaticText
              Accessible.name: modelData[0] + ", " + modelData[1]

              Rectangle {
                width: parent.width
                height: 1
                color: Util.alpha(guide.foreground, 0.10)
              }

              Item {
                width: Style.space(162)
                height: parent.height
                Rectangle {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(2)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(Style.space(35), keyLabel.implicitWidth + Style.space(16))
                  height: Style.space(29)
                  radius: Style.space(6)
                  color: Util.alpha(guide.secondaryAccent, 0.095)
                  border.width: 1
                  border.color: Util.alpha(guide.secondaryAccent, 0.30)
                  Text {
                    id: keyLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: row.modelData[0]
                    color: guide.foreground
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body * 1.04
                    Accessible.ignored: true
                  }
                }
              }

              Text {
                id: actionLabel
                anchors.left: parent.left
                anchors.leftMargin: Style.space(166)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.modelData[1]
                color: guide.foreground
                font.family: "Adwaita Sans"
                font.pixelSize: Style.font.title * 1.17
                wrapMode: Text.WordWrap
                Accessible.ignored: true
              }
            }
          }
        }
      }
    }
  }
}
