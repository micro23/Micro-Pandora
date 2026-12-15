pragma Singleton
import QtQuick

QtObject {
  function alpha(color, value) {
    const c = Qt.color(color)
    return Qt.rgba(c.r, c.g, c.b, Math.max(0, Math.min(value, 1)))
  }
}
