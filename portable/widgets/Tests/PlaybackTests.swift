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
    state.track = ""
    state.watchPlayer = true
    state.lastStation = state.stations.first
    #expect(try state.widgetRecord(coverURL: file, cached: artwork).cover == artwork)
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

@Test func mirroredTransportHasAndroidOrderAndIndependentFeedback() throws {
    var s = try playing()
    s.watchPlayer = true
    s.canSnooze = true
    let card = try #require(WatchSnapshot(s))
    #expect(card.transport.map(\.id) == ["down", "snooze", "play", "skip", "up"])
    #expect(card.transport.map(\.command) == ["ban", "snooze", "pause", "next", "love"])
    let allEnabled = card.transport.allSatisfy { $0.enabled }
    #expect(allEnabled)
    #expect(s.command("snooze", target: card.token)?.0 == "snooze")
    #expect(s.command("ban", target: card.token)?.0 == "ban")
    s.thumbedDown = true
    #expect(WatchSnapshot(s)?.transport.first?.command == "unban")
    s.track = "another"
    for button in card.transport where !button.primary {
        #expect(s.command(button.command, target: card.token) == nil)
    }
    s.canRate = false
    s.canSnooze = false
    s.canSkip = false
    let blocked = try #require(WatchSnapshot(s))
    #expect(blocked.transport.filter(\.enabled).map(\.id) == ["play"])
    s.watchPlayer = false
    s.liveStation = true
    let live = try #require(StationCard(s))
    #expect(live.transport == blocked.transport)
}

@Test func oldWatchSnapshotStillDecodesWithoutNewCapabilities() throws {
    let old = #"{"title":"Song","subtitle":"Artist","token":"launch:track","playing":false,"skip":true,"liked":false}"#
    let card = try JSONDecoder().decode(WatchSnapshot.self, from: Data(old.utf8))
    #expect(card.transport.filter(\.enabled).map(\.id) == ["play", "skip", "up"])
    #expect(card.transport[2].command == "resume")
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

@Test func watchPlayerTakesPriorityOverStationActivity() throws {
    var s = try playing()
    #expect(StationCard(s) == nil)
    s.liveStation = true
    #expect(StationCard(s) != nil)
    s.playing = false
    s.starting = true
    #expect(StationCard(s)?.playing == true)
    s.watchPlayer = true
    #expect(StationCard(s) == nil)
    #expect(WatchSnapshot(s) != nil)
}

@Test func libraryPaging() throws {
    var s = try playing()
    s.stations = (0..<35).map { .init(path: "ST:\($0)", name: "Radio \($0)", pinned: $0 < 3) }
    s.lastStation = s.stations.last
    var page = s.page(startingAt: nil)
    #expect(page.previousPage == nil)
    #expect(page.resumeStation?.path == "ST:34")
    var visited = page.stations
    while let next = page.nextPage, visited.count < 40 {
        page = s.page(startingAt: next)
        visited += page.stations
    }
    #expect(visited == s.stations)
    #expect(page.stations.count == 2)
    #expect(page.previousPage == "ST:30")
    #expect(s.page(startingAt: "deleted").offset == 0)
    #expect(s.command("station", target: "ST:34")?.0 == "play")
    s.loading = true
    #expect(s.command("station", target: "ST:34") == nil)
}

@Test func extendedControls() throws {
    var s = try playing()
    #expect(s.command("snooze", target: s.trackToken) == nil)
    #expect(s.command("pin", target: s.trackToken) == nil)
    s.canPin = true
    s.pinned = false
    s.canSnooze = true
    #expect(s.command("pin", target: s.trackToken)?.0 == "addPin")
    #expect(s.command("unpin", target: s.trackToken) == nil)
    s.pinned = true
    #expect(s.command("pin", target: s.trackToken) == nil)
    #expect(s.command("unpin", target: s.trackToken)?.1 == s.stationPath)
    #expect(s.command("snooze", target: s.trackToken)?.1 == s.track)
    #expect(s.command("stop", target: s.trackToken)?.0 == "stop")
    for action in ["pin", "unpin", "snooze", "stop"] {
        #expect(s.command(action, target: "other:track") == nil)
    }
}

@Test func stationDialUsesTheLibraryNotTheCurrentPage() throws {
    var s = try playing()
    s.stations = (1...8).map { .init(path: "ST:\($0)", name: "Station \($0)", pinned: $0 < 3) }
    s.stationPath = "ST:8"
    let page = s.page(startingAt: "ST:4").compact()
    #expect(page.dialPrevious == "ST:7")
    #expect(page.dialNext == "ST:1")
    #expect(page.stations.first?.path == "ST:4")
    s.stations.removeFirst()
    #expect(s.command("station", target: try #require(page.dialNext)) == nil)
    s.track = ""
    let idle = s.page(startingAt: "ST:5").compact()
    #expect(idle.resumeStation?.path == "ST:2")
    #expect(idle.dialPrevious == "ST:8")
    #expect(idle.dialNext == "ST:3")
    s.lastStation = s.stations[2]
    let returning = s.page(startingAt: nil)
    #expect(returning.resumeStation?.path == "ST:4")
    #expect(returning.dialPrevious == "ST:3")
    #expect(returning.dialNext == "ST:5")
    s.stations = [try #require(s.lastStation)]
    let single = s.page(startingAt: nil)
    #expect(single.dialNext == nil && single.dialPrevious == nil)
    #expect(Playback().page(startingAt: nil).resumeStation == nil)
}

@Test func progressAndStorage() throws {
    var s = try playing()
    s.captured = Date(timeIntervalSinceReferenceDate: 100)
    s.duration = 240
    s.elapsed = 18
    #expect(s.progressInterval?.lowerBound.timeIntervalSinceReferenceDate == 82)
    #expect(s.progressInterval?.upperBound.timeIntervalSinceReferenceDate == 322)
    s.playing = false
    #expect(s.progressInterval == nil)
    let text = String(repeating: "🎶京都", count: 1000)
    s.stations = (0..<500).map { .init(path: "ST:\($0)", name: text, pinned: false) }
    s.lastStation = s.stations.last
    s.album = text
    s.recentStations = Array(s.stations.suffix(3))
    s.artist = text
    s.title = text
    s.station = text
    let compact = s.page(startingAt: "ST:30").compact()
    #expect(compact.lastStation?.path == "ST:499")
    #expect(compact.recents.first?.path == "ST:497")
    #expect(compact.stations.map(\.path) == ["ST:30", "ST:31", "ST:32"])
    #expect(try PropertyListEncoder().encode(compact).count < 4096)
}

@Test func expiredPlayback() throws {
    var state = try playing()
    let now = Date(timeIntervalSinceReferenceDate: 1000)
    state.captured = now
    state.elapsed = 50
    state.duration = 200
    state.artwork = Data([1, 2])
    state.lastStation = state.stations.first
    state.recentStations = state.stations
    state.nextPage = "ST:4"
    let expiry = try #require(state.widgetExpiry)
    #expect(expiry == now.addingTimeInterval(240))
    #expect(state.widgetSnapshot(at: expiry.addingTimeInterval(-1)) == state)
    let idle = state.widgetSnapshot(at: expiry)
    #expect(idle.track.isEmpty && !idle.playing && idle.artwork == nil)
    #expect(idle.widgetExpiry == nil)
    #expect(idle.command("next", target: state.trackToken) == nil)
    #expect(idle.command(.listen)?.1 == "ST:1")
    #expect(idle.recents == state.recents && idle.nextPage == "ST:4")
    state.playing = false
    #expect(state.widgetSnapshot(at: expiry) == state)
    #expect(state.widgetSnapshot(at: now.addingTimeInterval(7200)).track.isEmpty)
    state.reconnecting = true
    #expect(state.widgetExpiry == now.addingTimeInterval(900))
    state.reconnecting = false
    state.playing = true
    state.duration = nil
    #expect(state.widgetExpiry == now.addingTimeInterval(1800))
}

@Test func spokenStations() throws {
    var state = try playing()
    state.stations = [
        .init(path: "a", name: "PLÜM Radio", pinned: false),
        .init(path: "b", name: "L'été à Paris", pinned: true),
        .init(path: "c", name: "Blue Hour Radio", pinned: false),
        .init(path: "d", name: "Blue Hour", pinned: false),
        .init(path: "e", name: "Café", pinned: false),
        .init(path: "f", name: "Cafe", pinned: false)
    ]
    #expect(state.matchingStations(named: "  plum! ").map(\.path) == ["a"])
    #expect(state.matchingStations(named: "L’été  a paris RADIO").map(\.path) == ["b"])
    #expect(state.matchingStations(named: "blue hour").map(\.path) == ["d"])
    #expect(state.matchingStations(named: "Blue Hour Radio").map(\.path) == ["c"])
    #expect(state.matchingStations(named: "cafe").count == 2)
    #expect(state.matchingStations(named: "blue").isEmpty)
    #expect(state.matchingStations(named: "!").isEmpty)
    state.loading = true
    #expect(state.matchingStations(named: "plum").isEmpty)
    state.loading = false
    state.connected = false
    #expect(state.matchingStations(named: "plum").isEmpty)
}

@Test func returningToStation() throws {
    var state = try playing()
    state.stations.append(.init(path: "ST:2", name: "PLÜM Radio", pinned: false))
    state.lastStation = state.stations.last
    #expect(state.recents.map(\.path) == ["ST:2"])
    #expect(state.command(.previousStation) == nil)
    state.recentStations = Array(state.stations.reversed())
    #expect(state.command(.previousStation)?.1 == "ST:1")
    state.stations.removeFirst()
    #expect(state.command(.previousStation) == nil)
}

@Test func handsFreeCommands() throws {
    var s = try playing()
    s.stations.append(.init(path: "ST:2", name: "Night Drive", pinned: false))
    s.lastStation = s.stations.last
    #expect(s.command(.nextStation)?.1 == "ST:1")
    #expect(s.command(.firstPin)?.1 == "ST:1")
    #expect(s.command(.thumbsUp)?.1 == s.track)
    #expect(s.command(.pause)?.0 == "pause")
    #expect(s.command(.next)?.0 == "next")
    s.loved = true
    #expect(s.command(.thumbsUp) == nil)
    s.playing = false
    #expect(s.command(.listen)?.0 == "resume")
    s.track = ""
    #expect(s.command(.listen)?.1 == "ST:2")
    s.stations.removeLast()
    #expect(s.command(.listen) == nil)
    s.connected = false
    #expect(s.command(.firstPin) == nil)
    #expect(s.command(.nextStation) == nil)
}

@Test func dashboardCard() throws {
    var s = try playing()
    #expect(StationCard(s) == nil)
    s.liveStation = true
    s.artwork = Data(repeating: 1, count: 4096)
    let card = try #require(StationCard(s))
    #expect(card.progress == nil)
    #expect(card.token == s.trackToken)
    #expect(card.playing && card.title == "Rêve sans fin")
    let data = try JSONEncoder().encode(card)
    #expect(data.count < 4096)
    #expect(!String(decoding: data, as: UTF8.self).contains("Avicii Radio"))
    s.connected = false
    #expect(StationCard(s) == nil)
    s.connected = true
    s.track = ""
    #expect(StationCard(s) == nil)
}

@Test func dashboardClock() throws {
    var s = try playing()
    s.liveStation = true
    s.duration = 220
    s.elapsed = 55
    s.captured = Date(timeIntervalSinceReferenceDate: 100.1)
    let card = try #require(StationCard(s))
    #expect(card.progress?.interval?.lowerBound.timeIntervalSinceReferenceDate == 45)
    #expect(card.progress?.interval?.upperBound.timeIntervalSinceReferenceDate == 265)
    s.elapsed = 58
    s.captured = Date(timeIntervalSinceReferenceDate: 103.2)
    #expect(StationCard(s) == card)
    s.playing = false
    s.elapsed = 55
    let paused = try #require(StationCard(s))
    #expect(paused.progress?.fraction == 0.25 && paused.progress?.interval == nil)
    s.reconnecting = true
    s.elapsed = 400
    #expect(StationCard(s)?.progress?.fraction == 1)
    s.duration = 0
    #expect(StationCard(s)?.progress == nil)
}

@Test func seasonalTitleStaysWholeOnHomeAndWatch() throws {
    var state = try playing()
    state.watchPlayer = true
    state.title = "It’s the Most Wonderful Time of the Year"
    state.artist = "Andy Williams and the Robert Mersey Orchestra"
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let file = root.appendingPathComponent("helpers/micro-pandora.png").absoluteString
    let withWatch = try state.compact().widgetRecord(coverURL: file)
    let home = try PropertyListDecoder().decode(Playback.self, from: withWatch.bytes)
    #expect(home.title == state.title && home.artist == state.artist)
    #expect(withWatch.bytes.count <= 4096)
    let watchCover = try #require(withWatch.watchCover)
    state.artwork = watchCover
    let watch = try #require(WatchSnapshot(state))
    #expect(watch.title == state.title && watch.subtitle == state.artist)
    #expect(watch.cover == watchCover)
    #expect(try JSONEncoder().encode(watch).count <= 3840)
    let watchSource = try #require(CGImageSourceCreateWithData(watchCover as CFData, nil))
    let watchImage = try #require(CGImageSourceCreateImageAtIndex(watchSource, 0, nil))
    #expect(watchImage.width >= 80)
    let homeCover = try #require(withWatch.cover)
    let homeSource = try #require(CGImageSourceCreateWithData(homeCover as CFData, nil))
    let homeImage = try #require(CGImageSourceCreateImageAtIndex(homeSource, 0, nil))
    #expect(homeImage.width >= watchImage.width)

    state.watchPlayer = false
    let homeOnly = try state.compact().widgetRecord(coverURL: file)
    #expect(homeOnly.cover == homeCover)
    #expect(homeOnly.watchCover == nil)

    state.watchPlayer = true
    let reused = try state.compact().widgetRecord(coverURL: file, cached: homeCover, cachedWatch: watchCover)
    #expect(reused.cover == homeCover && reused.watchCover == watchCover)
}

@Test func widgetBoundsExceptionalGraphemesWithoutReplacementCharacters() throws {
    let joined = String(repeating: "👩🏽‍🎤", count: 1000)
    let limited = boundedSongLabel(joined)
    #expect(limited.utf8.count <= 320)
    #expect(limited.allSatisfy { $0 == "👩🏽‍🎤" })
}

@Test func coverPaletteUsesFiveSourceColorsWithReadableRoles() throws {
    let swatches = [
        AlbumSwatch(rgb: 0xc31928, weight: 42), AlbumSwatch(rgb: 0x15892c, weight: 24),
        AlbumSwatch(rgb: 0x1955c7, weight: 17), AlbumSwatch(rgb: 0xedaf2b, weight: 11),
        AlbumSwatch(rgb: 0xaa299c, weight: 6)
    ]
    let theme = try #require(AlbumPalette(swatches))
    #expect(Set(theme.surfaces).count == 5 && Set(theme.accents).count == 5)
    #expect(theme.weights[0] > theme.weights[1])
    for i in swatches.indices {
        // The surface is a darkened version of the same source, never an unrelated replacement.
        let input = swatches[i].rgb
        let surface = theme.surfaces[i]
        for (a, b) in [(16, 8), (16, 0), (8, 0)] {
            if (input >> a) & 255 > (input >> b) & 255 {
                #expect((surface >> a) & 255 >= (surface >> b) & 255)
            }
        }
        #expect(AlbumPalette.contrast(theme.ink, surface) >= 7)
        #expect(AlbumPalette.contrast(theme.accents[i], surface) >= 4.5)
        #expect(AlbumPalette.contrast(theme.accents[i], 0) >= 4.5)
    }

    #expect(AlbumPalette(nil) == nil && AlbumPalette([]) == nil)
    let grayscale = try #require(AlbumPalette([.init(rgb: 0x4a4a4a, weight: 100)]))
    #expect(Set(grayscale.accents).count == 5)
    #expect(grayscale.accents.allSatisfy { $0 & 255 == ($0 >> 8) & 255 && $0 & 255 == ($0 >> 16) & 255 })
    let sparse = try #require(AlbumPalette([.init(rgb: 0x4b92c0, weight: 100)]))
    #expect(sparse.accents.allSatisfy { $0 & 255 > ($0 >> 8) & 255 && ($0 >> 8) & 255 > ($0 >> 16) & 255 })
}

@Test func fiveCoverColorsFitAlongsideArtworkInBothWidgetPayloads() throws {
    var state = try playing()
    state.title = "It’s the Most Wonderful Time of the Year"
    state.artist = "Andy Williams and the Robert Mersey Orchestra"
    state.albumColors = [
        .init(rgb: 0xb32f5c, weight: 30), .init(rgb: 0x92d46c, weight: 25),
        .init(rgb: 0x4268c1, weight: 20), .init(rgb: 0xf0cb38, weight: 15),
        .init(rgb: 0xb196d2, weight: 10)
    ]
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let file = root.appendingPathComponent("helpers/micro-pandora.png").absoluteString
    state.liveStation = true
    let station = try #require(StationCard(state))
    #expect(station.albumColors == state.albumColors)
    #expect(try JSONEncoder().encode(station).count <= 3840)
    state.watchPlayer = true
    let record = try state.compact().widgetRecord(coverURL: file)
    #expect(record.bytes.count <= 4096 && record.cover != nil)
    let home = try PropertyListDecoder().decode(Playback.self, from: record.bytes)
    #expect(home.albumColors == state.albumColors)
    let watchCover: Data = try #require(record.watchCover)
    state.artwork = watchCover
    let watch = try #require(WatchSnapshot(state))
    #expect(watch.albumColors == state.albumColors && watch.cover != nil)
    #expect(try JSONEncoder().encode(watch).count <= 3840)
    #expect(watch.title == state.title && watch.subtitle == state.artist)
}

@Test func firstWatchActivityHasMetadataThenOnlyMatchingCover() throws {
    var state = try playing()
    state.watchPlayer = true
    state.playing = false
    state.starting = true
    state.title = "First Song on a Cold Start"
    let firstURL = "file:///fixtures/first.png"
    let firstArt = Data(repeating: 7, count: 1200)
    let previousArt = Data(repeating: 5, count: 1200)
    let opening = try #require(state.watchSnapshot(coverURL: "", savedToken: "old:track",
                                                   savedURL: "file:///fixtures/old.png", savedCover: previousArt))
    #expect(opening.title == state.title && opening.subtitle == "Starting…" && opening.cover == nil)
    let staleWrite = try #require(state.watchSnapshot(coverURL: firstURL, savedToken: "old:track",
                                                      savedURL: firstURL, savedCover: previousArt))
    #expect(staleWrite.cover == nil)
    state.playing = true
    state.starting = false
    let first = try #require(state.watchSnapshot(coverURL: firstURL, savedToken: state.trackToken,
                                                 savedURL: firstURL, savedCover: firstArt))
    #expect(first.cover == firstArt && first.title == opening.title && first.subtitle == state.artist)
    #expect(try JSONEncoder().encode(first).count <= 3840)
    let oldToken = state.trackToken
    state.track = "native:second-song"
    state.title = "Second Song"
    let second = try #require(state.watchSnapshot(coverURL: "file:///fixtures/second.png", savedToken: oldToken,
                                                  savedURL: firstURL, savedCover: firstArt))
    #expect(second.title == state.title && second.cover == nil)
    state.watchPlayer = false
    #expect(state.watchSnapshot(coverURL: firstURL, savedToken: oldToken, savedURL: firstURL, savedCover: firstArt) == nil)
}

@Test func watchActivityStartsOnlyInAuthorizedForegroundOrIntent() {
    #expect(WatchActivityAdmission.mayStart(foreground: true, fromLiveActivityIntent: false, enabled: true))
    #expect(WatchActivityAdmission.mayStart(foreground: false, fromLiveActivityIntent: true, enabled: true))
    #expect(!WatchActivityAdmission.mayStart(foreground: false, fromLiveActivityIntent: false, enabled: true))
    #expect(!WatchActivityAdmission.mayStart(foreground: true, fromLiveActivityIntent: true, enabled: false))
}

@Test func watchLifecycleDistinguishesOSExpiryDismissalAndStop() throws {
    var song = try playing()
    song.watchPlayer = true
    var lifecycle = WatchActivityLifecycle()
    #expect(!WatchActivityLifecycle.isConfirmedStop(song))
    lifecycle.activityDisappeared(userDismissed: false)
    #expect(!lifecycle.dismissed)

    lifecycle.activityDisappeared(userDismissed: true)
    #expect(lifecycle.dismissed)
    song.track = ""
    song.reconnecting = true
    #expect(!WatchActivityLifecycle.isConfirmedStop(song))
    #expect(lifecycle.dismissed)
    song.reconnecting = false
    #expect(WatchActivityLifecycle.isConfirmedStop(song))
    lifecycle.playbackStopped()

    song.track = "next-session-track"
    #expect(WatchSnapshot(song) != nil && !lifecycle.dismissed)
    #expect(WatchActivityAdmission.mayStart(foreground: false, fromLiveActivityIntent: true, enabled: true))
}

@Test func watchCanRecoverAnAlreadyEndedCardWithoutAnotherEvent() {
    var lifecycle = WatchActivityLifecycle()
    // The state stream might attach after this transition; a direct read
    // must initiate the same one-shot reconciliation as a notification.
    #expect(lifecycle.reconcile(id: "ended", phase: .ended) == .settleEnd)
    #expect(lifecycle.reconcile(id: "ended", phase: .ended) == .ignore)
    #expect(lifecycle.settledEnd(id: "another-card", phase: .ended) == .ignore)
    #expect(lifecycle.settledEnd(id: "ended", phase: .ended) == .replace)
    #expect(!lifecycle.dismissed)
    #expect(lifecycle.reconcile(id: "replacement", phase: .active) == .ignore)
}

@Test func watchRenewsStaleContentAndDoesNotBringBackARemovedCard() {
    var lifecycle = WatchActivityLifecycle()
    #expect(lifecycle.reconcile(id: "one", phase: .active, contentChanged: true) == .update)
    #expect(lifecycle.reconcile(id: "one", phase: .stale, contentChanged: false) == .update)
    #expect(lifecycle.reconcile(id: "one", phase: .ended) == .settleEnd)
    #expect(lifecycle.reconcile(id: "one", phase: .dismissed) == .suppress)
    #expect(lifecycle.settledEnd(id: "one", phase: .ended) == .ignore)
    #expect(lifecycle.dismissed)
    #expect(lifecycle.reconcile(id: "one", phase: .stale) == .ignore)
    lifecycle.playbackStopped()
    #expect(lifecycle.reconcile(id: "new", phase: .active, contentChanged: true) == .update)
}

@Test func watchSettlementRechecksCurrentStateAndDoesNotLeakAcrossStop() {
    var lifecycle = WatchActivityLifecycle()
    #expect(lifecycle.reconcile(id: "old", phase: .ended) == .settleEnd)
    lifecycle.playbackStopped()
    #expect(lifecycle.settledEnd(id: "old", phase: .ended) == .ignore)
    #expect(lifecycle.reconcile(id: "current", phase: .ended) == .settleEnd)
    #expect(lifecycle.settledEnd(id: "current", phase: .dismissed) == .suppress)
    #expect(lifecycle.dismissed)
}

@Test func phoneArtworkCacheRejectsMixedWritesAndClearsAllSlots() throws {
    var items = [String: Data]()
    func read(_ field: String) -> Data? { items[field] }
    func remove(_ field: String) { items.removeValue(forKey: field) }
    func write(_ field: String, _ data: Data) -> Bool {
        #expect(data.count <= 3_072)
        items[field] = data
        return true
    }

    let a = Data(repeating: 35, count: 12_102)
    let b = Data(repeating: 75, count: 19_500)
    let idA = try #require(PhoneCoverCache.store(a, read: read, write: write, remove: remove))
    #expect(PhoneCoverCache.load(idA, read: read) == a)
    items["2"]?[0] = 12
    #expect(PhoneCoverCache.load(idA, read: read) == nil)
    #expect(PhoneCoverCache.store(a, read: read, write: write, remove: remove) == idA)

    let failed = PhoneCoverCache.store(b, read: read, write: { key, data in
        if key == "1" {
            #expect(PhoneCoverCache.load(idA, read: read) == nil)
            return false
        }
        return write(key, data)
    }, remove: remove)
    #expect(failed == nil && items.isEmpty)
    let idB = try #require(PhoneCoverCache.store(b, read: read, write: write, remove: remove))
    #expect(PhoneCoverCache.load(idA, read: read) == nil)
    #expect(PhoneCoverCache.load(idB, read: read) == b)
    #expect(items.count <= PhoneCoverCache.chunkCount + 1)
    PhoneCoverCache.clear(remove: remove)
    #expect(items.isEmpty && PhoneCoverCache.load(idB, read: read) == nil)
}

@Test func firstTrackMetadataDoesNotWaitForArtwork() throws {
    var song = try playing()
    song.watchPlayer = true
    let tiny = Data([1, 2, 3])
    let payload = try song.widgetRecord(coverURL: "file:///unavailable-cover.jpg",
                                        cached: tiny, cachedWatch: tiny, includeArtwork: false)
    let first = try PropertyListDecoder().decode(Playback.self, from: payload.bytes)
    #expect(first.title == song.title && first.playing && first.canPause)
    #expect(first.trackToken == song.trackToken)
    #expect(first.artwork == nil && payload.watchCover == nil)
    #expect(first.watchSnapshot(coverURL: "file:///unavailable-cover.jpg", savedToken: nil,
                                savedURL: "", savedCover: nil)?.title == song.title)
}

@Test func tinyArtworkNeverBecomesAFullCardPhoneCover() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: url) }
    let bitmap = try #require(CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(bitmap.makeImage())
    let writer = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(writer, image, nil)
    try #require(CGImageDestinationFinalize(writer))
    #expect(PhoneCoverCache.phoneImage(for: url.absoluteString) == nil)
    var song = try playing()
    song.watchPlayer = true
    #expect(try song.widgetRecord(coverURL: url.absoluteString).watchCover != nil)
}

@Test func highResolutionCoverIsLocalAndMirrorKeepsTinyCover() throws {
    var song = try playing()
    song.watchPlayer = true
    // A generated 620 px sleeve keeps this test independent of the
    // repository's much smaller logo and never makes a network request.
    let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: sourceURL) }
    let context = try #require(CGContext(data: nil, width: 620, height: 620, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    for y in 0..<10 {
        for x in 0..<10 {
            context.setFillColor(red: Double(x) / 9, green: Double(y) / 9,
                                 blue: Double((x * 7 + y * 3) % 10) / 9, alpha: 1)
            context.fill(CGRect(x: x * 62, y: y * 62, width: 62, height: 62))
        }
    }
    let image = try #require(context.makeImage())
    let writer = try #require(CGImageDestinationCreateWithURL(sourceURL as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(writer, image, nil)
    try #require(CGImageDestinationFinalize(writer))
    let url = sourceURL.absoluteString
    let hd = try #require(PhoneCoverCache.phoneImage(for: url))
    let ref = PhoneCoverCache.coverID(hd)
    let record = try song.widgetRecord(coverURL: url, phoneCoverID: ref)
    let thumbnail = try #require(record.watchCover)
    let home = try PropertyListDecoder().decode(Playback.self, from: record.bytes)
    #expect(home.phoneCoverID == ref && record.bytes.count <= 4_096)
    let mirror = try #require(song.watchSnapshot(coverURL: url, savedToken: song.trackToken, savedURL: url,
                                                 savedCover: thumbnail, savedPhoneCoverID: ref))
    #expect(mirror.cover == thumbnail && mirror.phoneCoverID == ref)
    #expect(try JSONEncoder().encode(mirror).count <= 3_840)
    let hdSource = try #require(CGImageSourceCreateWithData(hd as CFData, nil))
    let hdImage = try #require(CGImageSourceCreateImageAtIndex(hdSource, 0, nil))
    let thumbSource = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
    let thumbImage = try #require(CGImageSourceCreateImageAtIndex(thumbSource, 0, nil))
    #expect(hdImage.width >= max(256, thumbImage.width * 2))
    #expect(hd.count <= PhoneCoverCache.maxBytes)
    song.track = "different"
    #expect(song.watchSnapshot(coverURL: url, savedToken: mirror.token, savedURL: url,
                              savedCover: thumbnail, savedPhoneCoverID: ref)?.phoneCoverID == nil)
}

@Test func widgetRestoreLinkDoesNotReplaceLegitimatePlaybackControls() throws {
    var state = Playback()
    #expect(state.widgetRestoreURL?.absoluteString == "micro-pandora://open")
    state.connected = true
    state.loading = true
    #expect(state.widgetRestoreURL != nil)
    state = try playing()
    #expect(state.widgetRestoreURL == nil)
    state.loading = true
    #expect(state.widgetRestoreURL == nil)
    state.track = ""
    state.loading = false
    #expect(state.widgetRestoreURL == nil) // An idle saved station still uses its button.
}
