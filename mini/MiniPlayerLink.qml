pragma Singleton
import QtQml

// Keep this URL independent of the UI version. A bar still on the previous
// release and a newly loaded service must resolve the same QML singleton.
QtObject {
  property QtObject controls: null
}
