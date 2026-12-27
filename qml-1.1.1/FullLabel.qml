import QtQuick
import qs.Commons
import qs.Ui

// Bounded cards have room for only a few rows. Try the complete wrapped
// label first. For longer credits reveal the entire line at reading speed.
// The underlying text is never shortened, including for accessibility.
Flickable {
  id: root

  property alias text: label.text
  property alias textFormat: label.textFormat
  property alias style: label.style
  property alias styleColor: label.styleColor
  property alias renderType: label.renderType
  property alias font: label.font
  property alias color: label.color
  property alias horizontalAlignment: label.horizontalAlignment
  property int staticLines: 1
  property bool autoScroll: !Style.reduceMotion
  readonly property bool overflow: width > 0 && (label.lineCount > staticLines || label.contentWidth > width + 0.5)
  readonly property real distance: Math.max(0, contentWidth - width)
  implicitWidth: Math.ceil(label.implicitWidth)
  implicitHeight: overflow && full.item ? full.item.implicitHeight : label.implicitHeight
  contentWidth: overflow && full.item ? Math.ceil(full.item.implicitWidth) : width
  contentHeight: height
  boundsBehavior: Flickable.StopAtBounds
  flickableDirection: Flickable.HorizontalFlick
  interactive: overflow && !autoScroll
  clip: overflow
  Accessible.role: Accessible.StaticText
  Accessible.name: text

  Text {
    id: label
    visible: !root.overflow
    width: root.width
    textFormat: Text.PlainText
    wrapMode: root.staticLines > 1 ? Text.Wrap : Text.NoWrap
    anchors.verticalCenter: parent.verticalCenter
  }

  Loader {
    id: full
    active: root.overflow
    anchors.verticalCenter: parent.verticalCenter
    sourceComponent: Text {
      text: label.text.replace(/[\r\n]+/g, "  •  ")
      textFormat: Text.PlainText
      font: label.font
      color: label.color
      style: label.style
      styleColor: label.styleColor
      renderType: label.renderType
    }
  }

  HoverHandler { id: hover }
  PanelToolTip {
    visible: root.overflow && hover.hovered
    text: root.text
    fontFamily: root.font.family
    width: Math.min(implicitWidth, Math.max(1, root.Window.width - Style.space(32)))
  }

  readonly property bool presented: visible && Window.visibility !== Window.Minimized
    && Window.visibility !== Window.Hidden
  function rewind() {
    reading.stop()
    contentX = 0
    if (presented && overflow && autoScroll && distance > 0) reading.start()
  }
  onTextChanged: rewind()
  onDistanceChanged: rewind()
  onOverflowChanged: rewind()
  onPresentedChanged: rewind()
  onAutoScrollChanged: rewind()
  SequentialAnimation {
    id: reading
    loops: Animation.Infinite
    PropertyAction { target: root; property: "contentX"; value: 0 }
    PauseAnimation { duration: 1600 }
    NumberAnimation {
      target: root
      property: "contentX"
      from: 0
      to: root.distance
      duration: Math.max(950, Math.round(root.distance * 30))
    }
    PauseAnimation { duration: 1700 }
  }
}
