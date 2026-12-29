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
  readonly property bool filtering: desktopCards && panel.radioAvailable === true && panel.filteringLibrary
  readonly property var service: panel.service
  function pinStation(row) {
    if (desktopCards) panel.pinResult(row)
    else service.togglePin(row)
  }
  readonly property int visiblePins: service ? service.pinnedStations.length : 0
  readonly property int gap: Style.space(touchLayout || compactCards ? 8 : 12)
  // Fit a single row for small collections and balance larger ones across
  // the available rows. Keep a readable minimum width for long libraries.
  readonly property int capacity: compactCards
    ? Math.max(1, Math.min(10, Math.floor(width / Style.space(filtering ? 156 : 122))))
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
  readonly property real cardStride: Math.min(cellWidth, Math.max(
    compactCards && filtering ? Style.space(156) : 0, Math.round(cellHeight * 1.05)))
  readonly property real topInset: Math.max(0, (height - Math.ceil(count / columns) * cellHeight) / 2)
  readonly property bool reorderable: !!service && !panel.stationFilter.trim()
    && (!desktopCards || !panel.filteringLibrary) && !service.creatingStation && typeof service.setStationOrder === "function" && count > 1
  property int moving: -1
  property int destination: -1
  property point pointer
  // Keep adjacent library rows warm. A search can replace the entire
  // model on the next keystroke, so only decode its visible results.
  cacheBuffer: desktopCards && panel.prefetchLibrary === false ? 0 : Math.ceil(height / 2)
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
      repairService: grid.service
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
  onVisibleChanged: {
    if (visible) openedOnce = true
    // A retained Play button would otherwise consume Space on Now Playing.
    else focus = false
  }
  // Use stable slots. Replacing an array model destroys even unchanged
  // delegates and jumps back to the top on a CDN signature refresh.
  property var rows: panel.filteredStations
  model: ListModel { id: slots }
  function refresh() {
    if (!openedOnce) return
    moving = destination = -1
    Api.updateStationView(slots, rows)
  }
  onRowsChanged: refresh()
  onOpenedOnceChanged: refresh()
  reuseItems: true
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
      // Keep the dropped card under the pointer after the layout settles.
      if (!grid.visible || grid.moving >= 0 || !grid.reorderable
          || grid.panel.filteredStations[to]?.path !== order[to]) return
      grid.forceLayout()
      grid.contentY = grid.originY + Math.max(0, Math.min(grid.contentHeight - grid.height, scroll))
    })
  }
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

  // A station has two small icon actions. Keep the hit areas generous
  // without building a full transport, gradients and tooltip on every tile.
  component CardAction: Item {
    id: action
    required property string stationPath
    required property string glyph
    required property string tooltipText
    property int diameter: Style.space(32)
    property int glyphSize: Style.space(17)
    property bool accented: false
    property bool focusable: false
    readonly property bool pressed: hit.pressed
    readonly property bool bright: accented || activeFocus || hit.containsMouse
    signal clicked()
    activeFocusOnTab: focusable
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Keys.onSpacePressed: clicked()
    Accessible.role: Accessible.Button
    Accessible.name: tooltipText
    Accessible.onPressAction: if (enabled && visible) clicked()
    Rectangle {
      anchors.centerIn: parent
      width: action.diameter
      height: width
      radius: width / 2
      color: action.bright ? grid.panel.selectionAccent : "#da10121d"
      border.width: action.activeFocus ? 2 : 1
      border.color: action.activeFocus ? "white" : "#45ffffff"
      scale: action.pressed ? 0.94 : 1
      OpticalGlyph {
        anchors.fill: parent
        text: action.glyph
        color: action.bright && Api.luma(grid.panel.selectionAccent) > 0.179 ? "#10121d" : "white"
        fontFamily: Style.font.family
        fontSize: action.glyphSize
      }
    }
    MouseArea {
      id: hit
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      // A saved-to-live update can reassign the slot during a press.
      property string pressedPath: ""
      onPressed: pressedPath = action.stationPath
      onClicked: {
        if (!pressedPath || pressedPath !== action.stationPath) return
        if (action.focusable) action.forceActiveFocus()
        action.clicked()
      }
    }
    Loader {
      active: hit.containsMouse && action.visible && !grid.touchLayout
      sourceComponent: PanelToolTip {
        parent: action
        visible: true
        text: action.tooltipText
        width: Math.min(implicitWidth, Math.max(1, action.Window.width - Style.space(32)))
      }
    }
  }

  delegate: Item {
    id: slot
    objectName: "stationGridSlot"
    readonly property alias cardItem: card
    required property int index
    required property var station
    property bool pooled: false
    GridView.onPooled: pooled = true
    GridView.onReused: pooled = false
    visible: !pooled
    readonly property string name: station.name || "Station"
    readonly property bool radio: !grid.filtering && !station.live && /.+ Radio$/i.test(name)
    readonly property string detail: grid.filtering ? Api.stationDetail(station, true)
      : station.live ? ["LIVE", station.location].filter(Boolean).join(" · ") : radio ? "RADIO" : ""
    readonly property bool currentStation: !!grid.service && grid.service.hasMedia
      && grid.service.stationPath === station.path
    readonly property bool pinned: !!grid.service && grid.service.isPinned(station.path)
    readonly property bool starting: !!station.path && !!grid.service && grid.service.pendingStationPick === station.path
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
      color: Qt.tint(Util.alpha(grid.panel.surface, 1),
                     Util.alpha(grid.panel.selectionAccent, slot.highlighted || slot.starting ? 0.19 : 0.055))
      border.color: Util.alpha(slot.highlighted ? grid.panel.selectionAccent : grid.panel.foreground,
                               slot.highlighted ? 0.94 : 0.16)
      border.width: slot.highlighted ? 2 : 1
      opacity: grid.moving === slot.index ? 0.55 : 1
      scale: (grid.desktopCards ? playButton.pressed : cardBody.pressed) ? 0.97
        : hover.hovered && grid.moving < 0 ? 1.025 : 1
      Behavior on scale { NumberAnimation { duration: Style.duration(120) } }
      Accessible.role: grid.desktopCards ? Accessible.ListItem : Accessible.Button
      Accessible.name: (grid.desktopCards ? slot.name : "Play " + slot.name)
        + (slot.detail ? ", " + slot.detail : "")
      Accessible.description: slot.starting ? "Starting station" : slot.currentStation ? (grid.service.playing ? "Now playing" : "Paused") : ""
      Accessible.onPressAction: if (!grid.desktopCards) grid.panel.playStation(slot.station.path)
      HoverHandler { id: hover }
      MouseArea {
        id: cardBody
        objectName: "launchCardBody_" + slot.index
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool held: false
        property point pressPoint
        property string pressedPath: ""
        property bool leftPressed: false
        pressAndHoldInterval: 320
        // Wheel and scrollbar still scroll on desktop. Touch keeps native
        // flicking unless the original press-and-hold gesture starts a drag.
        preventStealing: (held && pressed) || (grid.desktopCards && grid.reorderable)
        cursorShape: held && pressed ? Qt.ClosedHandCursor : grid.desktopCards
          ? (grid.reorderable ? Qt.OpenHandCursor : Qt.ArrowCursor) : Qt.PointingHandCursor
        function beginDrag(mouse) {
          if (pressedPath !== slot.station.path) return
          held = true
          grid.cancelFlick()
          grid.moving = grid.destination = slot.index
          grid.targetAt(mapToItem(grid, mouse.x, mouse.y))
        }
        onPressed: mouse => {
          held = false
          pressedPath = slot.station.path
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
          if (held || !pressedPath || pressedPath !== slot.station.path) return
          if (mouse.button === Qt.RightButton) grid.pinStation(slot.station)
          else if (grid.desktopCards) grid.panel.selectResult(slot.index)
          else grid.panel.playStation(slot.station.path)
        }
      }

      StationCover {
        repairService: grid.service
        id: art
        cardSurface: card.color
        anchors.horizontalCenter: parent.horizontalCenter
        objectName: "launchArt_" + slot.index
        y: Style.space(grid.touchLayout || grid.compactCards ? 5 : 8)
        width: parent.width - 2 * y
        height: Math.max(1, parent.height - Style.space(grid.compactCards ? 55
          : grid.touchLayout ? 72 : grid.filtering ? 90 : 80))
        thumbnail: slot.station.thumbnail || ""
        broadcastBadge: slot.station.badge || ""
        cachedThumbnail: slot.station.cachedThumbnail
          || (grid.service && grid.service.savedStationCover ? grid.service.savedStationCover(thumbnail, true) : "")
        tone: grid.panel.selectionAccent
        // Match the station API target. Resizing the window should never churn
        // between a 500px texture and an upsampled 960px copy of the same art.
        decodeSize: 500
        stationKey: slot.station.path || slot.name
        radius: Style.space(10)
        CardAction {
          id: playButton
          stationPath: slot.station.path
          objectName: "launchPlay_" + slot.index
          // Keep the call sign and the center of the station logo clear.
          // Recycled delegates can switch between Pandora and radio.
          // A single binding avoids conflicting anchors during that switch.
          x: slot.station.live ? 0 : (parent.width - width) / 2
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(slot.station.live ? 0 : 3)
          visible: grid.desktopCards
          enabled: grid.moving < 0 && !slot.starting
          width: Style.space(slot.station.live && grid.compactCards ? 36 : 44)
          height: Math.min(width, parent.height)
          diameter: Style.space(34)
          glyphSize: Style.space(22)
          glyph: "󰐊"
          focusable: true
          accented: slot.highlighted
          tooltipText: "Play " + slot.name + (slot.detail ? " · " + slot.detail : "")
          onClicked: grid.panel.playStation(slot.station.path)
        }
      }

      Loader {
        objectName: "launchCurrent_" + slot.index
        anchors.left: art.left
        anchors.leftMargin: slot.station.live ? 0 : 5
        y: slot.station.live ? art.y : art.y + art.height - height - 5
        visible: active
        active: slot.visible && (slot.currentStation || slot.starting)
          && !(slot.station.live && grid.desktopCards && art.height < Style.space(62))
        sourceComponent: Rectangle {
          width: 28
          height: 22
          radius: 7
          color: "#e010121d"
          PlaybackIndicator {
            anchors.centerIn: parent
            playing: slot.starting || grid.service.playing
            tone: slot.starting ? grid.panel.selectionAccent : "white"
          }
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
        FullLabel {
          width: parent.width
          textFormat: Text.PlainText
          horizontalAlignment: Text.AlignHCenter
          objectName: "launchDetail_" + slot.index
          staticLines: grid.compactCards || grid.touchLayout ? 1 : 2
          visible: !!slot.detail
          text: slot.detail
          font.family: grid.panel.displayFamily
          font.pixelSize: Style.space(grid.compactCards ? 10 : 12)
          font.letterSpacing: slot.radio ? 2 : 0
          font.weight: Font.Medium
          color: slot.highlighted ? grid.panel.selectionAccent : grid.panel.muted
        }
      }
      CardAction {
        stationPath: slot.station.path
        objectName: "launchPin_" + slot.index
        anchors.right: art.right
        anchors.top: art.top
        anchors.margins: Style.space(grid.touchLayout ? 3 : 0)
        width: Style.space(grid.touchLayout ? 44 : grid.compactCards ? 36 : 42)
        height: width
        diameter: Style.space(grid.touchLayout ? 32 : grid.compactCards ? 30 : 34)
        focusable: grid.desktopCards
        glyph: slot.pinned ? "󰐃" : "󰤱"
        accented: slot.pinned
        Accessible.name: tooltipText + ", " + slot.name
        Accessible.checkable: true
        Accessible.checked: slot.pinned
        tooltipText: slot.pinned ? "Unpin from My list" : "Pin to My list"
        visible: grid.touchLayout || grid.filtering || slot.pinned || hover.hovered || slot.highlighted || activeFocus
        onClicked: grid.pinStation(slot.station)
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
          Repeater { model: parent.visible ? 6 : 0; Rectangle { width: 3; height: 3; radius: 1.5; color: "white" } }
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
