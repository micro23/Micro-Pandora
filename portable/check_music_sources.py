"""Offline regression for desktop source switching, native playback and favorites."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from PySide6.QtCore import QCoreApplication, QEvent
from PySide6.QtQml import QQmlEngine, QQmlExpression
from PySide6.QtWidgets import QApplication

from check import Fixture, tone, wait
from main import create
from native_pandora import PandoraError
from personal_music import PersonalLibrary, parse_playlist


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
        expect("service.nativeBackend.ready && service.musicSourcesAvailable")
        js('service.nativeBackend.login("player@example.invalid", "fixture", false)')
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
        js('service.activateStation("ST:personal:picked")')
        expect('service.title === "Kick drum" && service.playing && service.status.canGoNext')
        assert js('service.lyricsKey') == ""
        js("service.toggleLove()")
        expect("service.loved && service.stationRows.length === 2")
        catalog = PersonalLibrary(disk / "personal-music.json")
        assert catalog.data["favorites"] == [str(sample)]
        js("service.next()")
        expect('service.title === "Second track" && service.playing')
        host.queue_music_source("music-source", {"source": "pandora", "restore": False})
        expect('!service.personalActive && service.connected && service.stationRows.length === 2 && !service.playing')
        assert client.session == "fixture"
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
        verify(directory)
    print("Passed native desktop source selection, local playback, next track, persistent favorites, Pandora isolation and M3U validation")
