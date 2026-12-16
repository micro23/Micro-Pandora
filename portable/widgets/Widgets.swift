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
            Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(palette.accent)
        }
    }

    private func control(_ name: String, _ icon: String, _ action: String, enabled: Bool,
                         selected: Bool = false, primary: Bool = false) -> some View {
        Button(intent: PlayerIntent(action, state.trackToken)) {
            Image(systemName: icon)
                .font(.system(size: primary ? 19 : 17, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(primary ? palette.base : selected ? palette.accent : palette.ink)
                .widgetAccentable(selected)
                .background(primary ? palette.accent : palette.ink.opacity(selected ? 0.24 : 0.13), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(name)
    }

    var body: some View {
        if state.track.isEmpty {
            StationsView(palette: palette, state: state)
        } else {
            GeometryReader { bounds in
                let height = bounds.size.height
                let pause = state.playing || state.reconnecting
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        cover.frame(width: height * 0.34, height: height * 0.34)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .accessibilityHidden(true)
                        control(state.thumbedDown ? "Undo thumbs down" : "Thumbs down",
                                state.thumbedDown ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                                state.thumbedDown ? "unban" : "ban", enabled: state.canRate,
                                selected: state.thumbedDown)
                        control(state.loved ? "Undo thumbs up" : "Thumbs up",
                                state.loved ? "hand.thumbsup.fill" : "hand.thumbsup",
                                state.loved ? "unlove" : "love", enabled: state.canRate, selected: state.loved)
                    }
                    .frame(height: height * 0.34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.title.isEmpty ? state.station : state.title)
                            .font(.headline).fontWeight(.bold)
                        Text(state.reconnecting ? "Waiting for service…" : state.artist.isEmpty ? state.station : state.artist)
                            .font(.subheadline).foregroundStyle(palette.ink.opacity(0.82))
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxHeight: .infinity)
                    HStack(spacing: 6) {
                        control(pause ? "Pause" : "Play", pause ? "pause.fill" : "play.fill",
                                pause ? "pause" : "resume", enabled: true, primary: true)
                        control("Next song", "forward.end.fill", "next", enabled: state.canSkip)
                    }
                    .frame(height: height * 0.30)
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
        .supportedFamilies([.systemSmall])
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

@main
struct MicroPandoraWidgets: WidgetBundle {
    var body: some Widget {
        PlayerWidget()
        StationsWidget()
    }
}
