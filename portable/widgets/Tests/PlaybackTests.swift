import Foundation
import ImageIO
import Testing

@testable import WidgetModel

private func playing() throws -> Playback {
    let source = #"""
        {"connected":true,"loading":false,"track":"native-42","title":"Rêve sans fin","artist":"PLÜM","station":"PLÜM Radio","stationPath":"ST:2","playing":true,"reconnecting":false,"canSkip":true,"canRate":true,"loved":false,"thumbedDown":false,"stations":[{"path":"ST:1","name":"Avicii Radio","pinned":true}]}
        """#
    var s = try JSONDecoder().decode(Playback.self, from: Data(source.utf8))
    s.session = "test-session"
    return s
}
@Test func roundTrip() throws {
    var s = try playing()
    #expect(s.theme == nil) // Existing widget snapshots predate the phone palette.
    s.theme = Playback.Theme(background: 0xf4f5f8, foreground: 0x20212a, accent: 0x365fba)
    s.artwork = Data(repeating: 31, count: 2900)
    let data = try PropertyListEncoder().encode(s)
    #expect(data.count < 4096)
    #expect(try PropertyListDecoder().decode(Playback.self, from: data) == s)
}
@Test func widgetPalette() throws {
    let json = #"{"background":1710886,"foreground":12634869,"accent":8037111}"#
    let colors = try JSONDecoder().decode(Playback.Theme.self, from: Data(json.utf8))
    #expect(colors.background == 0x1a1b26)
    #expect(colors.foreground == 0xc0caf5)
    #expect(colors.accent == 0x7aa2f7)
}
@Test func selections() throws {
    var s = try playing()
    #expect(s.command("station", target: "ST:1")?.1 == "ST:1")
    #expect(s.command("station", target: "ST:99") == nil)
    s.connected = false
    #expect(s.command("station", target: "ST:1") == nil)
    #expect(s.command("pause", target: s.trackToken) == nil)
}
@Test(arguments: ["pause", "resume", "next", "love", "ban", "unlove", "unban"])
func previousRun(_ action: String) throws {
    let s = try playing()
    #expect(s.command(action, target: "old-session:native-42") == nil)
    if !["pause", "resume"].contains(action) {
        #expect(s.command(action, target: "test-session:native-41") == nil)
    }
}
@Test func delayedWidgetRefresh() throws {
    var s = try playing()
    let old = "test-session:native-41"
    #expect(s.command("pause", target: old)?.1 == s.track)
    s.playing = false
    #expect(s.command("resume", target: old)?.1 == s.track)
    #expect(s.command("resume", target: "old-session:native-41") == nil)
    s.loading = true
    #expect(!s.ready(for: "station", target: "ST:1"))
    s.loading = false
    #expect(!s.ready(for: "station", target: "ST:3"))
    s.stations.append(.init(path: "ST:3", name: "New", pinned: true))
    #expect(s.command("station", target: "ST:3")?.1 == "ST:3")
}
@Test func playbackAndRating() throws {
    var s = try playing()
    #expect(s.command("pause", target: s.trackToken)?.0 == "pause")
    #expect(s.command("resume", target: s.trackToken) == nil)
    #expect(s.command("next", target: s.trackToken)?.1 == s.track)
    #expect(s.command("love", target: s.trackToken)?.0 == "love")
    #expect(s.command("ban", target: s.trackToken)?.0 == "ban")
    s.loved = true
    #expect(s.command("love", target: s.trackToken) == nil)
    #expect(s.command("unlove", target: s.trackToken)?.0 == "unlove")
    s.playing = false
    s.canRate = false
    s.canSkip = false
    #expect(s.command("resume", target: s.trackToken)?.0 == "resume")
    #expect(s.command("unlove", target: s.trackToken) == nil)
    #expect(s.command("next", target: s.trackToken) == nil)
    s.reconnecting = true
    #expect(s.command("pause", target: s.trackToken)?.0 == "pause")
    #expect(s.command("resume", target: s.trackToken) == nil)
}

@Test func actionAcknowledgement() throws {
    var s = try playing()
    let token = s.trackToken
    #expect(!s.reflects("pause", target: token))
    #expect(!s.reflects("love", target: token))
    s.playing = false
    #expect(s.reflects("pause", target: token))
    s.loved = true
    #expect(s.reflects("love", target: token))
    #expect(!s.reflects("next", target: token))
    s.starting = true
    #expect(s.command("pause", target: token)?.0 == "pause")
    #expect(s.command("resume", target: token) == nil)
    #expect(s.reflects("station", target: "ST:2"))
    s.track = "native-43"
    #expect(s.reflects("next", target: token))
}

@Test func realCoverSurvivesWidgetStorage() throws {
    var state = try playing()
    state.stations = (1...3).map { .init(path: "ST:\($0)", name: "Station \($0)", pinned: true) }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let file = root.appendingPathComponent("helpers/micro-pandora.png").absoluteString
    let result = try state.widgetRecord(coverURL: file)
    #expect(result.bytes.count <= 4096)
    let decoded = try PropertyListDecoder().decode(Playback.self, from: result.bytes)
    let artwork = try #require(decoded.artwork)
    let source = try #require(CGImageSourceCreateWithData(artwork as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width >= 56)
    #expect(decoded.trackToken == state.trackToken)
    state.playing = false
    #expect(try state.widgetRecord(coverURL: file, cached: artwork).cover == artwork)
    #expect(try state.widgetRecord(coverURL: "https://example.invalid/cover").cover == nil)
    #expect(try state.widgetRecord(coverURL: "").cover == nil)
    state.connected = false
    #expect(try state.widgetRecord(coverURL: file, cached: artwork).cover == nil)
}

@Test func watchPlayerIsOptInAndScopedToOneTrack() throws {
    var s = try playing()
    #expect(WatchSnapshot(s) == nil)
    s.watchPlayer = true
    s.artwork = Data(repeating: 7, count: 1400)
    let current = try #require(WatchSnapshot(s))
    #expect(current.title == s.title && current.subtitle == s.artist)
    #expect(current.cover == s.artwork && current.playing)
    #expect(s.command("next", target: current.token)?.0 == "next")
    s.track = "new-song"
    #expect(s.command("next", target: current.token) == nil)
    s.connected = false
    #expect(WatchSnapshot(s) == nil)
}

@Test func watchPlayerHonorsActivityBudget() throws {
    var s = try playing()
    s.watchPlayer = true
    s.artwork = Data(repeating: 255, count: 3200)
    s.title = String(repeating: "🎵", count: 2200)
    s.artist = ""
    let compact = try #require(WatchSnapshot(s))
    #expect(compact.cover == nil && compact.subtitle == s.station)
    #expect(try JSONEncoder().encode(compact).count <= 3840)
    s.track = String(repeating: "x", count: 5000)
    #expect(WatchSnapshot(s) == nil)
}
