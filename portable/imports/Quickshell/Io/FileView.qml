import QtQml

QtObject {
  id: root
  property string path
  property bool watchChanges
  property bool printErrors
  property bool atomicWrites
  property string contents
  signal fileChanged()
  signal loaded()
  signal loadFailed(int error)

  function text() { return contents }
  function reload() {
    if (!path) return
    const result = AppPlatform.readFile(path)
    if (result.error === undefined) {
      contents = result.text
      loaded()
    } else {
      contents = ""
      loadFailed(result.error)
    }
  }
  function setText(text) {
    if (AppPlatform.writeFile(path, text)) reload()
  }
  onPathChanged: Qt.callLater(reload)
  Component.onCompleted: Qt.callLater(reload)
}
