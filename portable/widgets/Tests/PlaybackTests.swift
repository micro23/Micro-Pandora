import Foundation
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
    #expect(s.command(action, target: "test-session:native-41") == nil)
}
@Test func playbackAndRating() throws {
    var s = try playing()
    #expect(s.command("pause", target: s.trackToken)?.0 == "toggle")
    #expect(s.command("resume", target: s.trackToken) == nil)
    #expect(s.command("next", target: s.trackToken)?.1 == s.track)
    #expect(s.command("love", target: s.trackToken)?.0 == "love")
    #expect(s.command("ban", target: s.trackToken)?.0 == "ban")
    s.loved = true
    #expect(s.command("love", target: s.trackToken) == nil)
    #expect(s.command("unlove", target: s.trackToken)?.0 == "love")
    s.playing = false
    s.canRate = false
    s.canSkip = false
    #expect(s.command("resume", target: s.trackToken)?.0 == "toggle")
    #expect(s.command("unlove", target: s.trackToken) == nil)
    #expect(s.command("next", target: s.trackToken) == nil)
    s.reconnecting = true
    #expect(s.command("pause", target: s.trackToken)?.0 == "toggle")
    #expect(s.command("resume", target: s.trackToken) == nil)
}
