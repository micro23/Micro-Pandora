import QtQuick
import qs.Commons
import qs.Ui
import "Api.js" as Api

Button {
  id: root

  property var winampColors: null
  readonly property color skinGlyph: !winampColors ? foreground : hot || activeFocus ? winampColors[12] : winampColors[14]
  property string glyphText: ""
  property real glyphSize: Style.font.icon * 1.24
  property real controlSize: Style.space(36)
  property bool primary: false
  property bool ringed: false
  property color accentAlt: accent
  readonly property color primaryInk: {
    if (ringed) return Qt.tint("#f6f4f2", Util.alpha(accentAlt, 0.12))
    const center = Qt.tint(Qt.tint(accentAlt, Util.alpha(accent, 0.5)), Qt.rgba(1, 1, 1, hot ? 0.34 : 0.18))
    return Api.luma(center) > 0.179 ? "#111318" : "#ffffff"
  }

  opacity: enabled ? 1 : 0.50
  Behavior on opacity { NumberAnimation { duration: Style.duration(100) } }
  Accessible.role: Accessible.Button
  Accessible.name: root.tooltipText
  Accessible.onPressAction: if (root.enabled && root.visible) root.clicked()

  implicitWidth: controlSize
  implicitHeight: controlSize
  width: implicitWidth
  height: implicitHeight
  horizontalPadding: 0
  verticalPadding: 0
  radius: root.primary ? width / 2 : Style.space(8)
  Rectangle {
    anchors.fill: parent
    anchors.margins: root.borderTop
    visible: !root.winampColors && root.primary && root.enabled
    radius: Math.max(0, root.radius - root.borderTop)
    antialiasing: true
    gradient: root.ringed ? ringSurface : transportShine
  }
  Rectangle {
    anchors.fill: parent
    visible: !root.winampColors && root.ringed
    radius: width / 2
    color: "transparent"
    border.width: Math.max(1, Style.space(2))
    border.color: root.activeFocus ? root.foreground : Util.alpha(Qt.tint(root.accentAlt, Util.alpha(root.primaryInk, 0.17)), root.enabled ? 0.96 : 0.28)
  }

  Gradient {
    id: ringSurface
    GradientStop { position: 0; color: Qt.tint("#24202b", Util.alpha(root.accentAlt, root.hot ? 0.40 : 0.29)) }
    GradientStop { position: 0.42; color: Qt.tint("#211e29", Util.alpha(root.accentAlt, 0.17)) }
    GradientStop { position: 1; color: Qt.tint("#151521", Util.alpha(root.accent, 0.10)) }
  }

  Gradient {
    id: transportShine
    orientation: Gradient.Horizontal
    GradientStop { position: 0; color: Qt.tint(root.accentAlt, Qt.rgba(1, 1, 1, root.hot ? 0.30 : 0.15)) }
    GradientStop { position: 1; color: Qt.tint(root.accent, Qt.rgba(1, 1, 1, root.hot ? 0.38 : 0.21)) }
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: -Style.space(3)
    radius: width / 2
    color: root.ringed ? Util.alpha(root.accentAlt, 0.16) : "transparent"
    border.width: 1
    border.color: root.activeFocus ? root.foreground : Util.alpha(root.accentAlt, root.ringed ? 0.39 : 0.56)
    visible: !root.winampColors && root.primary && root.enabled
    opacity: root.activeFocus ? 1 : root.hot ? 0.84 : root.ringed ? 0.64 : 0.40
    scale: root.hot ? 1 : 0.96
    z: -1

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(165); easing.type: Easing.OutCubic }
    }
  }

  readonly property int renderedGlyphSize: Math.max(1, Math.round(glyphSize))
  readonly property int metricsScale: 100
  readonly property rect glyphInk: Qt.rect(glyphMetrics.tightBoundingRect.x / metricsScale,
    glyphMetrics.tightBoundingRect.y / metricsScale,
    glyphMetrics.tightBoundingRect.width / metricsScale,
    glyphMetrics.tightBoundingRect.height / metricsScale)
  readonly property real tightGlyphWidth: Math.max(1, glyphInk.width)
  readonly property real tightGlyphHeight: Math.max(1, glyphInk.height)

  TextMetrics {
    id: glyphMetrics
    font.family: root.fontFamily
    font.pixelSize: root.renderedGlyphSize * root.metricsScale
    text: root.glyphText
  }

  Loader {
    anchors.fill: parent
    active: !!root.winampColors
    sourceComponent: Rectangle {
      color: root.hot || root.activeFocus ? root.winampColors[11] : root.winampColors[13]
      border.color: root.activeFocus ? root.foreground : "#191925"
      border.width: 1
      Rectangle { x: 1; y: 1; width: parent.width - 2; height: 2; color: "#80ffffff" }
      Rectangle { x: 1; y: 1; height: parent.height - 2; width: 2; color: "#60ffffff" }
      Rectangle { x: 1; y: parent.height - 3; width: parent.width - 2; height: 2; color: "#63000000" }
    }
  }

  Text {
    id: glyph
    textFormat: Text.PlainText
    x: root.width / 2 - (root.glyphInk.x + root.tightGlyphWidth / 2)
    y: root.height / 2 - (baselineOffset + root.glyphInk.y + root.tightGlyphHeight / 2)
    text: root.glyphText
    font.family: root.fontFamily
    font.pixelSize: root.renderedGlyphSize
    renderType: Text.NativeRendering
    color: root.winampColors ? root.skinGlyph : root.primary && root.enabled ? root.primaryInk : root.foreground
  }
}
