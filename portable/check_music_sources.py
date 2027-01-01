"""Offline regression for desktop source switching, native playback and favorites."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from threading import Event

from PySide6.QtCore import QCoreApplication, QEvent
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtQuick import QQuickItem
from PySide6.QtWidgets import QApplication

from check import Fixture, tone, wait
from main import create
from native_pandora import PandoraError
from personal_music import PersonalLibrary, parse_playlist


def verify_local_index(directory):
    """Cross-folder browsing must not fetch playlists, leak paths or replace the queue."""
    root = Path(directory)
    library = PersonalLibrary(root / "index-test.json")
    folder = root / "nested"
    library.data["groups"]["labels"] = {"kind": "folder", "source": str(folder), "name": "Labels"}
    names = ["A.B.mp3", ".hidden.flac", "..wav", "Zoë 🎵.MP3", "song.", ".a", "plain"]
    tracks = [str(folder / "Album" / name) for name in names] + [str(folder / "Root.aac")]
    assert library.describe("labels", tracks) == [
        {"index": i, "label": Path(name).stem + "\nAlbum"} for i, name in enumerate(names)
    ] + [{"index": len(names), "label": "Root"}]
    assert library.describe("labels", tracks, current=lambda: False) == []
    first, other = root / "picked.wav", root / "collection"
    second = other / "record.wav"
    other.mkdir()
    first.touch()
    second.touch()
    library.data.update(picked=[str(first)], favorites=[str(first)], groups={
        "folder": {"kind": "folder", "source": str(other), "name": "Recordings"},
        "gone": {"kind": "folder", "source": str(root / "gone"), "name": "Missing"},
        "web": {"kind": "https", "source": "https://example.invalid/private", "name": "Web"},
    })
    library.queue, library.cursor = [str(first)], 0
    with patch("personal_music.network_playlist", side_effect=AssertionError("unexpected request")):
        found, rows, skipped = library.local_index({str(second): "Artist · Album"}, lambda: True)
        assert [location for _, location in found] == [str(first), str(second)]
        assert "Artist · Album" in rows[1]["label"] and "Recordings" in rows[1]["label"]
        assert str(root) not in str(rows) and "https://" not in str(rows)
        assert skipped == 1 and library.local_index({}, lambda: False) == ([], [], 0)
    assert library.queue == [str(first)] and library.cursor == 0

    # Metadata-only ID3v2.3 fixture. No audio or decoder required.
    def frame(name, value):
        raw = b"\x01" + value.encode("utf-16")
        return name + len(raw).to_bytes(4, "big") + b"\0\0" + raw
    body = frame(b"TIT2", "Unheard") + frame(b"TPE1", "Zoë") + frame(b"TALB", "Night")
    size = bytes((len(body) >> shift) & 127 for shift in (21, 14, 7, 0))
    tagged = other / "unplayed.mp3"
    tagged.write_bytes(b"ID3\x03\0\0" + size + body)
    (other / "bad.mp3").write_bytes(b"ID3\x03\0\0\x7f\x7f\x7f\x7f" + b"TIT2\x7f\xff\xff\xff\0\0")
    found, rows, _ = library.local_index({}, lambda: True)
    labels = {Path(path).name: row["label"] for (_, path), row in zip(found, rows)}
    assert "Unheard · Zoë · Night" in labels[tagged.name]
    assert "unplayed" in labels[tagged.name] and "bad" in labels["bad.mp3"]
    assert str(root) not in str(rows) and library.cursor == 0


def verify(directory):
    disk = Path(directory)
    app = QApplication([])
    client = Fixture()
    with patch("main.QStandardPaths.writableLocation", return_value=directory):
        engine, host = create(app, False, client)
    host.audio.output.setMuted(True)
    root = engine.rootObjects()[0]
    context = QQmlEngine.contextForObject(root)

    def js(code):
        expr = QQmlExpression(context, root, code)
        value, _ = expr.evaluate()
        if expr.hasError():
            raise AssertionError(expr.error().toString())
        return value

    def expect(code):
        for _ in range(140):
            if js(code):
                return
            wait(50)
        raise AssertionError(f"{code}; title={js('service.title')!r}, status={js('JSON.stringify(service.status)')}")

    try:
        js("service.updater.automaticChecks = false")
        # The command channel opens before the initial restore has finished.
        # Wait for the same permission as the sign-in button.
        expect("service.nativeBackend.canSignIn && service.musicSourcesAvailable")
        assert js('service.nativeBackend.login("player@example.invalid", "fixture", false)')
        expect('service.connected && service.stationRows.length === 2 && !service.personalActive')
        assert client.session == "fixture"
        sample = disk / "Kick drum.wav"
        second = disk / "Second track.wav"
        sample.write_bytes(tone())
        second.write_bytes(tone())
        host.queue_music_source("music-add", {"kind": "files", "locations": [sample.as_uri(), second.as_uri()]})
        expect('service.personalActive && service.connected && service.stationRows.length === 1')
        assert js('service.nativeBackend.signOut()') is False
        assert client.session == "fixture"
        # A blocked directory scan must not trap Pause on the playback queue.
        started, release = Event(), Event()
        resolve = PersonalLibrary.resolve
        def delayed(library, station, **options):
            started.set()
            assert release.wait(15)
            return resolve(library, station, **options)
        with patch.object(PersonalLibrary, "resolve", delayed):
            js('service.activateStation("ST:personal:picked")')
            expect("service.status.switchingStation")
            assert started.wait(3)
            with patch.object(host, "enqueue", wraps=host.enqueue) as enqueue:
                assert js('service.nativeBackend.send("pause", null)')
                enqueue.assert_any_call("input", {"action": "pause", "value": None})
            expect("!service.status.switchingStation")
            release.set()
            for _ in range(100):
                if not host.bridge._scanning:
                    break
                wait(50)
            assert not host.bridge._scanning and host.bridge.item is None
        js('service.activateStation("ST:personal:picked")')
        expect('service.title === "Kick drum" && service.playing && service.status.canGoNext')
        assert js('service.lyricsKey') == ""
        expect('service.listening.queue.length === 2')
        assert str(disk) not in js('JSON.stringify(service.listening.queue)')
        assert host.audio.player.source().isEmpty()
        js('service.listening.requested("Music queue")')
        wait()
        window = next(w for w in app.allWindows() if w.objectName() == "fullWindow")
        def control(key):
            item = window.findChild(QQuickItem, key)
            assert item and item.isVisible() and item.isEnabled(), key
            return item
        control("browseLocal").clicked.emit()
        expect('service.listening.localMusic.length === 2 && !service.status.indexBusy')
        expect('!service.status.localMusic && !service.status.musicQueue && !service.status.musicRow')
        query = control("localMusicSearch")
        results = control("localMusicResults")
        for term, count in (("TRACK second", 1), ("no match", 0), ("", 2)):
            query.setProperty("text", term)
            wait(80)
            assert results.property("count") == count
        control("toolsClose").clicked.emit()
        wait()
        assert str(disk) not in js('JSON.stringify(service.listening.localMusic)')
        assert js('service.title === "Kick drum" && service.playing')
        js('service.nativeBackend.send("music-local", {index:1, catalog:service.status.localIndexId - 1})')
        wait(100)
        assert js('service.title === "Kick drum"')
        js('service.nativeBackend.send("music-local", {index:1, catalog:service.status.localIndexId})')
        expect('service.title === "Second track" && service.playing')
        js('service.nativeBackend.send("music-index", {index:0, queue:service.status.queueId})')
        expect('service.title === "Kick drum" && service.playing')
        js("service.toggleLove()")
        expect("service.loved && service.stationRows.length === 2")
        catalog = PersonalLibrary(disk / "personal-music.json")
        assert catalog.data["favorites"] == [str(sample)]
        js("service.next()")
        expect('service.title === "Second track" && service.playing')
        host.queue_music_source("music-source", {"source": "pandora", "restore": False})
        expect('!service.personalActive && service.connected && service.stationRows.length === 2 && !service.playing')
        assert client.session == "fixture"
        expect('service.listening.queue.length === 0 && service.listening.localMusic.length === 0')
        host.queue_music_source("music-source", {"source": "personal"})
        expect("service.personalActive && service.stationRows.length === 2")
        js('service.activateStation("ST:personal:favorites")')
        expect('service.title === "Kick drum" && service.playing')
    finally:
        host.shutdown()
        engine.deleteLater()
        QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)


if __name__ == "__main__":
    base = "https://example.invalid/path/mix.m3u"
    result = parse_playlist(base, """\ufeff#EXTM3U
relative%20track.wav
relative%20track.wav
https://other.invalid/not-allowed.mp3
http://example.invalid/not-allowed.mp3
../second.ogg
""")
    assert result == ["https://example.invalid/path/relative%20track.wav", "https://example.invalid/second.ogg"]
    try:
        parse_playlist(base, "#EXT-X-TARGETDURATION:4")
    except PandoraError:
        pass
    else:
        raise AssertionError("HLS was accepted as a music playlist")
    with TemporaryDirectory() as directory:
        verify_local_index(directory)
        verify(directory)
    print("Passed local indexing, duplicate removal, cancellation, queue preservation, native desktop source selection, local playback, next track, persistent favorites, Pandora isolation and M3U validation")
