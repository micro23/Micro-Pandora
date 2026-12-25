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
  property string effectName: ""
  property bool compactStyle: false
  property bool touchLayout: false
  // Nine rows must fit even at the desktop minimum of 560 × 400.
  // mapToItem alone does not notify bindings when a toolbar moves.
  readonly property point sceneOrigin: {
    let left = 0, top = 0
    for (let item = root; item; item = item.parent) {
      left += item.x
      top += item.y
    }
    return Qt.point(left, top)
  }
  readonly property real room: Window.window
    ? Window.window.height - sceneOrigin.y - height - Style.space(14) : 500
  readonly property real rowHeight: touchLayout ? 44 : Math.min(Style.space(41),
    Math.max(26, Math.floor((room - Style.space(19) - (modes.length - 1) * Style.space(2)) / Math.max(1, modes.length))))
  readonly property bool shuffling: currentLabel === "Random" && !!effectName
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
      case "Echo": return "Rolling ridges"
      case "Nebula": return "Drifting aurora"
      case "Prism": return "Split light"
      case "Random": return shuffling ? "Now · " + effectName : "Shuffle every 30s"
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
    radius: root.touchLayout ? 18 : Style.space(root.compactStyle ? 8 : 12)
    readonly property color surface: root.compactStyle
      ? Util.alpha(root.foreground, 0.07) : Util.alpha(root.controlSurface, 0.78)
    color: triggerHover.hovered || root.menuOpen
      ? Qt.tint(surface, Util.alpha(root.accent, 0.09)) : surface
    borderSpec: Border.flat(pill.activeFocus || root.menuOpen
      ? Util.alpha(root.accent, pill.activeFocus ? 0.85 : 0.55)
      : Util.alpha(root.foreground, triggerHover.hovered ? 0.26 : 0.14), 1)

    Behavior on color { ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

    Row {
      id: triggerRow
      anchors.centerIn: parent
      spacing: root.touchLayout ? 5 : Style.space(7)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.modeGlyph(root.currentLabel)
        color: root.isOff ? root.muted : root.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.title * 1.15
        Behavior on color { ColorAnimation { duration: Style.duration(180) } }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.shuffling ? root.effectName : root.currentLabel
        color: root.isOff ? root.muted : root.foreground
        font.family: "Adwaita Sans"
        font.pixelSize: root.touchLayout ? 14 : Style.font.title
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
    Accessible.name: "Visualizer: " + root.currentLabel + (root.shuffling ? ", now " + root.effectName : "")
    Accessible.onPressAction: root.menuOpen ? root.close() : root.openMenu(true)

    PanelToolTip {
      visible: !root.touchLayout && triggerHover.hovered && !root.menuOpen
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
    objectName: "visualizerMenu"
    readonly property real screenWidth: root.Window.window ? root.Window.window.width : Style.space(370)
    readonly property real origin: root.sceneOrigin.x
    x: root.touchLayout ? (screenWidth - width) / 2 - origin
      : Math.max(8 - origin, Math.min(screenWidth - 8 - width - origin,
          LayoutMirroring.enabled ? 0 : root.width - width))
    y: root.height + Style.space(6)
    width: Math.min(Style.space(344), screenWidth - (root.touchLayout ? 24 : 16))
    height: menuColumn.implicitHeight + Style.space(12)
    radius: Style.space(13)
    color: Qt.tint(Util.alpha(root.controlSurface, 0.99), Util.alpha(root.accent, 0.06))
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
        } else if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
          root.highlighted = event.key === Qt.Key_Home ? 0 : root.modes.length - 1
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
          readonly property bool hot: index === root.highlighted
          Accessible.role: Accessible.MenuItem
          Accessible.name: modelData
          Accessible.description: root.modeHint(modelData)
          Accessible.selected: selected
          Accessible.onPressAction: {
            root.chosen(index)
            root.close()
          }
          Layout.fillWidth: true
          Layout.preferredHeight: (isOffRow && index > 0 ? Style.space(7) : 0) + root.rowHeight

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
            height: root.rowHeight
            radius: Style.space(9)
            color: entryWrap.selected
              ? Util.alpha(root.accent, 0.22)
              : entryWrap.hot ? Util.alpha(root.accent, 0.11) : "transparent"
            border.width: entryWrap.hot || entryWrap.selected ? 1 : 0
            border.color: entryWrap.hot ? root.accent : Util.alpha(root.accent, 0.38)

            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(9)

              Item {
                Layout.preferredWidth: Style.space(38)
                Layout.preferredHeight: Math.min(root.rowHeight - 4, Style.space(24))
                readonly property bool symbol: entryWrap.isOffRow || entryWrap.modelData === "Random"
                Text {
                  anchors.centerIn: parent
                  visible: parent.symbol
                  textFormat: Text.PlainText
                  text: root.modeGlyph(entryWrap.modelData)
                  color: entryWrap.isOffRow ? root.muted : root.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.iconLarge
                }
                Loader {
                  anchors.fill: parent
                  active: menuSurface.visible && !parent.symbol
                  sourceComponent: EffectMark {
                    effect: entryWrap.modelData
                    ink: root.accent
                    highlight: root.foreground
                  }
                }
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
                font.family: "Adwaita Sans"
                font.pixelSize: Style.font.body + 1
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
