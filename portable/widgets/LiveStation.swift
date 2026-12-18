import Foundation

// ActivityKit has a separate, small payload budget. No URLs, library, account
// information or image bytes belong in the Dashboard presentation.
struct StationCard: Codable, Hashable, Sendable {
    let title: String
    let artist: String
    let station: String
    let theme: Playback.Theme?
    let token: String
    let playing: Bool
    let reconnecting: Bool
    let canRate: Bool
    let loved: Bool
    let canSkip: Bool
    let canSnooze: Bool
    let pinned: Bool
    let canPin: Bool

    init?(_ state: Playback) {
        guard state.liveStation == true, state.connected, !state.track.isEmpty else { return nil }
        let compact = state.page(startingAt: nil).compact()
        title = compact.title
        artist = compact.artist
        station = compact.station
        theme = state.theme
        token = state.trackToken
        playing = state.playing
        reconnecting = state.reconnecting
        canRate = state.canRate
        loved = state.loved
        canSkip = state.canSkip
        canSnooze = state.canSnooze == true
        pinned = state.pinned == true
        canPin = state.canPin == true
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
    private static var updating = false

    // Coalesce rapid station, cover and pin changes. Only one task may
    // transition the activity at a time, including when ending on sign-out.
    static func publish(_ state: Playback) {
        pending = state
        guard !updating else { return }
        updating = true
        Task {
            defer { updating = false }
            while let latest = pending {
                pending = nil
                activeID = await update(latest, activeID: activeID, foreground: UIApplication.shared.applicationState == .active)
            }
        }
    }

    private nonisolated static func update(_ state: Playback, activeID: String?, foreground: Bool) async -> String? {
        if state.loading && state.liveStation == true { return activeID }
        guard let card = StationCard(state) else {
            for activity in Session.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return nil
        }

        let expiry = Date().addingTimeInterval(max(300, (state.duration ?? 0) - (state.elapsed ?? 0) + 120))
        let content = ActivityContent(state: card, staleDate: expiry)
        // Resolve ActivityKit's non-Sendable handle per operation. If the user
        // dismissed the card, don't recreate it until playback is stopped.
        if let active = Session.activities.first(where: { activeID == nil || $0.id == activeID }) {
            guard active.activityState == .active || active.activityState == .stale else { return active.id }
            if active.content.state != card || active.activityState == .stale {
                await active.update(content)
            }
            return active.id
        }
        guard activeID == nil, state.playing, foreground,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return activeID }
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
    private func action(_ name: String, _ icon: String, _ command: String, _ enabled: Bool) -> some View {
        Button(intent: PlayerIntent(command, card.token)) {
            Image(systemName: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(tint.opacity(0.15), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
        .accessibilityLabel(name)
        .disabled(!enabled).opacity(enabled ? 1 : 0.35)
    }

    var body: some View {
        let pause = card.playing || card.reconnecting
        HStack(spacing: 7) {
            action(card.loved ? "Undo thumbs up" : "Thumbs up", card.loved ? "hand.thumbsup.fill" : "hand.thumbsup",
                   card.loved ? "unlove" : "love", card.canRate)
            action("Tired of this song", "moon.zzz.fill", "snooze", card.canSnooze)
            action(pause ? "Pause" : "Play", pause ? "pause.fill" : "play.fill", pause ? "pause" : "resume", true)
            action("Next song", "forward.end.fill", "next", card.canSkip)
            action(card.pinned ? "Unpin station" : "Pin station", card.pinned ? "pin.fill" : "pin",
                   card.pinned ? "unpin" : "pin", card.canPin)
        }
    }
}

private struct LiveStationView: View {
    @Environment(\.activityFamily) private var family
    let card: StationCard
    let stale: Bool
    var body: some View {
        let small = family == .small
        let tint = Color(rgb: card.theme?.accent ?? 0x7aa2f7)
        let background = Color(rgb: card.theme?.background ?? 0x1a1b26)
        let ink = Color(rgb: card.theme?.foreground ?? 0xc0caf5)
        VStack(alignment: .leading, spacing: small ? 4 : 8) {
            HStack(spacing: 6) {
                Image(systemName: stale ? "clock" : card.statusIcon)
                Text(card.station.isEmpty ? "Micro-Pandora" : card.station)
                    .lineLimit(1).minimumScaleFactor(0.75)
                if card.pinned { Image(systemName: "pin.fill").font(.caption) }
            }
            .font(.subheadline.bold())
            .foregroundStyle(small ? Color.primary : tint)
            Text(stale ? "Open Micro-Pandora" : card.title)
                .font(.headline.bold()).lineLimit(small ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !stale {
                Text(card.reconnecting ? "Waiting for service…" : card.artist)
                    .font(.subheadline).lineLimit(1).opacity(0.86)
                // CarPlay Live Activities are display-only. Buttons belong on
                // the phone and in the separate interactive CarPlay widgets.
                if !small { StationActions(card: card, tint: tint) }
            }
        }
        .foregroundStyle(small ? Color.primary : ink)
        .padding(small ? 8 : 14)
        .activityBackgroundTint(small ? nil : background)
        .activitySystemActionForegroundColor(small ? Color.primary : ink)
    }
}

struct LiveStationWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StationAttributes.self) { context in
            LiveStationView(card: context.state, stale: context.isStale)
        } dynamicIsland: { context in
            let card = context.state
            let tint = Color(rgb: card.theme?.accent ?? 0x7aa2f7).mix(with: .white, by: 0.35)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: card.statusIcon).foregroundStyle(tint)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(card.station).font(.caption.bold()).foregroundStyle(tint)
                        Text(card.title).font(.headline)
                        Text(card.artist).font(.subheadline).foregroundStyle(.secondary)
                    }.lineLimit(1)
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
