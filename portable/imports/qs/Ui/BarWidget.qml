import QtQuick
import qs.Commons

Item {
  property var bar
  property var settings: ({})
  property string moduleName
  property bool underFullscreen: false
  readonly property bool vertical: false
  readonly property int barSize: Style.bar.iconSlot
}
