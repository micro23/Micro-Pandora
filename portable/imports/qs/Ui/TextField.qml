import QtQuick
import QtQuick.Controls.Basic as Controls
import qs.Commons
import qs.Commons as Theme

Controls.TextField {
  property color foreground: Theme.Color.foreground
  property color accent: Theme.Color.accent
  property bool password: false
  color: foreground
  placeholderTextColor: Util.alpha(foreground, 0.65)
  selectionColor: Util.alpha(accent, 0.5)
  selectedTextColor: foreground
  property real horizontalPadding: 12
  leftPadding: horizontalPadding
  rightPadding: horizontalPadding
  selectByMouse: true
  echoMode: password ? TextInput.Password : TextInput.Normal
  background: BorderSurface {
    radius: 9
    color: Util.alpha(Theme.Color.background, 0.6)
    borderSpec: Border.flat(Util.alpha(accent, activeFocus ? 0.8 : 0.4), 1)
  }
}
