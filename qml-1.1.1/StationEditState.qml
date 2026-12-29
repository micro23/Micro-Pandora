import QtQuick

// The confirmation and checked rows belong to one library. All mutations
// still go through the service and advance only after its acknowledgement.
QtObject {
  required property string owner
  property var checkedRows: []
  property var pending: []
  property var target: null
  property bool removing: false

  onOwnerChanged: clear()
  function clear() {
    checkedRows = []
    cancel()
  }
  function cancel() {
    pending = []
    target = null
    removing = false
  }
  function toggle(station) {
    checkedRows = checkedRows.some(s => s.path === station.path)
      ? checkedRows.filter(s => s.path !== station.path) : checkedRows.concat([station])
  }
  function begin(station, remove, batch) {
    pending = batch ? checkedRows.slice() : [station]
    removing = remove
    target = station
  }
  function acknowledge() {
    if (!target) return null
    const completed = target.path
    checkedRows = checkedRows.filter(s => s.path !== completed)
    pending = pending.filter(s => s.path !== completed)
    target = removing ? pending[0] || null : null
    return target
  }
}
