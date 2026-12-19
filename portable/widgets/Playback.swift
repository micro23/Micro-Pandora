import AppIntents
import Foundation
import Security

struct Playback: Codable, Equatable, Sendable {
    struct Theme: Codable, Equatable, Sendable {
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
    // Optional so an installed widget can read a snapshot from the previous build.
    var starting: Bool?
    var watchPlayer: Bool?
    var reconnecting = false
    var canSkip = false
    var canRate = false
    var loved = false
    var thumbedDown = false
    var stations: [Station] = []
    var theme: Theme?
    var artwork: Data?
    var session: String?

    var trackToken: String { (session ?? "") + ":" + track }
    var canPause: Bool { playing || reconnecting || starting == true }

    func reflects(_ action: String, target: String) -> Bool {
        if action == "station" { return stationPath == target && canPause }
        if trackToken != target { return true }
        switch action {
        case "pause": return !canPause
        case "resume": return canPause
        case "love": return loved
        case "unlove": return !loved
        case "ban": return thumbedDown
        case "unban": return !thumbedDown
        default: return false  // Next requires a new track token.
        }
    }

    static let playerKind = "MicroPandora.Player"
    static let stationsKind = "MicroPandora.Stations"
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

    func ready(for action: String, target: String) -> Bool {
        // Library and pinned order arrive independently during a cold launch.
        connected && (action != "station" || (!loading && stations.contains { $0.path == target }))
    }

    // WidgetKit can display a previous song after the player has advanced.
    // Explicit Play/Pause apply to the current session. Never skip or rate a
    // different song, or let controls from an older launch start playback.
    func command(_ action: String, target: String) -> (String, String)? {
        guard ready(for: action, target: target) else { return nil }
        if action == "station" { return ("play", target) }
        guard !track.isEmpty, let session, !session.isEmpty, target.hasPrefix(session + ":") else { return nil }
        if action == "pause" && canPause { return ("pause", track) }
        if action == "resume" && !canPause { return ("resume", track) }
        guard target == trackToken else { return nil }
        switch action {
        case "next" where canSkip: return ("next", track)
        case "love" where canRate && !loved, "unlove" where canRate && loved: return (action, track)
        case "ban" where canRate && !thumbedDown, "unban" where canRate && thumbedDown: return (action, track)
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

// The mirrored Live Activity has a 4 KB budget for static and dynamic data.
// Share only the current song and opaque session token, never the station list.
struct WatchSnapshot: Codable, Hashable, Sendable {
    let title: String
    let subtitle: String
    let token: String
    let playing: Bool
    let skip: Bool
    let liked: Bool?
    var cover: Data?

    init?(_ state: Playback) {
        guard state.watchPlayer == true, state.connected, !state.track.isEmpty,
              let session = state.session, !session.isEmpty else { return nil }
        func line(_ value: String) -> String {
            String(decoding: value.utf8.prefix(96), as: UTF8.self)
        }
        title = line(state.title.isEmpty ? state.station : state.title)
        subtitle = state.reconnecting ? "Reconnecting…" : state.starting == true ? "Starting…"
            : line(state.artist.isEmpty ? state.station : state.artist)
        token = state.trackToken
        playing = state.canPause
        skip = state.canSkip
        liked = state.canRate ? state.loved : nil
        cover = state.artwork
        let encoder = JSONEncoder()
        guard let bytes = try? encoder.encode(self) else { return nil }
        if bytes.count > 3840 {
            cover = nil
            guard let text = try? encoder.encode(self), text.count <= 3840 else { return nil }
        }
    }
}

#if os(iOS)
import ActivityKit

struct WatchPlayerAttributes: ActivityAttributes {
    typealias ContentState = WatchSnapshot
}
#endif
