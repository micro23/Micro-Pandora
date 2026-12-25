import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Ui
import "Api.js" as Api

GridView {
  id: grid
  required property var panel
  property bool touchLayout: false
  property bool compactCards: false
  readonly property bool desktopCards: !touchLayout && !panel.tv
  readonly property var service: panel.service
  readonly property int visiblePins: service ? service.pinnedStations.length : 0
  readonly property int gap: Style.space(touchLayout || compactCards ? 8 : 12)
  // Fit a single row for small collections and balance larger ones across
  // the available rows. Keep a readable minimum width for long libraries.
  readonly property int capacity: compactCards
    ? Math.max(1, Math.min(10, Math.floor(width / Style.space(122))))
    : Math.max(1, Math.min(10, Math.round(width / Style.space(170))))
  readonly property int maxRows: Math.max(1, Math.min(capacity > 6 ? 2 : 3, Math.floor(height / Style.space(178))))
  readonly property int pageRows: {
    if (!count || !height) return 1
    if (count > capacity * maxRows) return maxRows
    let best = 1, score = Infinity
    for (let rows = 1; rows <= Math.min(count, maxRows); ++rows) {
      const cols = Math.ceil(count / rows)
      if (cols > capacity) continue
      const ratio = width * rows / (height * cols)
      const cost = Math.abs(Math.log(Math.max(0.01, ratio) / 0.73)) + (rows * cols - count) * 0.08
      if (cost < score) { score = cost; best = rows }
    }
    return best
  }
  readonly property int columns: Math.max(1, Math.min(capacity, compactCards ? count : Math.ceil(count / pageRows)))
  readonly property real cardStride: Math.min(cellWidth, Math.round(cellHeight * 1.05))
  readonly property real topInset: Math.max(0, (height - Math.ceil(count / columns) * cellHeight) / 2)
  readonly property bool reorderable: !!service && !panel.stationFilter.trim()
    && !service.creatingStation && typeof service.setStationOrder === "function" && count > 1
  property int moving: -1
  property int destination: -1
  property point pointer
  // Keep adjacent rows warm without allocating artwork for the whole library.
  cacheBuffer: Math.ceil(height / 2)
  // Setting a GridView's currentIndex can scroll to the delegate as the mouse
  // first crosses its drag threshold. Keep the desktop viewport independent.
  currentIndex: desktopCards ? -1 : moving
  Rectangle {
    parent: grid
    z: 10
    visible: grid.moving >= 0 && grid.moving < grid.count
    x: grid.pointer.x - width / 2
    y: grid.pointer.y - height / 2
    width: Math.min(220, grid.width)
    height: 54
    radius: 12
    color: grid.panel.surface
    border.color: grid.panel.selectionAccent
    border.width: 2
    StationCover {
      id: draggedArt
      stationKey: parent.visible ? grid.panel.filteredStations[grid.moving].path : ""
      anchors.left: parent.left
      anchors.leftMargin: 7
      anchors.verticalCenter: parent.verticalCenter
      width: 40; height: 40
      tone: grid.panel.selectionAccent
      thumbnail: parent.visible ? grid.panel.filteredStations[grid.moving].thumbnail || "" : ""
      cachedThumbnail: grid.service && grid.service.savedStationCover ? grid.service.savedStationCover(thumbnail, true) : ""
    }
    FullLabel {
      anchors.left: draggedArt.right
      anchors.leftMargin: 9
      anchors.right: parent.right
      anchors.rightMargin: 9
      anchors.verticalCenter: parent.verticalCenter
      text: parent.visible ? grid.panel.filteredStations[grid.moving].name : ""
      textFormat: Text.PlainText
      color: grid.panel.foreground
      font.family: grid.panel.displayFamily
      font.pixelSize: 14
      font.bold: true
      staticLines: 2
    }
  }
  objectName: "launchDeck"
  // Keep the bounded GridView viewport alive between Stations visits.
  // Never instantiate hidden cards before opening the deck for the first time.
  property bool openedOnce: false
  Component.onCompleted: if (visible) openedOnce = true
  onVisibleChanged: if (visible) openedOnce = true
  model: openedOnce ? panel.filteredStations : []
  clip: true
  cellWidth: Math.max(1, Math.floor(width / columns))
  // Keep the desktop card proportions as the phone's safe area and keyboard
  // change the number of rows that fit. Let larger libraries scroll.
  // Keep a whole row visible in a short Mac window while retaining a
  // readable minimum. Larger collections still scroll below that row.
  cellHeight: compactCards
    ? Math.max(Style.space(110), Math.min(Style.space(166), Math.round(cellWidth * 1.17), Math.floor(height)))
    : touchLayout && count > columns * 2 ? Math.round(cellWidth * 1.32)
    : Math.max(1, Math.min(Math.floor(height / pageRows), Math.round(cellWidth * 1.85)))
  boundsBehavior: Flickable.StopAtBounds
  keyNavigationEnabled: false
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; interactive: true }

  // Offset the interactive card and its drag target together on a short last row.
  function rowInset(row) {
    const items = Math.min(columns, count - row * columns)
    return Math.round((width - items * cardStride) / 2)
  }
  function desktopTargetAt(point) {
    if (point.x < 0 || point.y < 0 || point.x >= width || point.y >= height) return -1
    // Card rectangles can be centered inside their slots, shifted horizontally
    // on short rows, and positioned by Qt after a scroll/layout. Hit-test the
    // actual visible geometry, not reconstructed row/column coordinates.
    let nearest = -1, best = Infinity
    for (const slot of contentItem.children) {
      if (slot.objectName !== "stationGridSlot" || !slot.visible || slot.index < 0 || slot.index >= count) continue
      const card = slot.cardItem
      const a = card.mapToItem(grid, 0, 0)
      const b = card.mapToItem(grid, card.width, card.height)
      if (b.x <= 0 || b.y <= 0 || a.x >= width || a.y >= height) continue
      const dx = Math.max(a.x - point.x, 0, point.x - b.x)
      const dy = Math.max(a.y - point.y, 0, point.y - b.y)
      const distance = dx * dx + dy * dy
      if (distance < best) {
        best = distance
        nearest = slot.index
      }
    }
    // A drop on another pin group is a no-op rather than moving somewhere
    // other than the indicated target or implicitly changing a station's pin.
    return nearest >= 0 && (nearest < visiblePins) === (moving < visiblePins)
      ? nearest : -1
  }
  function targetAt(point) {
    pointer = point
    if (desktopCards) {
      destination = desktopTargetAt(point)
      return
    }
    const y = contentY - originY - topInset + Math.max(0, Math.min(height - 1, point.y))
    const row = Math.max(0, Math.min(Math.ceil(count / columns) - 1, Math.floor(y / cellHeight)))
    const col = Math.max(0, Math.min(columns - 1, Math.floor((point.x - rowInset(row)) / cardStride)))
    const pins = visiblePins
    destination = Math.min(moving < pins ? pins - 1 : count - 1,
                           Math.max(moving < pins ? 0 : pins, row * columns + col))
  }
  function drop() {
    const from = moving, to = destination
    moving = destination = -1
    if (!reorderable || from < 0 || to < 0 || from === to) return
    const scroll = contentY - originY
    const order = panel.filteredStations.map(item => item.path)
    order.splice(to, 0, order.splice(from, 1)[0])
    panel.stationCursor = to
    service.setStationOrder(order)
    if (desktopCards) Qt.callLater(() => {
      // An array-model reset can return the view to the first row even though
      // the order was saved correctly. Keep the dropped card under the pointer.
      if (!grid.visible || grid.moving >= 0 || !grid.reorderable
          || grid.panel.filteredStations[to]?.path !== order[to]) return
      grid.forceLayout()
      grid.contentY = grid.originY + Math.max(0, Math.min(grid.contentHeight - grid.height, scroll))
    })
  }
  onModelChanged: moving = destination = -1
  Timer {
    interval: 42
    repeat: true
    running: grid.moving >= 0
    onTriggered: {
      const dy = grid.pointer.y < 24 ? -12 : grid.pointer.y > grid.height - 24 ? 12 : 0
      if (!dy) return
      grid.contentY = grid.originY + Math.max(0, Math.min(grid.contentHeight - grid.height,
        grid.contentY - grid.originY + dy))
      grid.targetAt(grid.pointer)
    }
  }

  delegate: Item {
    id: slot
    objectName: "stationGridSlot"
    readonly property alias cardItem: card
    required property int index
    required property var modelData
    readonly property string name: modelData.name || "Station"
    readonly property bool radio: /.+ Radio$/i.test(name)
    readonly property bool currentStation: !!grid.service && grid.service.hasMedia
      && grid.service.stationPath === modelData.path
    readonly property bool pinned: !!grid.service && grid.service.isPinned(modelData.path)
    readonly property bool highlighted: grid.moving >= 0 ? grid.destination === index
      : grid.panel.stationCursor === index || hover.hovered
    width: grid.cellWidth
    height: grid.cellHeight
    Rectangle {
      id: card
      objectName: "launchCard_" + slot.index
      x: grid.rowInset(Math.floor(slot.index / grid.columns)) + grid.gap / 2
        + (slot.index % grid.columns) * (grid.cardStride - grid.cellWidth)
      y: grid.topInset + grid.gap / 2
      width: grid.cardStride - grid.gap
      height: slot.height - grid.gap
      radius: Style.space(grid.compactCards ? 10 : 15)
      color: Qt.tint(grid.panel.surface, Util.alpha(grid.panel.selectionAccent, slot.highlighted ? 0.19 : 0.055))
      border.color: Util.alpha(slot.highlighted ? grid.panel.selectionAccent : grid.panel.foreground,
                               slot.highlighted ? 0.94 : 0.16)
      border.width: slot.highlighted ? 2 : 1
      opacity: grid.moving === slot.index ? 0.55 : 1
      scale: (grid.desktopCards ? playButton.pressed : cardBody.pressed) ? 0.97
        : hover.hovered && grid.moving < 0 ? 1.025 : 1
      Behavior on scale { NumberAnimation { duration: Style.duration(120) } }
      Accessible.role: grid.desktopCards ? Accessible.ListItem : Accessible.Button
      Accessible.name: grid.desktopCards ? slot.name : "Play " + slot.name
      Accessible.description: slot.currentStation ? (grid.service.playing ? "Now playing" : "Paused") : ""
      Accessible.onPressAction: if (!grid.desktopCards) grid.panel.playStation(slot.modelData.path)
      HoverHandler { id: hover }
      MouseArea {
        id: cardBody
        objectName: "launchCardBody_" + slot.index
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool held: false
        property point pressPoint
        property bool leftPressed: false
        pressAndHoldInterval: 320
        // Wheel and scrollbar still scroll on desktop. Touch keeps native
        // flicking unless the original press-and-hold gesture starts a drag.
        preventStealing: (held && pressed) || (grid.desktopCards && grid.reorderable)
        cursorShape: held && pressed ? Qt.ClosedHandCursor : grid.desktopCards
          ? (grid.reorderable ? Qt.OpenHandCursor : Qt.ArrowCursor) : Qt.PointingHandCursor
        function beginDrag(mouse) {
          held = true
          grid.cancelFlick()
          grid.moving = grid.destination = slot.index
          grid.targetAt(mapToItem(grid, mouse.x, mouse.y))
        }
        onPressed: mouse => {
          held = false
          leftPressed = mouse.button === Qt.LeftButton
          pressPoint = mapToItem(null, mouse.x, mouse.y)
        }
        onPressAndHold: mouse => {
          if (!grid.desktopCards && grid.reorderable && mouse.button === Qt.LeftButton)
            beginDrag(mouse)
        }
        onPositionChanged: mouse => {
          if (!held && pressed && leftPressed && grid.desktopCards && grid.reorderable) {
            const point = mapToItem(null, mouse.x, mouse.y)
            const dx = point.x - pressPoint.x, dy = point.y - pressPoint.y
            if (dx * dx + dy * dy >= cardBody.drag.threshold * cardBody.drag.threshold) beginDrag(mouse)
          }
          if (held && grid.moving >= 0) grid.targetAt(mapToItem(grid, mouse.x, mouse.y))
        }
        onReleased: mouse => {
          if (!held || grid.moving < 0) return
          // The release may carry a newer position than the last move event.
          if (grid.desktopCards) grid.targetAt(mapToItem(grid, mouse.x, mouse.y))
          grid.drop()
        }
        onCanceled: {
          if (held) grid.moving = grid.destination = -1
          held = false
        }
        onClicked: mouse => {
          if (held) return
          if (mouse.button === Qt.RightButton) grid.service.togglePin(slot.modelData)
          else if (grid.desktopCards) grid.panel.stationCursor = slot.index
          else grid.panel.playStation(slot.modelData.path)
        }
      }

      StationCover {
        id: art
        cardSurface: grid.touchLayout ? card.color : "transparent"
        anchors.horizontalCenter: parent.horizontalCenter
        objectName: "launchArt_" + slot.index
        y: Style.space(grid.touchLayout || grid.compactCards ? 5 : 8)
        width: parent.width - 2 * y
        height: Math.max(1, parent.height - Style.space(grid.compactCards ? 55 : grid.touchLayout ? 72 : 80))
        thumbnail: slot.modelData.thumbnail || ""
        cachedThumbnail: grid.service && grid.service.savedStationCover ? grid.service.savedStationCover(thumbnail, true) : ""
        tone: grid.panel.selectionAccent
        // Match the station API target. Resizing the window should never churn
        // between a 500px texture and an upsampled 960px copy of the same art.
        decodeSize: 500
        stationKey: slot.modelData.path || slot.name
        radius: Style.space(10)
        TransportButton {
          id: playButton
          objectName: "launchPlay_" + slot.index
          anchors.centerIn: parent
          visible: grid.desktopCards
          enabled: grid.moving < 0
          controlSize: Style.space(grid.compactCards ? 34 : 44)
          glyphSize: Style.space(grid.compactCards ? 20 : 26)
          radius: width / 2
          glyphText: "󰐊"
          focusable: true
          background: "#dd10121d"
          foreground: "white"
          accent: grid.panel.selectionAccent
          opacity: hover.hovered || activeFocus ? 1 : 0.68
          tooltipText: "Play " + slot.name
          onClicked: grid.panel.playStation(slot.modelData.path)
        }
        Rectangle {
          anchors.centerIn: parent
          visible: !grid.desktopCards
          width: 44; height: 44; radius: 22
          color: "#dd10121d"
          opacity: hover.hovered && grid.moving < 0 ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: Style.duration(130) } }
          OpticalGlyph {
            anchors.centerIn: parent
            width: 26; height: 26
            fontFamily: Style.font.family
            fontSize: 26
            text: "󰐊"
            color: "white"
          }
        }
      }

      Rectangle {
        objectName: "launchCurrent_" + slot.index
        anchors.left: art.left
        anchors.bottom: art.bottom
        anchors.margins: 5
        width: 28
        height: 22
        radius: 7
        visible: slot.currentStation
        color: "#e010121d"
        PlaybackIndicator {
          anchors.centerIn: parent
          playing: slot.currentStation && grid.service.playing
          tone: "white"
        }
      }

      Column {
        width: parent.width - 16
        anchors.horizontalCenter: parent.horizontalCenter
        y: art.y + art.height + (parent.height - art.y - art.height - height) / 2
        spacing: 4
        FullLabel {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          font.family: grid.panel.displayFamily
          objectName: "launchTitle_" + slot.index
          font.pixelSize: grid.compactCards ? Style.space(13) : Math.min(22, Math.max(15, Math.round(card.width / 10)))
          font.weight: Font.DemiBold
          color: grid.panel.foreground
          textFormat: Text.PlainText
          text: slot.radio ? slot.name.slice(0, -6) : slot.name
          staticLines: 2
        }
        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          visible: slot.radio
          text: "RADIO"
          font.family: grid.panel.displayFamily
          font.pixelSize: Style.space(grid.compactCards ? 9 : 10)
          font.letterSpacing: 2
          font.weight: Font.Medium
          color: slot.highlighted ? grid.panel.selectionAccent : grid.panel.muted
        }
      }
      TransportButton {
        objectName: "launchPin_" + slot.index
        anchors.right: art.right
        anchors.top: art.top
        anchors.margins: 5
        controlSize: Style.space(grid.touchLayout ? 44 : 30)
        glyphSize: Style.space(17)
        radius: width / 2
        glyphText: slot.pinned ? "󰐃" : "󰤱"
        background: grid.touchLayout ? "transparent" : slot.pinned ? grid.panel.selectionAccent : "#ba10121d"
        Rectangle {
          visible: grid.touchLayout
          anchors.centerIn: parent
          z: -1
          width: 32
          height: width
          radius: width / 2
          color: slot.pinned ? grid.panel.selectionAccent : "#ba10121d"
        }
        foreground: slot.pinned ? (Api.luma(grid.panel.selectionAccent) > 0.179 ? "#10121d" : "white") : "white"
        accent: foreground
        Accessible.name: tooltipText + ", " + slot.name
        Accessible.checkable: true
        Accessible.checked: slot.pinned
        tooltipText: slot.pinned ? "Unpin from My list" : "Pin to My list"
        visible: grid.touchLayout || slot.pinned || hover.hovered || slot.highlighted
        onClicked: grid.service.togglePin(slot.modelData)
      }
      Rectangle {
        anchors.left: art.left
        anchors.top: art.top
        anchors.margins: 5
        width: 28; height: 30; radius: 8
        color: "#ba10121d"
        visible: !grid.desktopCards && grid.reorderable && (hover.hovered || drag.active)
        Grid {
          anchors.centerIn: parent
          columns: 2; spacing: 3
          Repeater { model: 6; Rectangle { width: 3; height: 3; radius: 1.5; color: "white" } }
        }
        DragHandler {
          id: drag
          target: null
          cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
          onActiveChanged: {
            if (active) {
              grid.cancelFlick()
              grid.moving = grid.destination = slot.index
              grid.targetAt(grid.mapFromItem(null, centroid.scenePosition))
            } else grid.drop()
          }
          onCentroidChanged: if (active) grid.targetAt(grid.mapFromItem(null, centroid.scenePosition))
          onCanceled: grid.moving = grid.destination = -1
        }
      }
    }
  }
}
