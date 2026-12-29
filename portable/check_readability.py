"""Offline listening tools QA against actual QML. All text and artwork are synthetic."""
import os
from pathlib import Path
import sys

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")
os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtGui import QAccessible, QGuiApplication
from PySide6 import QtQuick  # Register window and item types before loading QML.
from PySide6.QtCore import QUrl, QPointF
from PySide6.QtTest import QTest
from PySide6.QtQml import QQmlComponent, QQmlEngine


def find(item, name):
    if item.objectName() == name:
        return item
    for child in item.childItems():
        answer = find(child, name)
        if answer is not None:
            return answer


def transport_top(window):
    item = find(window.contentItem(), "toolsPlayPause")
    assert item and item.isVisible()
    point = item.mapToScene(QPointF())
    assert item.height() >= 44 and point.y() + item.height() <= window.height() + 1
    assert point.x() >= 0 and point.x() + item.width() <= window.width() + 1
    return point.y()


def check(root):
    engine = QQmlEngine()
    c = QQmlComponent(engine)
    c.setData(b'''
import QtQuick
import QtQuick.Controls
ApplicationWindow {
    id: win
    visible: true
    width: 320
    height: 568
    property string choice: "Lyrics"
    property string mode: "dark"
    property string track: "Signal Across the Northern Harbour"
    color: mode === "light" ? "#fff" : "#111"
    QtObject {
        id: state
        property bool readingLyrics: false
        property string scope: "local"
        property var preferences: ({})
        signal requested(string page)
    }
    QtObject {
        id: service
        readonly property var listening: state
        readonly property var status: ({})
        readonly property bool hasMedia: true
        readonly property bool playing: true
        readonly property bool canGoNext: false
        readonly property bool reconnecting: false
        readonly property bool lyricsOn: true
        readonly property bool liveRadio: false
        readonly property real lyricPositionSeconds: 0
        readonly property real lyricsOffsetSeconds: 0
        readonly property string radioArtist: ""
        readonly property string radioTitle: ""
        readonly property string title: win.track
        readonly property string artist: "Avery Emerson and the Midnight Strings with a guest instrumentalist"
        readonly property string album: "The Breakwater Sessions, the Extended Collection"
        readonly property string stationName: "Harbour Radio"
        readonly property string artUrl: ""
        readonly property string themeMode: win.mode
        readonly property var lyricLines: [
          {time:0,text:"Orange lights across the bay"},
          {time:1,text:"One last ferry heads for home"},
          {time:2,text:"Waves unfold around the pier"},
          {time:3,text:"Every window holds a star"}]
    }
    ListeningTools { id: ui; playerService: service }
    onChoiceChanged: state.requested(choice)
    Component.onCompleted: state.requested(choice)
}
''',QUrl.fromLocalFile(str(Path(root,'qml-1.1.1','ToolsTest.qml').resolve())))
    assert c.isReady(), c.errorString()
    win = c.create()
    assert win
    for width, height in [(320, 568), (390, 844), (680, 480), (1280, 800)]:
        win.resize(width, height)
        for mode in ("dark", "light"):
            win.setProperty("mode", mode)
            for page in ("Lyrics", "Minimal player"):
                win.setProperty("choice", page)
                QTest.qWait(100)
                y = transport_top(win)
                toggle = find(win.contentItem(), "toolsPlayPause")
                skip = next(item for item in toggle.parentItem().childItems() if item.property("text") == "Next")
                info = QAccessible.queryAccessibleInterface(skip)
                assert info.text(QAccessible.Text.Name) == "Next" and info.state().disabled
                assert info.text(QAccessible.Text.Description) == "Unavailable"
                assert skip.opacity() >= .7 and not skip.isEnabled()
                assert toggle.isEnabled() and toggle.opacity() == 1
                assert toggle.height() >= 44 and skip.height() >= 44
                if page == "Lyrics":
                    reader = find(win.contentItem(), "lyricReader")
                    print(width, height, mode, "lyrics viewport", round(reader.width()),
                          round(reader.height()), "transport", round(y), flush=True)
                    if width in (320, 390) and len(sys.argv) > 1:
                        folder = Path(sys.argv[1])
                        folder.mkdir(parents=True, exist_ok=True)
                        assert win.grabWindow().save(str(folder / f"lyrics-{width}-{mode}.png"))
                    assert reader.width() > 180 and reader.height() > 35
                win.setProperty("track", "UnbrokenName" * 32 + " (Alternate Session)")
                QTest.qWait(100)
                assert abs(y - transport_top(win)) < 1.1
                win.setProperty("track", "Signal Across the Northern Harbour")
    win.close()
    del win, c, engine


if __name__ == "__main__":
    app = QGuiApplication([])
    check(Path(__file__).resolve().parents[1])
    print("Both listening views passed title replacement and transport placement at four window sizes in both themes.")
