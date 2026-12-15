pragma Singleton
import QtQuick

QtObject {
  readonly property bool rightToLeft: Qt.locale().textDirection === Qt.RightToLeft
  function formatNumber(value) { return Number(value).toLocaleString(Qt.locale(), "f", 0) }
}
