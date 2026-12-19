import QtQuick

// Keep delegates alive during a drag. Commit once on release, within the
// station's own pin group, so a drop can't appear to change the pin state.
ListView {
  id: list
  objectName: "stationList"
  required property var service
  required property var rows
  property bool reorderable: false
  property bool categoryOrder: false
  property int movingIndex: -1
  property real initialCenter: 0
  property real initialScroll: 0
  property real scrollOffset: 0
  property real rowStride: 0
  property int pinnedCount: 0
  signal reordered(int index)
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  model: ListModel { id: entries }
  move: Transition { NumberAnimation { properties: "y"; duration: 105; easing.type: Easing.OutCubic } }
  moveDisplaced: Transition { NumberAnimation { properties: "y"; duration: 105; easing.type: Easing.OutCubic } }

  function reload() {
    movingIndex = -1
    if (rows.length === count && rows.every((row, i) => {
      const current = entries.get(i).station
      return row.path && row.path === current.path && row.name === current.name
        && (row.thumbnail || "") === (current.thumbnail || "")
    })) return
    entries.clear()
    for (const row of rows) entries.append({station: row})
  }
  onRowsChanged: Qt.callLater(reload)
  Component.onCompleted: Qt.callLater(reload)

  function startMove(index, height) {
    if (!reorderable || !service || index < 0 || count < 2) return
    cancelFlick()
    scrollOffset = 0
    rowStride = height + spacing
    initialCenter = index * rowStride + height / 2
    initialScroll = contentY - originY
    pinnedCount = categoryOrder ? rows.filter(station => service.isPinned(station.path)).length
      : service.pinnedStations.length
    movingIndex = index
  }
  function moveTo(offset) {
    if (movingIndex < 0) return
    scrollOffset = offset
    const pinned = movingIndex < pinnedCount
    const y = initialCenter + offset + contentY - originY - initialScroll
    const target = Math.max(pinned ? 0 : pinnedCount,
      Math.min(pinned ? pinnedCount - 1 : count - 1, Math.floor(y / rowStride)))
    if (target === movingIndex) return
    entries.move(movingIndex, target, 1)
    movingIndex = target
  }
  function finishMove() {
    if (movingIndex < 0) return
    const target = movingIndex
    movingIndex = -1
    if (!reorderable || !service || rows.length !== count) {
      reload()
      return
    }
    const order = []
    for (let i = 0; i < count; ++i) order.push(entries.get(i).station.path)
    if (order.some((path, index) => path !== rows[index].path)) {
      if (categoryOrder) service.setStationCategoryOrder(order)
      else service.setStationOrder(order)
      reordered(target)
    }
  }
  Timer {
    interval: 45
    running: list.movingIndex >= 0
    repeat: true
    onTriggered: {
      const y = list.initialCenter + list.scrollOffset - list.initialScroll
      const direction = y < 26 ? -1 : y > list.height - 26 ? 1 : 0
      if (!direction || (direction < 0 && list.atYBeginning) || (direction > 0 && list.atYEnd)) return
      if ((direction < 0 && list.movingIndex === list.pinnedCount)
          || (direction > 0 && list.movingIndex === list.pinnedCount - 1)) return
      list.contentY = list.originY + Math.max(0, Math.min(list.contentHeight - list.height,
        list.contentY - list.originY + 10 * direction))
      list.moveTo(list.scrollOffset)
    }
  }
}
