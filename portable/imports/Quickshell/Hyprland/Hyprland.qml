pragma Singleton
import QtQml

QtObject {
  readonly property var focusedMonitor: null
  signal rawEvent(var event)
}
