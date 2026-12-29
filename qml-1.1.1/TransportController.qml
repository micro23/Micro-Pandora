import QtQml

// Decide what may be sent from the current snapshot. Navigation and station
// selection stay with the service, independent of which surface made the request.
QtObject {
  required property var player
  required property var status
  required property bool hasMedia
  required property bool startingRadio
  required property string radioError
  required property string stationPath
  signal retryStation(string path)
  signal browse(string page)

  readonly property bool connected: !!status.connected
  readonly property bool playing: status.status === "Playing"
  readonly property bool reconnecting: !!status.reconnecting
  readonly property bool canRate: connected && !!status.canRate
  readonly property bool canSnooze: connected && !!status.canSnooze
  readonly property bool canGoNext: connected && !!status.canGoNext
  readonly property bool canPlay: !playing && !reconnecting && !startingRadio
  readonly property bool canPause: reconnecting || startingRadio || (playing && hasMedia)
  readonly property bool canTogglePlayback: canPause || canPlay
  readonly property bool canStop: connected && (!!status.trackId || reconnecting)

  function play() {
    if (!canPlay) return
    if (radioError) retryStation(stationPath)
    else if (connected && (hasMedia || stationPath)) player.resume()
    else browse(connected ? "stations" : "setup")
  }

  function pause() { if (canPause) player.pause() }
  function stopPlayback() { if (canStop) player.stop() }
  function togglePlayback() { playing || reconnecting || startingRadio ? pause() : play() }
  function next() { if (canGoNext) player.next() }
  function snooze() { if (canSnooze) player.snooze() }

  function rate(rating) {
    if (status.trackId && canRate) player.rate(String(status.trackId), rating)
  }
  function toggleLove() { rate(status.loved ? "" : "UP") }
  function ban() { rate(status.thumbedDown ? "" : "DOWN") }
}
