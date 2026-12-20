import AppIntents
import Foundation
import Security

// Keep the five heaviest real visualizer swatches in the widget snapshot.
struct AlbumSwatch: Codable, Hashable, Sendable {
    let rgb: UInt32
    let weight: UInt8
}

struct AlbumPalette {
    let surfaces: [UInt32]
    let accents: [UInt32]
    let ink: UInt32 = 0xfafafa
    let weights: [Double]

    init?(_ swatches: [AlbumSwatch]?) {
        var seen = Set<UInt32>()
        let colors = Array((swatches ?? []).filter {
            $0.rgb <= 0xffffff && $0.weight > 0 && seen.insert($0.rgb).inserted
        }.prefix(5))
        guard !colors.isEmpty else { return nil }
        let samples = (0..<5).map { colors[$0 % colors.count] }
        // Related tones fill missing roles without inventing another hue.
        surfaces = samples.enumerated().map { index, swatch in
            let saturation = index >= colors.count ? 0.32 + Double(index) * 0.07 : 0.62
            let dark = Self.mix(0, swatch.rgb, by: saturation)
            return Self.mix(dark, 0x101010, by: 0.56)
        }
        accents = samples.enumerated().map { index, swatch in
            let light = index >= colors.count ? 0.48 + Double(index) * 0.08 : 0.27
            var result = Self.mix(swatch.rgb, 0xffffff, by: light)
            while Self.contrast(result, 0x282828) < 4.5 {
                result = Self.mix(result, 0xffffff, by: 0.19)
            }
            return result
        }
        weights = samples.enumerated().map { index, swatch in
            index >= colors.count ? 0.2 : max(0.2, Double(swatch.weight) / 100)
        }
    }

    static func mix(_ a: UInt32, _ b: UInt32, by amount: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let first = Double((a >> shift) & 255)
            let second = Double((b >> shift) & 255)
            return result | (UInt32((first + (second - first) * amount).rounded()) << shift)
        }
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { value, channel in
                let c = Double((rgb >> channel.0) & 255) / 255
                let linear = c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                return value + channel.1 * linear
            }
        }
        let a = luminance(a), b = luminance(b)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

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
    var starting: Bool?
    var watchPlayer: Bool?
    var reconnecting = false
    var canSkip = false
    var canRate = false
    var loved = false
    var thumbedDown = false
    var stations: [Station] = []
    // Optional for cached entries from the original two-widget release.
    var lastStation: Station?
    var recentStations: [Station]?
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
    var dialPrevious: String?
    var dialNext: String?
    var dialStart: Station?
    var theme: Theme?
    var albumColors: [AlbumSwatch]?
    var artwork: Data?
    var phoneCoverID: String?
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
        case "addPin": return pinned == true
        case "removePin": return pinned == false
        case "stop": return track.isEmpty
        default: return false  // Next requires a new track token.
        }
    }

    var pausable: Bool { canPause }
    var resumeStation: Station? { lastStation ?? dialStart ?? stations.first }
    var recents: [Station] { recentStations ?? lastStation.map { [$0] } ?? [] }
    var previousStation: Station? { recents.first { $0.path != stationPath } }
    var progressInterval: ClosedRange<Date>? {
        guard playing, let captured, let duration, duration > 0 else { return nil }
        let start = captured.addingTimeInterval(-min(duration, max(0, elapsed ?? 0)))
        return start...start.addingTimeInterval(duration)
    }

    // A terminated host can't request a WidgetKit reload. Schedule a local
    // fallback entry after the last known song and a short transition window.
    var widgetExpiry: Date? {
        guard let captured, !track.isEmpty else { return nil }
        if reconnecting { return captured.addingTimeInterval(15 * 60) }
        if let interval = progressInterval { return interval.upperBound.addingTimeInterval(90) }
        return captured.addingTimeInterval(playing ? 30 * 60 : 2 * 60 * 60)
    }

    var widgetRestoreURL: URL? {
        // Let native controls keep their AppIntents. Only a cold, disconnected,
        // or restoring card offers a whole-card hop to the host app.
        guard !connected || (loading && track.isEmpty) else { return nil }
        return URL(string: "micro-pandora://open")
    }

    func widgetSnapshot(at date: Date) -> Self {
        guard let expiry = widgetExpiry, date >= expiry else { return self }
        var idle = Playback()
        idle.connected = connected
        idle.theme = theme
        idle.lastStation = lastStation
        idle.recentStations = recentStations
        idle.stations = stations
        idle.stationCount = stationCount
        idle.offset = offset
        idle.previousPage = previousPage
        idle.nextPage = nextPage
        idle.dialStart = dialStart
        if idle.resumeStation?.path == stationPath {
            idle.dialPrevious = dialPrevious
            idle.dialNext = dialNext
        }
        return idle
    }

    // Prefer a full name, then try the same name without the "Radio" suffix.
    // Never choose the first station from ambiguous voice input.
    func matchingStations(named input: String) -> [Station] {
        guard connected, !loading else { return [] }
        func words(_ text: String) -> [Substring] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                         locale: Locale(identifier: "en_US_POSIX"))
                .split { !$0.isLetter && !$0.isNumber }
        }
        func base(_ components: [Substring]) -> [Substring] {
            components.count > 1 && components.last == "radio" ? Array(components.dropLast()) : components
        }
        let query = words(input)
        guard !query.isEmpty else { return [] }
        var exact: [Station] = []
        var alternate: [Station] = []
        for station in stations {
            let name = words(station.name)
            if name == query { exact.append(station) }
            else if base(name) == base(query) { alternate.append(station) }
        }
        return exact.isEmpty ? alternate : exact
    }

    // Only the host has the library. Page buttons point to the first station
    // on the destination page so reordering can't silently retarget a tap.
    func page(startingAt path: String?) -> Self {
        var copy = self
        // Resolve adjacent stations against the entire library. The Stations
        // widget can be on a different page, and a tap must survive reordering.
        copy.dialStart = lastStation == nil ? stations.first : nil
        copy.dialPrevious = nil
        copy.dialNext = nil
        let current = track.isEmpty ? copy.resumeStation?.path : stationPath
        if stations.count > 1, let i = stations.firstIndex(where: { $0.path == current }) {
            copy.dialPrevious = stations[(i + stations.count - 1) % stations.count].path
            copy.dialNext = stations[(i + 1) % stations.count].path
        }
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
        copy.title = boundedSongLabel(title)
        copy.artist = boundedSongLabel(artist)
        copy.station = label(station)
        copy.album = album.map(label)
        copy.stations = stations.map(shortcut)
        copy.lastStation = lastStation.map(shortcut)
        copy.dialStart = dialStart.map(shortcut)
        copy.recentStations = recentStations.map { $0.prefix(3).map(shortcut) }
        return copy
    }

    static let dialKind = "MicroPandora.Dial"
    static let playerKind = "MicroPandora.Player"
    static let stationsKind = "MicroPandora.Stations"
    static let driveKind = "MicroPandora.Drive"
    static let recentsKind = "MicroPandora.Recents"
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
        case "stop": return ("stop", track)
        case "snooze" where canSnooze == true: return ("snooze", track)
        case "pin" where canPin == true && pinned == false: return ("addPin", stationPath)
        case "unpin" where canPin == true && pinned == true: return ("removePin", stationPath)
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

// Voice and Control Center actions target the *current* player. Widget buttons
// rendered for a particular song continue to require that exact track token.
enum RadioAction: String, AppEnum {
    case listen, pause, next, firstPin, nextStation, previousStation, thumbsUp, snooze, pin, stop

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Radio control")
    static let caseDisplayRepresentations: [RadioAction: DisplayRepresentation] = [
        .listen: "Play radio", .pause: "Pause radio", .next: "Skip song",
        .firstPin: "Play first pin", .nextStation: "Play next station",
        .previousStation: "Play previous station",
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
        case .previousStation:
            return previousStation.flatMap { command("station", target: $0.path) }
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

#if os(iOS)
// A playback action can also start the station card from a locked phone.
// ActivityKit grants background starts only during a LiveActivityIntent.
extension PlayerIntent: LiveActivityIntent {}
extension RadioIntent: LiveActivityIntent {}
#endif

#if os(iOS) && !WIDGET_EXTENSION
struct PlayStationIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Play a station by name"
    @Parameter(title: "Station", requestValueDialog: "Which station?") var station: String
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$station)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = try await WidgetBridge.readyPlayer(), state.connected else {
            return .result(dialog: "Open Micro-Pandora on your iPhone to reconnect.")
        }
        let matches = state.matchingStations(named: station)
        guard let choice = matches.first else {
            throw $station.needsValueError("I couldn't find that station. What is its full name?")
        }
        guard matches.count == 1 else {
            throw $station.needsValueError("More than one station matches. Try another station name.")
        }
        try await WidgetBridge.perform("station", target: choice.path)
        return .result(dialog: "Starting \(choice.name).")
    }
}

struct RadioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RadioIntent(), phrases: [
            "\(\.$action) in \(.applicationName)",
            "\(\.$action) on \(.applicationName)"
        ], shortTitle: "Control radio", systemImageName: "radio")
        AppShortcut(intent: RadioIntent(.listen), phrases: [
            "Play \(.applicationName)", "Resume \(.applicationName)"
        ], shortTitle: "Play radio", systemImageName: "play.fill")
        AppShortcut(intent: PlayStationIntent(), phrases: [
            "Choose a station in \(.applicationName)", "Play a station on \(.applicationName)"
        ], shortTitle: "Choose a station", systemImageName: "music.note.list")
    }
}
#endif

/// Identical radio controls for the player widget and interactive Live Activities.
/// A station chooser has its own navigation; there is no Previous song action.
struct RadioTransportControl: Identifiable, Equatable {
    let id: String
    let command: String
    let icon: String
    let title: String
    let enabled: Bool
    var primary = false
    var selected = false

    static func strip(paused: Bool, reconnecting: Bool = false, down: Bool?, snooze: Bool,
                      skip: Bool, up: Bool?, canToggle: Bool = true) -> [Self] {
        [
            Self(id: "down", command: down == true ? "unban" : "ban",
                 icon: down == true ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                 title: down == true ? "Undo thumbs down" : "Thumbs down",
                 enabled: down != nil, selected: down == true),
            Self(id: "snooze", command: "snooze", icon: "moon.zzz.fill",
                 title: "Tired of this song", enabled: snooze),
            Self(id: "play", command: paused ? "resume" : "pause",
                 icon: paused ? "play.fill" : "pause.fill",
                 title: reconnecting ? "Cancel automatic resume" : paused ? "Play" : "Pause",
                 enabled: canToggle, primary: true),
            Self(id: "skip", command: "next", icon: "forward.end.fill",
                 title: "Skip forward", enabled: skip),
            Self(id: "up", command: up == true ? "unlove" : "love",
                 icon: up == true ? "hand.thumbsup.fill" : "hand.thumbsup",
                 title: up == true ? "Undo thumbs up" : "Thumbs up",
                 enabled: up != nil, selected: up == true)
        ]
    }
}

// Bound exceptional metadata without cutting a Unicode grapheme in half.
func boundedSongLabel(_ text: String, maxBytes: Int = 320) -> String {
    if text.utf8.count <= maxBytes { return text }
    var length = 0
    return String(text.prefix { character in
        length += String(character).utf8.count
        return length <= maxBytes
    })
}

// Starting a widget action from the Lock Screen has a narrower system
// permission than an ordinary update. Never bypass explicit disable/dismiss.
struct WatchActivityLifecycle {
    enum Phase { case active, stale, ended, dismissed }
    enum Reaction { case ignore, update, settleEnd, replace, suppress }

    private(set) var dismissed = false
    private var checkingEnd: String?

    mutating func reconcile(id: String, phase: Phase, contentChanged: Bool = false) -> Reaction {
        if dismissed { return .ignore }
        switch phase {
        case .active: return contentChanged ? .update : .ignore
        case .stale: return .update
        case .ended:
            // Both a state read and an event can report the same End. Schedule
            // the fallback exactly once, even if the event arrived too early.
            guard checkingEnd != id else { return .ignore }
            checkingEnd = id
            return .settleEnd
        case .dismissed:
            activityDisappeared(userDismissed: true)
            return .suppress
        }
    }

    mutating func settledEnd(id: String, phase: Phase) -> Reaction {
        guard checkingEnd == id else { return .ignore }
        checkingEnd = nil
        if phase == .dismissed { return reconcile(id: id, phase: phase) }
        return phase == .ended && !dismissed ? .replace : .ignore
    }

    mutating func activityDisappeared(userDismissed: Bool) {
        checkingEnd = nil
        // ActivityKit doesn't reveal why a card was removed. Don't interpret
        // .dismissed as proof of a natural expiry or bring it straight back.
        if userDismissed { dismissed = true }
    }

    mutating func playbackStopped() {
        checkingEnd = nil
        dismissed = false
    }

    static func isConfirmedStop(_ state: Playback) -> Bool {
        state.track.isEmpty && !state.reconnecting && !state.loading
    }
}

enum WatchActivityAdmission {
    static func mayStart(foreground: Bool, fromLiveActivityIntent: Bool, enabled: Bool) -> Bool {
        enabled && (foreground || fromLiveActivityIntent)
    }
}

extension Playback {
    func watchSnapshot(coverURL: String, savedToken: String?, savedURL: String, savedCover: Data?,
                       savedPhoneCoverID: String? = nil) -> WatchSnapshot? {
        var state = self
        // Old and in-flight artwork must never delay or visually overwrite a
        // new song, even when the same station stays selected.
        let matches = !coverURL.isEmpty && savedToken == trackToken && savedURL == coverURL
        state.artwork = matches ? savedCover : nil
        state.phoneCoverID = matches ? savedPhoneCoverID : nil
        return WatchSnapshot(state)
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
    // Optional so that an activity created by the previous build still decodes.
    let disliked: Bool?
    let snooze: Bool?
    let reconnecting: Bool?
    var cover: Data?
    var phoneCoverID: String?
    var albumColors: [AlbumSwatch]?

    var transport: [RadioTransportControl] {
        RadioTransportControl.strip(paused: !playing, reconnecting: reconnecting == true,
                                    down: disliked, snooze: snooze == true, skip: skip, up: liked)
    }

    init?(_ state: Playback) {
        guard state.watchPlayer == true, state.connected, !state.track.isEmpty,
              let session = state.session, !session.isEmpty else { return nil }
        title = boundedSongLabel(state.title.isEmpty ? state.station : state.title)
        subtitle = state.reconnecting ? "Reconnecting…" : state.starting == true ? "Starting…"
            : boundedSongLabel(state.artist.isEmpty ? state.station : state.artist)
        token = state.trackToken
        playing = state.canPause
        skip = state.canSkip
        liked = state.canRate ? state.loved : nil
        disliked = state.canRate ? state.thumbedDown : nil
        snooze = state.canSnooze
        reconnecting = state.reconnecting
        cover = state.artwork
        phoneCoverID = state.phoneCoverID
        albumColors = state.albumColors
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
