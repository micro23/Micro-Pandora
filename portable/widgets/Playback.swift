import AppIntents
import Foundation
import Security

struct Playback: Codable, Equatable, Sendable {
    struct Theme: Codable, Hashable, Sendable {
        let background: UInt32
        let foreground: UInt32
        let accent: UInt32
    }

    struct Station: Codable, Equatable, Sendable, Identifiable {
        let path: String
        let name: String
        let pinned: Bool
        var id: String { path }
    }

    var connected = false
    var loading = false
    var track = ""
    var title = ""
    var artist = ""
    var station = ""
    var stationPath = ""
    var playing = false
    var reconnecting = false
    var canSkip = false
    var canRate = false
    var loved = false
    var thumbedDown = false
    var stations: [Station] = []
    // Optional for cached entries from the original two-widget release.
    var lastStation: Station?
    var liveStation: Bool?
    var canPin: Bool?
    var pinned: Bool?
    var canSnooze: Bool?
    var album: String?
    var duration: Double?
    var elapsed: Double?
    var captured: Date?
    var stationCount: Int?
    var offset: Int?
    var nextPage: String?
    var previousPage: String?
    var theme: Theme?
    var artwork: Data?
    var session: String?

    var trackToken: String { (session ?? "") + ":" + track }
    var pausable: Bool { playing || reconnecting }
    var resumeStation: Station? { lastStation ?? stations.first }
    var progressInterval: ClosedRange<Date>? {
        guard playing, let captured, let duration, duration > 0 else { return nil }
        let start = captured.addingTimeInterval(-min(duration, max(0, elapsed ?? 0)))
        return start...start.addingTimeInterval(duration)
    }

    // Only the host has the library. Page buttons point to the first station
    // on the destination page so reordering can't silently retarget a tap.
    func page(startingAt path: String?) -> Self {
        var copy = self
        let start = path.flatMap { key in stations.firstIndex { $0.path == key } } ?? 0
        copy.offset = start
        copy.stationCount = stations.count
        copy.stations = Array(stations.dropFirst(start).prefix(3))
        copy.previousPage = start > 0 ? stations[max(0, start - 3)].path : nil
        copy.nextPage = start + 3 < stations.count ? stations[start + 3].path : nil
        return copy
    }

    // Leave room for an image even with very long Unicode labels. Paths are
    // opaque identifiers and must not be truncated.
    func compact() -> Self {
        func label(_ text: String) -> String {
            var bytes = text.utf8.prefix(112)
            while !bytes.isEmpty {
                if let label = String(validating: bytes, as: UTF8.self) { return label }
                bytes = bytes.dropLast()
            }
            return ""
        }
        func shortcut(_ station: Station) -> Station {
            Station(path: station.path, name: label(station.name), pinned: station.pinned)
        }
        var copy = self
        copy.title = label(title)
        copy.artist = label(artist)
        copy.station = label(station)
        copy.album = album.map(label)
        copy.stations = stations.map(shortcut)
        copy.lastStation = lastStation.map(shortcut)
        return copy
    }

    static let playerKind = "MicroPandora.Player"
    static let stationsKind = "MicroPandora.Stations"
    static let driveKind = "MicroPandora.Drive"
    static var item: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WidgetAccessGroup") as? String,
              !group.isEmpty else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "Micro-Pandora.Widget",
                kSecAttrAccount as String: "current",
                kSecAttrAccessGroup as String: group]
    }

    static func load() -> Playback {
        guard var query = item else { return Playback() }
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let bytes = result as? Data,
              let value = try? PropertyListDecoder().decode(Playback.self, from: bytes) else { return Playback() }
        return value
    }

    // Intents can arrive from a previous rendering or a previous run of the app.
    // Bind feedback and transport to the song that was actually on the display.
    func command(_ action: String, target: String) -> (String, String)? {
        guard connected, !loading else { return nil }
        if action == "station" {
            guard stations.contains(where: { $0.path == target }) else { return nil }
            return ("play", target)
        }
        guard !track.isEmpty, target == trackToken else { return nil }
        switch action {
        case "pause" where pausable: return ("pause", track)
        case "resume" where !pausable: return ("resume", track)
        case "stop": return ("stop", track)
        case "snooze" where canSnooze == true: return ("snooze", track)
        case "pin" where canPin == true && pinned == false: return ("addPin", stationPath)
        case "unpin" where canPin == true && pinned == true: return ("removePin", stationPath)
        case "next" where canSkip: return ("next", track)
        case "love" where canRate && !loved, "unlove" where canRate && loved: return ("love", track)
        case "ban" where canRate && !thumbedDown, "unban" where canRate && thumbedDown: return ("ban", track)
        default: return nil
        }
    }
}

struct PlayerIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Control Micro-Pandora"
    static let isDiscoverable = false

    @Parameter(title: "Control") var action: String
    @Parameter(title: "Selection") var target: String

    init() {}
    init(_ action: String, _ target: String) {
        self.action = action
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // AudioPlaybackIntent runs in the player process even from a widget.
        #if !WIDGET_EXTENSION
        try await WidgetBridge.perform(action, target: target)
        #endif
        return .result()
    }
}

// Voice and Control Center actions target the *current* player. Widget buttons
// rendered for a particular song continue to require that exact track token.
enum RadioAction: String, AppEnum {
    case listen, pause, next, firstPin, nextStation, thumbsUp, snooze, pin, stop

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Radio control")
    static let caseDisplayRepresentations: [RadioAction: DisplayRepresentation] = [
        .listen: "Play radio", .pause: "Pause radio", .next: "Skip song",
        .firstPin: "Play first pin", .nextStation: "Play next station",
        .thumbsUp: "Like song", .snooze: "Snooze song", .pin: "Pin station", .stop: "Stop radio"
    ]
}

extension Playback {
    func command(_ action: RadioAction) -> (String, String)? {
        guard connected, !loading else { return nil }
        switch action {
        case .listen:
            if !track.isEmpty { return command("resume", target: trackToken) }
            return resumeStation.flatMap { command("station", target: $0.path) }
        case .firstPin:
            return stations.first(where: \.pinned).flatMap { command("station", target: $0.path) }
        case .nextStation:
            guard !stations.isEmpty else { return nil }
            let current = stations.firstIndex { $0.path == stationPath } ?? -1
            return command("station", target: stations[(current + 1) % stations.count].path)
        case .thumbsUp: return command("love", target: trackToken)
        default: return command(action.rawValue, target: trackToken)
        }
    }
}

struct RadioIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Control radio"
    @Parameter(title: "Action", default: .listen) var action: RadioAction
    static var parameterSummary: some ParameterSummary { Summary("\(\.$action)") }

    init() {}
    init(_ action: RadioAction) { self.action = action }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await WidgetBridge.perform("radio", target: action.rawValue)
        #endif
        return .result()
    }
}

#if !WIDGET_EXTENSION
struct RadioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RadioIntent(), phrases: [
            "\(\.$action) in \(.applicationName)",
            "\(\.$action) on \(.applicationName)"
        ], shortTitle: "Control radio", systemImageName: "radio")
        AppShortcut(intent: RadioIntent(.listen), phrases: [
            "Play \(.applicationName)", "Resume \(.applicationName)"
        ], shortTitle: "Play radio", systemImageName: "play.fill")
    }
}
#endif
