import SwiftUI
import WidgetKit

struct PlayerEntry: TimelineEntry {
    let date = Date()
    let state: Playback
}

struct PlayerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlayerEntry {
        var sample = Playback()
        sample.connected = true
        sample.track = "preview"
        sample.title = "Micro-Pandora"
        sample.artist = "Now Playing"
        sample.canSkip = true
        sample.canRate = true
        sample.stations = (1...3).map { .init(path: String($0), name: "Station \($0)", pinned: true) }
        return PlayerEntry(state: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlayerEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : PlayerEntry(state: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlayerEntry>) -> Void) {
        // The host requests a reload on song, playback, rating or library changes.
        completion(Timeline(entries: [PlayerEntry(state: .load())], policy: .never))
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

private struct WidgetPalette {
    let base: Color
    let ink: Color
    let accent: Color

    init(_ theme: Playback.Theme?, hasBackground: Bool, dark: Bool) {
        // CarPlay and StandBy may remove the card. Use system contrast there.
        base = hasBackground ? Color(rgb: theme?.background ?? 0x1a1b26) : (dark ? .black : .white)
        ink = hasBackground ? Color(rgb: theme?.foreground ?? 0xc0caf5) : .primary
        accent = hasBackground ? Color(rgb: theme?.accent ?? 0x7aa2f7) : .primary
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [accent.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct ControlFace: View {
    let icon: String
    let palette: WidgetPalette
    var selected = false
    var primary = false

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: primary ? 18 : 16, weight: .semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(primary ? palette.base : selected ? palette.accent : palette.ink)
            .widgetAccentable(selected)
            .background(primary ? palette.accent : selected ? palette.accent.opacity(0.22)
                        : palette.ink.opacity(0.12), in: Circle())
            .contentShape(Rectangle())
    }
}

// WidgetKit pre-renders both positions. The icon can change at touch time,
// before the player or rating request finishes and confirms the new state.
private struct PlaybackToggle: ToggleStyle {
    let palette: WidgetPalette
    let off: String
    let on: String
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        ControlFace(icon: configuration.isOn ? on : off, palette: palette,
                    selected: configuration.isOn && !primary, primary: primary)
    }
}

private struct PlayerView: View {
    let palette: WidgetPalette
    let state: Playback

    @ViewBuilder private var cover: some View {
        #if os(iOS)
        if let data = state.artwork, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
        } else { fallback }
        #else
        if let data = state.artwork, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
        } else { fallback }
        #endif
    }

    private var fallback: some View {
        ZStack {
            palette.gradient.background(palette.base)
            Circle().fill(palette.ink.opacity(0.16)).padding(5)
            Circle().stroke(palette.ink.opacity(0.18), lineWidth: 1).padding(10)
            Image(systemName: "waveform").font(.title3.bold()).foregroundStyle(palette.accent)
        }
    }

    private func sleeve(_ side: CGFloat) -> some View {
        cover.frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: side * 0.15, style: .continuous)
                .strokeBorder(palette.ink.opacity(0.14)))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var transport: some View {
        let name = state.canPause ? "Pause" : "Play"
        Toggle(isOn: state.canPause, intent: PlayerIntent(state.canPause ? "pause" : "resume", state.trackToken)) {
            Text(name)
        }
        .toggleStyle(PlaybackToggle(palette: palette, off: "play.fill", on: "pause.fill", primary: true))
        .accessibilityLabel(name)

        Button(intent: PlayerIntent("next", state.trackToken)) {
            ControlFace(icon: "forward.end.fill", palette: palette)
        }
        .buttonStyle(.plain)
        .disabled(!state.canSkip)
        .opacity(state.canSkip ? 1 : 0.36)
        .accessibilityLabel("Next song")
    }

    private func rating(_ name: String, icon: String, action: String, selected: Bool) -> some View {
        Toggle(isOn: selected, intent: PlayerIntent(selected ? "un" + action : action, state.trackToken)) {
            Text(name)
        }
        .toggleStyle(PlaybackToggle(palette: palette, off: icon, on: icon + ".fill"))
        .disabled(!state.canRate)
        .opacity(state.canRate ? 1 : 0.36)
        .accessibilityLabel(selected ? "Undo " + name : name)
    }

    @ViewBuilder private var ratings: some View {
        rating("Thumbs down", icon: "hand.thumbsdown", action: "ban", selected: state.thumbedDown)
        rating("Thumbs up", icon: "hand.thumbsup", action: "love", selected: state.loved)
    }

    private func details(wide: Bool, spacious: Bool) -> some View {
        let title = state.title.isEmpty ? state.station : state.title
        let byline = state.artist.isEmpty ? state.station : state.artist
        return VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(wide || spacious ? .title3 : .headline, design: .rounded, weight: .bold))
                .lineLimit(spacious ? 2 : 1).layoutPriority(1)
            if state.reconnecting || !byline.isEmpty && byline != title {
                HStack(spacing: 5) {
                    if state.playing {
                        Image(systemName: "waveform").font(.caption.bold())
                            .foregroundStyle(palette.accent).accessibilityHidden(true)
                    }
                    Text(state.reconnecting ? "Waiting for service…" : byline)
                        .font(.subheadline.weight(.medium)).foregroundStyle(palette.ink.opacity(0.8))
                        .lineLimit(1)
                }
            }
        }
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .invalidatableContent()
    }

    var body: some View {
        if state.track.isEmpty {
            StationsView(palette: palette, state: state)
        } else {
            GeometryReader { bounds in
                let size = bounds.size
                if size.width > size.height * 1.6 {
                    HStack(spacing: 13) {
                        sleeve(size.height)
                        VStack(alignment: .leading, spacing: 6) {
                            if !state.station.isEmpty && state.station != state.artist && size.height > 127 {
                                Text(state.station).font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.accent).lineLimit(1)
                            }
                            details(wide: true, spacious: false)
                            Spacer(minLength: 0)
                            HStack(spacing: 5) {
                                transport
                                ratings
                            }
                                .frame(height: min(size.height * 0.34, 48))
                        }
                    }
                } else {
                    let side = max(1, min(size.width * 0.46, size.height - 48))
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            sleeve(side)
                            VStack(spacing: 3) {
                                HStack(spacing: 3) { transport }
                                HStack(spacing: 3) { ratings }
                            }
                        }
                        .frame(height: min(size.height - 44, size.width - side - 6))
                        details(wide: false, spacious: size.height - side > 80)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                }
            }
            .padding(10)
        }
    }
}

private struct StationsView: View {
    let palette: WidgetPalette
    let state: Playback

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Stations", systemImage: "music.note.list")
                .font(.subheadline.bold()).foregroundStyle(palette.accent).widgetAccentable().padding(.leading, 4)
            if state.stations.isEmpty {
                Text(state.loading ? "Loading stations…" : state.connected
                     ? "Add a station on iPhone" : "Open Micro-Pandora on iPhone to sign in")
                    .font(.subheadline).frame(maxHeight: .infinity)
            } else {
                ForEach(state.stations.prefix(3)) { station in
                    let active = station.path == state.stationPath && state.playing
                    Button(intent: PlayerIntent("station", station.path)) {
                        HStack(spacing: 5) {
                            Image(systemName: active ? "waveform" : station.pinned ? "pin.fill" : "play.fill")
                                .font(.caption.bold()).foregroundStyle(active ? palette.base : palette.accent)
                            Text(station.name).font(.subheadline.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .foregroundStyle(active ? palette.base : palette.ink)
                        .background(active ? palette.accent : palette.ink.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play " + station.name)
                    .invalidatableContent()
                }
            }
        }
        .padding(10)
    }
}

private struct WidgetCard: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let state: Playback
    let player: Bool

    var body: some View {
        let palette = WidgetPalette(state.theme, hasBackground: showsBackground && renderingMode == .fullColor,
                                    dark: colorScheme == .dark)
        Group {
            if player { PlayerView(palette: palette, state: state) }
            else { StationsView(palette: palette, state: state) }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { palette.gradient.background(palette.base) }
    }
}

private struct PlayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.playerKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, player: true)
        }
        .configurationDisplayName("Player")
        .description("Play, pause, skip and rate the current song.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct StationsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.stationsKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, player: false)
        }
        .configurationDisplayName("Stations")
        .description("Play your first three stations, pinned stations first.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#if os(iOS)
import ActivityKit

private struct WatchCover: View {
    let state: WatchSnapshot
    let side: CGFloat

    var body: some View {
        Group {
            if let data = state.cover, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(rgb: 0x225467), Color(rgb: 0x2c2662)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "waveform").foregroundStyle(.mint)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.23, style: .continuous))
        .privacySensitive()
        .accessibilityHidden(true)
    }
}

private struct WatchPlayerFace: View {
    let state: WatchSnapshot
    let compact: Bool
    let stale: Bool
    private var accent: Color { Color(rgb: 0x8ef0d8) }

    private var song: some View {
        HStack(spacing: compact ? 7 : 11) {
            WatchCover(state: state, side: compact ? 33 : 52)
            VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                Text(state.title)
                    .font(.system(size: compact ? 14 : 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(stale && state.playing ? "Open on iPhone" : state.subtitle)
                    .font(.system(size: compact ? 12 : 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .privacySensitive()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func control(_ action: String, _ symbol: String, _ label: String,
                         primary: Bool = false, lit: Bool = false) -> some View {
        Button(intent: PlayerIntent(action, state.token)) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 15 : 17, weight: .semibold))
                .foregroundStyle(primary ? Color.black : lit ? accent : Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(primary ? accent : Color.white.opacity(0.13), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private var controls: some View {
        HStack(spacing: compact ? 5 : 8) {
            if let liked = state.liked {
                control(liked ? "unlove" : "love", liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                        liked ? "Undo thumbs up" : "Thumbs up", lit: liked)
            }
            control(state.playing ? "pause" : "resume", state.playing ? "pause.fill" : "play.fill",
                    state.playing ? "Pause" : "Play", primary: true)
            if state.skip { control("next", "forward.end.fill", "Next song") }
        }
        .frame(height: compact ? 34 : 42)
    }

    var body: some View {
        VStack(spacing: compact ? 5 : 10) {
            song
            if !stale || !state.playing { controls }
        }
        .padding(.horizontal, compact ? 6 : 14)
        .padding(.vertical, compact ? 3 : 12)
        .frame(maxWidth: .infinity, maxHeight: compact ? .infinity : nil)
        .background(LinearGradient(colors: [Color(rgb: 0x153337), Color(rgb: 0x11121e)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

private struct LivePlayerCard: View {
    @Environment(\.activityFamily) private var family
    let context: ActivityViewContext<WatchPlayerAttributes>
    var body: some View {
        WatchPlayerFace(state: context.state, compact: family == .small, stale: context.isStale)
    }
}

private struct WatchPlayerWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WatchPlayerAttributes.self) { context in
            LivePlayerCard(context: context)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    WatchPlayerFace(state: context.state, compact: false, stale: context.isStale)
                }
            } compactLeading: {
                WatchCover(state: context.state, side: 22)
            } compactTrailing: {
                Image(systemName: context.state.playing ? "waveform" : "pause.fill").foregroundStyle(.mint)
            } minimal: {
                WatchCover(state: context.state, side: 21)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}
#endif

@main
struct MicroPandoraWidgets: WidgetBundle {
    var body: some Widget {
        PlayerWidget()
        StationsWidget()
        #if os(iOS)
        WatchPlayerWidget()
        #endif
    }
}
