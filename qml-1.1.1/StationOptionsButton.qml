import QtQuick
import qs.Commons

TransportButton {
  id: button
  required property string stationName
  focusable: true
  controlSize: Style.space(30)
  radius: Style.space(8)
  background: "#ba10121d"
  foreground: "white"
  tooltipText: "Category actions for " + stationName

  Grid {
    anchors.centerIn: parent
    columns: 2
    spacing: 3
    Repeater {
      model: 6
      Rectangle { width: 3; height: 3; radius: 1.5; color: "white" }
    }
  }
}
