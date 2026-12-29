import QtQml
import MicroPandora.Platform

QtObject {
  id: root
  property var command: []
  property bool running: false
  property bool stdinEnabled: false
  property QtObject stdout
  property QtObject stderr
  signal started()
  signal exited(int code)
  property bool initialized: false
  property bool startPending: false
  property PortableTask task: PortableTask {
    onStarted: root.started()
    onLine: function(line) {
      if (root.stdout && typeof root.stdout.read === "function") root.stdout.read(line)
    }
    onFinished: function(code, output, errors) {
      if (root.stdout && root.stdout.text !== undefined) root.stdout.text = output
      if (root.stderr && root.stderr.text !== undefined) root.stderr.text = errors
      root.running = false
      root.exited(code)
    }
  }

  function scheduleStart() {
    if (startPending) return
    startPending = true
    Qt.callLater(start)
  }

  function start() {
    if (!startPending) return
    startPending = false
    if (!running || task.active) return
    if (stdout && stdout.text !== undefined) stdout.text = ""
    if (stderr && stderr.text !== undefined) stderr.text = ""
    task.start(command, stdinEnabled)
  }
  function exec(argumentsList) {
    if (running) return
    command = argumentsList
    running = true
  }
  function write(data) { task.write(data) }
  function sendCommand(request) { return task.sendCommand(request) }
  onRunningChanged: {
    if (!initialized) return
    if (running) scheduleStart()
    else if (startPending) {
      // A stop before the deferred start never reached PortableTask.
      // Acknowledge it so consumers can clear their stopping state.
      startPending = false
      root.exited(1)
    } else if (task) task.cancel()
  }
  Component.onCompleted: {
    initialized = true
    if (running) scheduleStart()
  }
}
