import QtQuick
import qs.Commons as Commons

// A station without a logo gets the same broadcast mark on the player,
// the compact footer and the station list. No running animation.
Canvas {
  required property color baseColor
  required property color foreground
  required property color accent
  property real cornerRadius: 8
  property string badge: ""
  property string stationKey: ""
  // Use the public station ID so the same frequency always gets the same
  // dial color across the grid, the player and the mini player.
  readonly property real dialHue: {
    const key = stationKey || badge
    let value = 0
    for (let i = 0; i < key.length; ++i) value = (value * 37 + key.charCodeAt(i)) % 359
    return value / 359
  }
  readonly property color dialInk: stationKey || badge
    ? Qt.hsla(dialHue, 0.82, baseColor.hslLightness > .55 ? .32 : .74, 1) : accent
  onDialInkChanged: if (visible) requestPaint()
  readonly property bool showBadge: badge.length > 0 && width >= badge.length * 6 + 10 && height >= 42
  onShowBadgeChanged: if (visible) requestPaint()
  Text {
    visible: parent.showBadge
    width: parent.width - 10
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.verticalCenter: parent.verticalCenter
    anchors.verticalCenterOffset: parent.height * .294
    text: parent.badge
    textFormat: Text.PlainText
    color: parent.foreground
    horizontalAlignment: Text.AlignHCenter
    font.family: "Adwaita Sans"
    font.weight: Font.Bold
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: 8
    font.pixelSize: Math.round(Math.min(34, Math.max(10, Math.min(parent.width, parent.height) * .18)))
  }
  onVisibleChanged: if (visible) requestPaint()
  onWidthChanged: if (visible) requestPaint()
  onHeightChanged: if (visible) requestPaint()
  onBaseColorChanged: if (visible) requestPaint()
  onForegroundChanged: if (visible) requestPaint()
  onCornerRadiusChanged: if (visible) requestPaint()

  onPaint: {
    if (!visible || width <= 0 || height <= 0) return
    const ctx = getContext("2d")
    ctx.reset()
    ctx.beginPath()
    ctx.roundedRect(0, 0, width, height, cornerRadius, cornerRadius)
    ctx.clip()
    const size = Math.min(width, height)
    const small = size < 110
    const centerY = height * (showBadge ? .36 : small ? .43 : .40)
    const scale = (showBadge ? .78 : 1) * size / 100
    ctx.translate(width * .5, centerY)
    ctx.scale(scale, scale)
    const wash = ctx.createLinearGradient(-58, -48, 42, 70)
    wash.addColorStop(0, Qt.tint(baseColor, Commons.Util.alpha(dialInk, .32)))
    wash.addColorStop(.52, Qt.tint(baseColor, Commons.Util.alpha(dialInk, .095)))
    wash.addColorStop(1, Qt.tint(baseColor, Commons.Util.alpha(dialInk, .21)))
    ctx.fillStyle = wash
    ctx.fillRect(-width / (2 * scale), -centerY / scale, width / scale, height / scale)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    if (!small) {
      // Fine dial markings stay out of the small artwork variants.
      ctx.strokeStyle = Commons.Util.alpha(dialInk, .18)
      ctx.lineWidth = .35
      for (const r of [37, 43, 49, 55, 61]) {
        ctx.beginPath()
        ctx.arc(0, 0, r, 0, Math.PI * 2)
        ctx.stroke()
      }
    }
    if (!small && !showBadge) {
      ctx.strokeStyle = Commons.Util.alpha(foreground, .56)
      ctx.lineWidth = .55
      ctx.beginPath()
      for (let i = -20; i <= 20; ++i) {
        ctx.moveTo(i * 2, 51)
        ctx.lineTo(i * 2, i % 5 === 0 ? 47 : 49)
      }
      ctx.stroke()
    }
    ctx.lineWidth = small ? 5 : 3
    ctx.strokeStyle = foreground
    ctx.beginPath()
    ctx.moveTo(-13, 35)
    ctx.lineTo(0, 5)
    ctx.lineTo(13, 35)
    ctx.moveTo(-8, 24)
    ctx.lineTo(8, 24)
    ctx.stroke()
    for (let i = 0; i < 3; ++i) {
      ctx.strokeStyle = Commons.Util.alpha(dialInk, 1 - i * .16)
      for (const direction of [0, Math.PI]) {
        ctx.beginPath()
        ctx.arc(0, 0, 14 + i * (small ? 11 : 8), direction - .81, direction + .81)
        ctx.stroke()
      }
    }
    ctx.beginPath()
    ctx.arc(0, 0, small ? 7 : 5, 0, Math.PI * 2)
    ctx.fillStyle = foreground
    ctx.fill()
  }
}
