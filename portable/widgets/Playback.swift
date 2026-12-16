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

    // Intents can arrive from a previous rendering or a previous run of the app.
    // Bind feedback and transport to the song that was actually on the display.
    func command(_ action: String, target: String) -> (String, String)? {
        guard connected else { return nil }
        if action == "station" {
            guard stations.contains(where: { $0.path == target }) else { return nil }
            return ("play", target)
        }
        guard !track.isEmpty, target == trackToken else { return nil }
        switch action {
        case "pause" where playing || reconnecting: return ("toggle", track)
        case "resume" where !playing && !reconnecting: return ("toggle", track)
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
