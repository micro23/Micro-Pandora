pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as C

Rectangle {
  id: eq
  objectName: "winampEqualizer"
  required property var processor
  required property var skin
  signal dismiss()
  signal options()
  signal themes()
  property var levels: presets[0]
  property string current: "Flat"
  readonly property var labels: ["PREAMP","70","180","320","600","1K","3K","6K","12K","14K","16K"]
  readonly property var names: ["Flat","Rock","Pop","Classical","Dance","Live","Bass"]
  readonly property var presets: [
    [0,0,0,0,0,0,0,0,0,0,0], [-3,5,3,-3,-5,-2,3,6,7,7,7], [-2,-1,3,5,6,4,0,-2,-2,-1,-1],
    [0,0,0,0,0,0,0,-4,-4,-4,-6], [-3,6,5,2,0,0,-4,-5,-5,0,0],
    [-2,-3,0,2,3,4,4,2,2,2,2], [-4,6,6,5,2,0,0,0,0,0,0]]
  readonly property real size: Math.max(8,Math.min(14,height*.066,width*.023))
  readonly property bool modern: skin[0] === "Winamp Modern"
  readonly property color body: modern ? "#d8dce6" : skin[2]
  readonly property color ink: modern ? "#182138" : skin[3]
  readonly property color key: modern ? "#a4aec2" : skin[13]
  readonly property color lettering: modern ? "#0c1424" : skin[14]
  readonly property color rail: modern ? "#273049" : skin[9]
  readonly property color accent: modern ? "#3184ff" : skin[4]
  function update() {
    if (processor?.engaged) processor.configure(true,levels,balance.value)
  }
  function adjust(i,v) {
    let copy = levels.slice()
    copy[i] = Math.round(v)
    levels = copy
    current = "Custom"
    update()
  }
  function choose(i) {
    current = names[i]
    levels = presets[i]
    update()
  }
  radius: size
  border.width: 2
  border.color: rail
  gradient: Gradient {
    GradientStop { position: 0; color: Qt.darker(eq.body,1.4) }
    GradientStop { position: .09; color: Qt.lighter(eq.body,1.1) }
    GradientStop { position: .81; color: eq.body }
    GradientStop { position: 1; color: Qt.darker(eq.body,1.35) }
  }
  component Label: Text {
    textFormat: Text.PlainText
    font.bold: true
    font.pixelSize: eq.size
    color: eq.ink
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    minimumPixelSize: 7
    fontSizeMode: Text.Fit
  }
  component Cap: Rectangle {
    radius: Math.min(width,height)/2
    border.color: eq.rail
    gradient: Gradient {
      GradientStop { position: 0; color: Qt.lighter(eq.key,1.65) }
      GradientStop { position: .45; color: Qt.lighter(eq.key,1.3) }
      GradientStop { position: 1; color: Qt.darker(eq.key,1.2) }
    }
  }
  component Key: C.Button {
    padding: 0
    background: Cap {
      border.color: parent.activeFocus || parent.hovered ? eq.accent : eq.rail
      border.width: parent.down || parent.activeFocus ? 2 : 1
    }
    contentItem: Label { text: parent.text; color: eq.lettering }
  }
  Item {
    x: parent.width*.036
    width: parent.width*.205
    y: parent.height*.05
    height: parent.height*.71
    Label { width: parent.width; height: parent.height*.15; text: "L    BALANCE    R" }
    C.Slider {
      id: balance
      width: parent.width
      y: parent.height*.13
      height: parent.height*.23
      from: -100
      to: 100
      stepSize: 1
      Accessible.name: "Balance"
      onMoved: eq.update()
      background: Rectangle {
        y: balance.height*.39
        height: balance.height*.22
        width: balance.width
        radius: height/2
        color: eq.rail
      }
      handle: Cap {
        width: balance.width*.22
        height: balance.height*.56
        y: (balance.height-height)/2
        x: balance.leftPadding + balance.visualPosition*balance.availableWidth - balance.visualPosition*width
      }
      TapHandler { onDoubleTapped: { balance.value = 0; eq.update() } }
    }
    Key {
      objectName: "eqPower"
      y: parent.height*.38
      width: parent.width*.7
      height: parent.height*.18
      text: eq.processor?.engaged ? "ON" : "OFF"
      onClicked: eq.processor.configure(!eq.processor.engaged,eq.levels,balance.value)
      Rectangle {
        anchors.left: parent.right
        anchors.leftMargin: parent.width*.1
        anchors.verticalCenter: parent.verticalCenter
        width: parent.height*.55
        height: width
        radius: width/2
        color: eq.processor?.engaged ? eq.accent : eq.rail
        border.color: eq.ink
      }
    }
    Key {
      y: parent.height*.59
      width: parent.width
      height: parent.height*.18
      text: "RESET"
      onClicked: { balance.value = 0; eq.choose(0) }
    }
    Key {
      objectName: "eqPresets"
      y: parent.height*.81
      width: parent.width
      height: parent.height*.19
      text: eq.current.toUpperCase() + " ▾"
      onClicked: menu.open()
      C.Menu {
        id: menu
        width: Math.max(105,parent.width)
        background: Rectangle { color: eq.skin[9]; border.color: eq.accent }
        Repeater {
          model: eq.names
          C.MenuItem {
            required property int index
            required property string modelData
            objectName: "eqPreset" + index
            text: modelData
            height: 27
            background: Rectangle { color: parent.highlighted ? eq.skin[11] : eq.skin[9] }
            contentItem: Label { text: parent.text; color: parent.highlighted ? eq.skin[12] : eq.skin[10] }
            onTriggered: eq.choose(index)
          }
        }
      }
    }
  }
  Repeater {
    model: 3
    Label {
      required property int index
      x: eq.width*.308
      y: eq.height*(.07+.26*index)
      width: eq.width*.094
      height: eq.height*.1
      text: ["+12 dB","0 dB","−12 dB"][index]
    }
  }
  Repeater {
    model: eq.labels
    Item {
      id: band
      required property int index
      required property string modelData
      x: eq.width*(index ? .409+(index-1)*.056 : .255)
      width: eq.width*.056
      height: eq.height*.8
      C.Slider {
        id: fader
        objectName: "eqFader"+band.index
        Accessible.name: band.modelData
        orientation: Qt.Vertical
        width: parent.width
        y: parent.height*.044
        height: parent.height*.865
        from: -12
        to: 12
        stepSize: 1
        padding: 0
        value: eq.levels[band.index]
        onMoved: eq.adjust(band.index,value)
        TapHandler { onDoubleTapped: eq.adjust(band.index,0) }
        background: Item {
          Rectangle {
            anchors.centerIn: parent
            width: Math.min(11,parent.width*.32)
            height: parent.height*.94
            radius: width/2
            color: eq.rail
            border.color: Qt.darker(eq.body,1.45)
            border.width: 2
          }
          Repeater {
            model: 25
            Rectangle {
              required property int index
              x: 0
              y: fader.height*(.104+index*.033)
              height: 1
              width: fader.width*(index%6 ? .073 : .20)
              color: eq.ink
              opacity: .58
            }
          }
        }
        handle: Cap {
          x: (fader.width-width)/2
          y: fader.visualPosition*(fader.height-height)
          width: Math.min(20,fader.width*.56)
          height: fader.height*.21
          border.color: fader.activeFocus || fader.pressed ? eq.accent : eq.rail
        }
        C.ToolTip.visible: pressed
        C.ToolTip.text: Math.round(value)+" dB"
      }
      Rectangle {
        y: parent.height*.91
        height: parent.height*.12
        width: parent.width*(band.index ? 1 : 2.75)
        color: eq.rail
        border.color: eq.body
        Label { anchors.fill: parent; color: eq.modern ? "white" : eq.skin[10]; text: band.modelData }
      }
    }
  }
  Row {
    x: eq.width*.036
    y: eq.height*.853
    height: eq.height*.125
    Key { width: eq.width*.25; height: parent.height; text: "EQUALIZER"; onClicked: eq.dismiss() }
    Key { width: eq.width*.215; height: parent.height; text: "OPTIONS"; onClicked: eq.options() }
    Key { width: eq.width*.32; height: parent.height; text: "COLOR THEMES"; onClicked: eq.themes() }
    Key { objectName: "eqClose"; width: eq.width*.14; height: parent.height; text: "▲"; onClicked: eq.dismiss() }
  }
  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    width: parent.width*.92
    height: eq.size*1.8
    color: eq.rail
    visible: !!eq.processor?.message
    Label { anchors.fill: parent; text: eq.processor?.message || ""; color: eq.modern ? "white" : eq.skin[10] }
  }
}
