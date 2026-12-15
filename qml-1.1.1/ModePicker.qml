pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui

Item {
  id: root

  required property var modes
  required property int current
  required property color foreground
  required property color muted
  required property color accent
  property color controlSurface: "#05070a"
  property real slotWidth: Style.space(74)
  property bool compactStyle: false
  property bool menuOpen: false
  property bool returnToTrigger: false
  property int highlighted: current
  readonly property bool isOff: currentLabel === "Off"
  readonly property string currentLabel: current >= 0 && current < modes.length
    ? String(modes[current] || "") : ""
  readonly property bool popupOpen: menuOpen

  signal chosen(int mode)

  function modeGlyph(name) {
    switch (name) {
      case "Spectrum": return "󰄧"
      case "Mirror": return "󰥛"
      case "Orbit": return "󰀘"
      case "Starling": return "󱗆"
      case "Echo": return "󰋁"
      case "Nebula": return "󰙴"
      case "Prism": return "󰜋"
      case "Random": return "󰒟"
      case "Off": return "󰎊"
      default: return "󰈮"
    }
  }

  function modeHint(name) {
    switch (name) {
      case "Spectrum": return "Harmonic bars"
      case "Mirror": return "Liquid waves"
      case "Orbit": return "Celestial rings"
      case "Starling": return "Banking flock"
      case "Echo": return "32 bars · ridges"
      case "Nebula": return "Drifting aurora"
      case "Prism": return "Bass below · treble above"
      case "Random": return "Shuffle every 30 seconds"
      case "Off": return "Hide visualizer"
      default: return ""
    }
  }

  function popupContains(item, point) {
    return menuSurface.contains(menuSurface.mapFromItem(item, point.x, point.y))
  }

  function openMenu(fromKeyboard) {
    returnToTrigger = !!fromKeyboard
    highlighted = current
    menuOpen = true
    menuColumn.forceActiveFocus()
  }

  function close() {
    if (!menuOpen) return
    menuOpen = false
    if (returnToTrigger) pill.forceActiveFocus(Qt.TabFocusReason)
  }

  onVisibleChanged: if (!visible) menuOpen = false

  implicitWidth: Math.max(Style.space(128), triggerRow.implicitWidth + Style.space(22))
  implicitHeight: Style.space(37)

  BorderSurface {
    id: pill
    objectName: "visualizerMenuTrigger"
    activeFocusOnTab: true
    Keys.onReturnPressed: root.openMenu(true)
    Keys.onEnterPressed: root.openMenu(true)
    Keys.onSpacePressed: root.openMenu(true)
    Keys.onDownPressed: root.openMenu(true)
    anchors.fill: parent
    radius: Style.space(root.compactStyle ? 8 : 12)
    color: root.compactStyle
      ? Qt.tint(Util.alpha(root.foreground, triggerHover.hovered || root.menuOpen ? 0.14 : 0.07),
        Util.alpha(root.accent, triggerHover.hovered || root.menuOpen ? 0.10 : 0.04))
      : !root.isOff
      ? Qt.tint(Util.alpha(root.controlSurface, 0.62), Util.alpha(root.accent, triggerHover.hovered || root.menuOpen ? 0.24 : 0.14))
      : Util.alpha(root.controlSurface, triggerHover.hovered || root.menuOpen ? 0.72 : 0.62)
    borderSpec: Border.flat(
      pill.activeFocus || root.menuOpen || !root.isOff
        ? Util.alpha(root.accent, pill.activeFocus ? 0.85 : root.menuOpen ? 0.58 : 0.36)
        : Util.alpha(root.foreground, triggerHover.hovered ? 0.26 : 0.15), 1)

    Behavior on color { ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

    Row {
      id: triggerRow
      anchors.centerIn: parent
      spacing: Style.space(7)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.modeGlyph(root.currentLabel)
        color: root.isOff ? root.muted : root.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        Behavior on color { ColorAnimation { duration: Style.duration(180) } }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.currentLabel
        color: root.isOff ? root.muted : root.foreground
        font.family: "Adwaita Sans"
        font.pixelSize: Style.font.title
        font.weight: root.isOff ? Font.Normal : Font.DemiBold
        Behavior on color { ColorAnimation { duration: Style.duration(180) } }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰅀"
        color: root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        rotation: root.menuOpen ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      }
    }

    HoverHandler { id: triggerHover }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        if (root.menuOpen) root.close()
        else root.openMenu()
      }
    }

    Accessible.role: Accessible.ComboBox
    Accessible.name: "Visualizer: " + root.currentLabel
    Accessible.onPressAction: root.menuOpen ? root.close() : root.openMenu(true)

    PanelToolTip {
      visible: triggerHover.hovered && !root.menuOpen
      text: root.currentLabel === "Random" ? "Shuffle all seven visualizers every 30 seconds"
        : root.currentLabel === "Nebula"
        ? "Bass widens the cloud, mids lift its folds, treble stretches the stars · V to cycle"
        : (root.isOff ? "Visualizer off" : root.currentLabel + " visualizer") + " · Alt+V to choose · V to cycle"
      fontFamily: Style.font.family
    }
  }

  BorderSurface {
    id: menuSurface
    z: 100
    x: LayoutMirroring.enabled ? 0 : Math.min(0, root.width - width)
    y: root.height + Style.space(6)
    width: Style.space(329)
    height: menuColumn.implicitHeight + Style.space(12)
    radius: Style.space(13)
    color: Qt.tint(Util.alpha(root.controlSurface, 0.96), Util.alpha(root.accent, 0.06))
    borderSpec: Border.flat(Util.alpha(root.foreground, 0.16), 1)
    opacity: root.menuOpen ? 1 : 0
    scale: root.menuOpen ? 1 : 0.96
    transformOrigin: Item.Top
    visible: opacity > 0.01
    enabled: root.menuOpen

    Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

    // Block clicks inside menu padding from dismissing
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
    }

    ColumnLayout {
      id: menuColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(6)
      spacing: Style.space(2)
      focus: root.menuOpen

      Keys.onPressed: function(event) {
        if (!root.menuOpen) return
        if (event.key === Qt.Key_Escape) {
          root.close()
          event.accepted = true
        } else if (event.key === Qt.Key_Down || event.text === "j") {
          root.highlighted = (root.highlighted + 1) % root.modes.length
          event.accepted = true
        } else if (event.key === Qt.Key_Up || event.text === "k") {
          root.highlighted = (root.highlighted - 1 + root.modes.length) % root.modes.length
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
          if (root.highlighted >= 0 && root.highlighted < root.modes.length) {
            root.chosen(root.highlighted)
            root.close()
          }
          event.accepted = true
        }
      }

      Repeater {
        model: root.modes

        Item {
          id: entryWrap
          objectName: "modeOption_" + modelData
          required property int index
          required property string modelData
          readonly property bool isOffRow: modelData === "Off"
          readonly property bool selected: index === root.current
          readonly property bool hot: rowHover.hovered || index === root.highlighted
          Accessible.role: Accessible.MenuItem
          Accessible.name: modelData
          Accessible.description: root.modeHint(modelData)
          Accessible.selected: selected
          Accessible.onPressAction: {
            root.chosen(index)
            root.close()
          }
          Layout.fillWidth: true
          Layout.preferredHeight: (isOffRow && index > 0 ? Style.space(7) : 0) + Style.space(39)

          Rectangle {
            visible: entryWrap.isOffRow && entryWrap.index > 0
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Style.space(2)
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            height: 1
            color: Util.alpha(root.foreground, 0.10)
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Style.space(39)
            radius: Style.space(9)
            color: entryWrap.selected
              ? Util.alpha(root.accent, 0.22)
              : entryWrap.hot ? Util.alpha(root.accent, 0.11) : "transparent"
            border.width: entryWrap.selected ? 1 : 0
            border.color: Util.alpha(root.accent, 0.38)

            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(9)

              Text {
                textFormat: Text.PlainText
                text: root.modeGlyph(entryWrap.modelData)
                color: entryWrap.selected ? root.accent : entryWrap.isOffRow ? root.muted : root.foreground
                opacity: entryWrap.selected ? 1 : 0.82
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Text {
                Layout.minimumWidth: implicitWidth
                textFormat: Text.PlainText
                text: entryWrap.modelData
                color: entryWrap.selected ? root.foreground : entryWrap.isOffRow ? root.muted : root.foreground
                font.family: "Adwaita Sans"
                font.pixelSize: Style.font.title
                font.weight: entryWrap.selected ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
              }

              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.modeHint(entryWrap.modelData)
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                color: root.muted
                opacity: 1
                font.family: "Adwaita Sans"
                font.pixelSize: Style.font.title
              }

              Text {
                textFormat: Text.PlainText
                text: "󰄬"
                visible: entryWrap.selected
                color: root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }

            HoverHandler {
              id: rowHover
              onHoveredChanged: if (hovered) root.highlighted = entryWrap.index
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.chosen(entryWrap.index)
                root.close()
              }
            }
          }
        }
      }
    }
  }
}
