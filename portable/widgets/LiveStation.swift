import Foundation

// ActivityKit has a separate, small payload budget. No URLs, library, account
// information or image bytes belong in the Dashboard presentation.
struct StationCard: Codable, Hashable, Sendable {
    struct Progress: Codable, Hashable, Sendable {
        let duration: TimeInterval
        let started: Date?
        let fraction: Double?

        init?(_ state: Playback) {
            guard let length = state.duration, length.isFinite, length > 0 else { return nil }
            duration = length
            if let start = state.progressInterval?.lowerBound, !state.reconnecting {
                // Ignore clock jitter in new metadata for the same song.
                started = Date(timeIntervalSinceReferenceDate: start.timeIntervalSinceReferenceDate.rounded())
                fraction = nil
            } else {
                started = nil
                fraction = min(1, max(0, (state.elapsed ?? 0) / length))
            }
        }

        var interval: ClosedRange<Date>? {
            guard let started else { return nil }
            return started...started.addingTimeInterval(duration)
        }
    }

    let progress: Progress?
    let title: String
    let artist: String
    let station: String
    let theme: Playback.Theme?
    let albumColors: [AlbumSwatch]?
    let token: String
    let playing: Bool
    let reconnecting: Bool
    let canRate: Bool
    let loved: Bool
    let thumbedDown: Bool?
    let canSkip: Bool
    let canSnooze: Bool
    let pinned: Bool
    let canPin: Bool

    init?(_ state: Playback) {
        guard state.liveStation == true, state.watchPlayer != true, state.connected, !state.track.isEmpty else { return nil }
        let compact = state.page(startingAt: nil).compact()
        progress = Progress(state)
        title = compact.title
        artist = compact.artist
        station = compact.station
        theme = state.theme
        albumColors = state.albumColors
        token = state.trackToken
        playing = state.canPause
        reconnecting = state.reconnecting
        canRate = state.canRate
        loved = state.loved
        thumbedDown = state.thumbedDown
        canSkip = state.canSkip
        canSnooze = state.canSnooze == true
        pinned = state.pinned == true
        canPin = state.canPin == true
    }

    var transport: [RadioTransportControl] {
        RadioTransportControl.strip(paused: !playing && !reconnecting, reconnecting: reconnecting,
                                    down: canRate ? thumbedDown ?? false : nil,
                                    snooze: canSnooze, skip: canSkip, up: canRate ? loved : nil)
    }

    var statusIcon: String {
        reconnecting ? "antenna.radiowaves.left.and.right.slash" : playing ? "waveform" : "pause.fill"
    }
}

#if os(iOS)
import ActivityKit

struct StationAttributes: ActivityAttributes {
    typealias ContentState = StationCard
}

#if !WIDGET_EXTENSION
import UIKit
import os

@MainActor
enum StationActivityController {
    private typealias Session = Activity<StationAttributes>
    private static var activeID: String?
    private static var pending: Playback?
    private static var updates: Task<Void, Never>?

    // Coalesce rapid station, cover and pin changes. Only one task may
    // transition the activity at a time, including when ending on sign-out.
    static func publish(_ state: Playback) {
        pending = state
        guard updates == nil else { return }
        updates = Task {
            defer { updates = nil }
            while let latest = pending {
                pending = nil
                activeID = await update(latest, activeID: activeID, foreground: UIApplication.shared.applicationState == .active)
            }
        }
    }

    // Stay inside the LiveActivityIntent's perform call until the request
    // completes. Read the host again after pending stop or sign-out events.
    static func startFromIntent(_ latest: () -> Playback?) async {
        while let updates { await updates.value }
        guard !Task.isCancelled, activeID == nil, Session.activities.isEmpty,
              let state = latest(), state.playing, !state.loading,
              let card = StationCard(state) else { return }
        activeID = request(content(for: card, state: state))
    }

    private nonisolated static func content(for card: StationCard, state: Playback) -> ActivityContent<StationCard> {
        let expiry = Date().addingTimeInterval(max(300, (state.duration ?? 0) - (state.elapsed ?? 0) + 120))
        return ActivityContent(state: card, staleDate: expiry)
    }

    private nonisolated static func update(_ state: Playback, activeID: String?, foreground: Bool) async -> String? {
        if state.loading && state.liveStation == true && state.watchPlayer != true { return activeID }
        guard let card = StationCard(state) else {
            for activity in Session.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return nil
        }

        let content = content(for: card, state: state)
        // Resolve ActivityKit's non-Sendable handle per operation. If the user
        // dismissed the card, don't recreate it until playback is stopped.
        if let active = Session.activities.first(where: { activeID == nil || $0.id == activeID }) {
            guard active.activityState == .active || active.activityState == .stale else { return active.id }
            if active.content.state != card || active.activityState == .stale {
                await active.update(content)
            }
            return active.id
        }
        guard activeID == nil, state.playing, foreground else { return activeID }
        return request(content)
    }

    private nonisolated static func request(_ content: ActivityContent<StationCard>) -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        do {
            return try Session.request(attributes: StationAttributes(), content: content).id
        } catch {
            Logger(subsystem: "io.github.micro23.micro-pandora", category: "activity")
                .error("Unable to start station activity: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
}
#else
import SwiftUI
import WidgetKit

private struct StationActions: View {
    let card: StationCard
    let tint: Color
    private func action(_ control: RadioTransportControl) -> some View {
        let index = card.transport.firstIndex(where: { $0.id == control.id }) ?? 0
        let color = AlbumPalette(card.albumColors).map { Color(rgb: $0.accents[index]) } ?? tint
        return Button(intent: PlayerIntent(control.command, card.token)) {
            Image(systemName: control.icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(control.primary ? color : color.opacity(control.selected ? 0.28 : 0.15), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(control.primary ? Color.black : color)
        .accessibilityLabel(control.title)
        .disabled(!control.enabled).opacity(control.enabled ? 1 : 0.35)
    }

    var body: some View {
        HStack(spacing: 7) {
            ForEach(card.transport) { action($0) }
        }
    }
}

private struct LiveStationView: View {
    @Environment(\.activityFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let card: StationCard
    let stale: Bool
    var body: some View {
        let small = family == .small
        let palette = WidgetPalette(card.theme, swatches: card.albumColors,
                                    hasBackground: !small, fullColor: true, dark: colorScheme == .dark)
        let tint = palette.accent
        let highlight = tint
        let ink = palette.ink
        VStack(alignment: .center, spacing: small ? 4 : 8) {
            HStack(spacing: 6) {
                Image(systemName: stale ? "clock" : card.statusIcon)
                    .foregroundStyle(highlight)
                Text(card.station.isEmpty ? "Micro-Pandora" : card.station)
                    .lineLimit(1).minimumScaleFactor(0.75)
                if !small && !stale && card.canPin {
                    Button(intent: PlayerIntent(card.pinned ? "unpin" : "pin", card.token)) {
                        Image(systemName: card.pinned ? "pin.fill" : "pin").frame(minWidth: 40, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(card.pinned ? "Unpin station" : "Pin station")
                } else if card.pinned {
                    Image(systemName: "pin.fill").font(.caption).foregroundStyle(highlight)
                }
            }
            .font(.subheadline.bold())
            .foregroundStyle(small ? Color.primary : tint)
            SongLabels(title: stale ? "Open Micro-Pandora" : card.title,
                       artist: stale ? "" : card.reconnecting ? "Waiting for service…" : card.artist,
                       color: ink, compact: small)
            if !stale {
                if small, let progress = card.progress {
                    Group {
                        if let interval = progress.interval {
                            ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        } else {
                            ProgressView(value: progress.fraction ?? 0)
                        }
                    }
                    .progressViewStyle(.linear)
                    .frame(height: 4).padding(.top, 4)
                    .tint(highlight)
                    .accessibilityLabel("Song progress")
                }
                // CarPlay Live Activities are display-only. Buttons belong on
                // the phone and in the separate interactive CarPlay widgets.
                if !small { StationActions(card: card, tint: tint) }
            }
        }
        .foregroundStyle(small ? Color.primary : ink)
        .padding(small ? 8 : 14)
        .background {
            if !small, palette.album != nil { palette.gradient.background(palette.base) }
        }
        .activityBackgroundTint(small ? nil : palette.base)
        .activitySystemActionForegroundColor(small ? Color.primary : ink)
    }
}

struct LiveStationWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StationAttributes.self) { context in
            LiveStationView(card: context.state, stale: context.isStale)
        } dynamicIsland: { context in
            let card = context.state
            let tint = AlbumPalette(card.albumColors).map { Color(rgb: $0.accents[0]) }
                ?? Color(rgb: card.theme?.accent ?? 0x7aa2f7).mix(with: .white, by: 0.35)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: card.statusIcon).foregroundStyle(tint)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(card.station).font(.caption.bold()).foregroundStyle(tint)
                        SongLabels(title: card.title, artist: card.artist, color: .primary, compact: true)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale { StationActions(card: card, tint: tint) }
                }
            } compactLeading: {
                Image(systemName: card.statusIcon).foregroundStyle(tint)
            } compactTrailing: {
                Image(systemName: card.loved ? "hand.thumbsup.fill" : "radio.fill").foregroundStyle(tint)
            } minimal: {
                Image(systemName: card.statusIcon).foregroundStyle(tint)
            }
            .keylineTint(tint)
        }
        .supplementalActivityFamilies([.small])
    }
}
#endif
#endif
