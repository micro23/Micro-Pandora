import SwiftUI
import WidgetKit

struct PlayerEntry: TimelineEntry {
    var date = Date()
    let state: Playback
}

struct PlayerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlayerEntry {
        var sample = Playback()
        sample.connected = true
        sample.track = "preview"
        sample.title = "After the Rain"
        sample.artist = "Violet Skies"
        sample.station = "Glasshouse Radio"
        sample.stationPath = "ST:1"
        sample.playing = true
        sample.canSnooze = true
        sample.canPin = true
        sample.pinned = true
        sample.duration = 224
        sample.elapsed = 73
        sample.captured = Date()
        sample.canSkip = true
        sample.canRate = true
        sample.stations = ["Glasshouse Radio", "Blue Hour", "Night Drive", "Drift"].enumerated().map {
            .init(path: "ST:\($0.offset + 1)", name: $0.element, pinned: $0.offset < 2)
        }
        sample.lastStation = sample.stations.first
        sample.recentStations = [sample.stations[0], sample.stations[3], sample.stations[1]]
        sample = sample.page(startingAt: nil)
        return PlayerEntry(state: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlayerEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : PlayerEntry(state: Playback.load().widgetSnapshot(at: Date())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlayerEntry>) -> Void) {
        let now = Date()
        let state = Playback.load().widgetSnapshot(at: now)
        var entries = [PlayerEntry(date: now, state: state)]
        if let expiry = state.widgetExpiry {
            // Use one future entry if the host stops publishing. When iOS
            // reloads, read the latest song instead of polling on a timer.
            entries.append(PlayerEntry(date: expiry, state: state.widgetSnapshot(at: expiry)))
            completion(Timeline(entries: entries, policy: .after(expiry)))
        } else {
            completion(Timeline(entries: entries, policy: .never))
        }
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

private struct WidgetPalette {
    let base: Color
    let ink: Color
    let accent: Color

    init(_ theme: Playback.Theme?, hasBackground: Bool, fullColor: Bool, dark: Bool) {
        // CarPlay and StandBy may remove the card. Use system contrast there.
        base = hasBackground ? Color(rgb: theme?.background ?? 0x1a1b26) : (dark ? .black : .white)
        ink = hasBackground ? Color(rgb: theme?.foreground ?? 0xc0caf5) : .primary
        // CarPlay removes the background but preserves full color. Mix in
        // the system foreground to keep the accent legible over either style.
        let tint = Color(rgb: theme?.accent ?? 0x7aa2f7)
        accent = hasBackground ? tint : fullColor ? tint.mix(with: dark ? .white : .black, by: 0.46) : .primary
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [accent.opacity(0.23), .clear, accent.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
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

    @Environment(\.widgetFamily) private var family
    var drive = false

    private var transport: some View {
        let pause = state.pausable
        return control(state.reconnecting ? "Cancel automatic resume" : pause ? "Pause" : "Play",
                       pause ? "pause.fill" : "play.fill", pause ? "pause" : "resume",
                       enabled: true, primary: true)
    }

    private var pin: some View {
        let pinned = state.pinned == true
        return control(pinned ? "Unpin station" : "Pin station", pinned ? "pin.fill" : "pin",
                       pinned ? "unpin" : "pin", enabled: state.canPin == true, selected: pinned)
    }

    private var next: some View {
        control("Next song", "forward.end.fill", "next", enabled: state.canSkip)
    }

    private var snooze: some View {
        control("Tired of this song", "moon.zzz.fill", "snooze", enabled: state.canSnooze == true)
    }

    @ViewBuilder private var ratings: some View {
        control(state.thumbedDown ? "Undo thumbs down" : "Thumbs down",
                state.thumbedDown ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                state.thumbedDown ? "unban" : "ban", enabled: state.canRate, selected: state.thumbedDown)
        control(state.loved ? "Undo thumbs up" : "Thumbs up",
                state.loved ? "hand.thumbsup.fill" : "hand.thumbsup",
                state.loved ? "unlove" : "love", enabled: state.canRate, selected: state.loved)
    }

    private func artwork(side: CGFloat) -> some View {
        cover.frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: side * 0.18).strokeBorder(palette.ink.opacity(0.2)))
            .accessibilityHidden(true)
    }

    private var song: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(state.title.isEmpty ? state.station : state.title)
                .font(.headline.bold())
            Text(state.reconnecting ? "Waiting for service…" : state.artist.isEmpty ? state.station : state.artist)
                .font(.subheadline).foregroundStyle(palette.ink.opacity(0.86))
        }
        .lineLimit(1).minimumScaleFactor(0.78)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var progress: some View {
        if let duration = state.duration, duration > 0 {
            #if os(iOS)
            Group {
                if let interval = state.progressInterval {
                    ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                } else {
                    ProgressView(value: min(duration, max(0, state.elapsed ?? 0)), total: duration)
                }
            }
            .progressViewStyle(.linear)
            .tint(palette.accent)
            .frame(height: 4)
            .accessibilityLabel("Song progress")
            #else
            GeometryReader { bounds in
                Capsule().fill(palette.ink.opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule().fill(palette.accent)
                            .frame(width: bounds.size.width * min(1, max(0, state.elapsed ?? 0) / duration))
                    }
            }.frame(height: 4)
            #endif
        }
    }

    private var compactPlayer: some View {
        GeometryReader { bounds in
            let height = bounds.size.height
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    artwork(side: height * 0.32)
                    if drive { pin; snooze } else { ratings }
                }
                .frame(height: height * 0.32)
                song.frame(maxHeight: .infinity)
                HStack(spacing: 6) { transport; next }
                    .frame(height: height * 0.29)
            }
        }
        .padding(10)
    }

    private var widePlayer: some View {
        GeometryReader { bounds in
            let height = bounds.size.height
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    artwork(side: min(height * 0.54, bounds.size.width * 0.3))
                    VStack(alignment: .leading, spacing: 4) {
                        Label(state.station, systemImage: state.playing ? "waveform" : "radio")
                            .font(.caption.weight(.semibold)).foregroundStyle(palette.accent)
                            .lineLimit(1).widgetAccentable()
                        song
                        if family == .systemLarge, let album = state.album, !album.isEmpty {
                            Text(album).font(.caption).lineLimit(1).foregroundStyle(palette.ink.opacity(0.8))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                progress
                HStack(spacing: 5) { ratings; transport; next; snooze; pin }
                    .frame(height: min(48, height * 0.31))
            }
        }
        .padding(12)
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Micro-Pandora", systemImage: "waveform")
                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(palette.accent).widgetAccentable()
            if let station = state.resumeStation, state.connected {
                Text(station.name).font(.headline).lineLimit(2)
                    .frame(maxHeight: .infinity, alignment: .leading)
                Button(intent: PlayerIntent("station", station.path)) {
                    Label(state.lastStation == nil ? "Play" : "Resume", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        .background(palette.accent, in: Capsule()).foregroundStyle(palette.base)
                }.buttonStyle(.plain).accessibilityLabel("Play " + station.name)
            } else {
                Text(state.emptyMessage).font(.subheadline)
            }
        }.padding(12)
    }

    var body: some View {
        #if os(iOS)
        if family == .accessoryRectangular {
            HStack(spacing: 4) {
                if !state.track.isEmpty {
                    song
                    transport.frame(width: 44, height: 44)
                } else if let station = state.resumeStation {
                    Button(intent: PlayerIntent("station", station.path)) {
                        Label(station.name, systemImage: "play.fill").font(.headline).lineLimit(2)
                    }.buttonStyle(.plain)
                } else { Text(state.emptyMessage).font(.headline).lineLimit(2) }
            }
        } else { dashboard }
        #else
        dashboard
        #endif
    }

    @ViewBuilder private var dashboard: some View {
        if state.track.isEmpty {
            if drive { start } else { StationsView(palette: palette, state: state) }
        } else if family == .systemLarge {
            VStack(spacing: 0) {
                widePlayer
                Divider().padding(.horizontal, 14)
                StationsView(palette: palette, state: state).frame(height: 156)
            }
        } else if family == .systemMedium {
            widePlayer
        } else {
            compactPlayer
        }
    }
}

private extension Playback {
    var emptyMessage: String {
        loading ? "Loading stations…" : connected ? "Add a station on iPhone" : "Open Micro-Pandora on iPhone to sign in"
    }
}

private struct StationsView: View {
    let palette: WidgetPalette
    let state: Playback
    var recent = false

    private func page(_ path: String, next: Bool) -> some View {
        Button(intent: PlayerIntent("page", path)) {
            Image(systemName: next ? "chevron.right" : "chevron.left")
                .font(.subheadline.bold()).frame(width: 34, height: 30)
                .background(palette.ink.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(next ? "Next stations" : "Previous stations")
    }

    var body: some View {
        let rows = recent ? state.recents : state.stations
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                if !recent, let previous = state.previousPage { page(previous, next: false) }
                if recent {
                    Label("Recent", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.bold()).widgetAccentable().padding(.leading, 4)
                } else if let total = state.stationCount, total > 3 {
                    let start = (state.offset ?? 0) + 1
                    Text("\(start)–\(min(start + 2, total)) / \(total)")
                        .font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.68)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Stations \(start) through \(min(start + 2, total)) of \(total)")
                } else {
                    Label("Stations", systemImage: "music.note.list")
                        .font(.subheadline.bold()).widgetAccentable().padding(.leading, 4)
                }
                if !recent, let next = state.nextPage { page(next, next: true) }
            }
            .foregroundStyle(palette.accent)
            if rows.isEmpty {
                Text(recent && state.connected && !state.loading ? "Play a station to see it here" : state.emptyMessage)
                    .font(.subheadline).frame(maxHeight: .infinity)
            } else {
                ForEach(rows.prefix(3)) { station in
                    let active = station.path == state.stationPath && state.playing
                    Button(intent: PlayerIntent("station", station.path)) {
                        HStack(spacing: 6) {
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
                    .accessibilityLabel((active ? "Playing " : "Play ") + station.name)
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
    let kind: String

    var body: some View {
        let fullColor = renderingMode == .fullColor
        let palette = WidgetPalette(state.theme, hasBackground: showsBackground && fullColor,
                                    fullColor: fullColor, dark: colorScheme == .dark)
        Group {
            if kind == Playback.stationsKind { StationsView(palette: palette, state: state) }
            else if kind == Playback.recentsKind { StationsView(palette: palette, state: state, recent: true) }
            else { PlayerView(palette: palette, state: state, drive: kind == Playback.driveKind) }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { palette.gradient.background(palette.base) }
    }
}

private struct PlayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.playerKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, kind: Playback.playerKind)
        }
        .configurationDisplayName("Player")
        .description("Play, pause, skip and rate songs. Add a larger player for station pins and snooze.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
        .contentMarginsDisabled()
    }
}

private struct StationsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.stationsKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, kind: Playback.stationsKind)
        }
        .configurationDisplayName("Stations")
        .description("Page through all your stations and play one with a tap.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct RecentsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.recentsKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, kind: Playback.recentsKind)
        }
        .configurationDisplayName("Recents")
        .description("Return to one of the last three stations you listened to.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct DriveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.driveKind, provider: PlayerProvider()) { entry in
            WidgetCard(state: entry.state, kind: Playback.driveKind)
        }
        .configurationDisplayName("Drive")
        .description("Resume your last station, pin it, snooze a song or skip ahead.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#if os(iOS)
private struct ListenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MicroPandora.Listen") {
            ControlWidgetButton(action: RadioIntent(.listen)) {
                Label("Play radio", systemImage: "radio.fill")
            }
        }
        .displayName("Play radio")
        .description("Resume Micro-Pandora or play your most recent station.")
    }
}

private struct SkipControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MicroPandora.Skip") {
            ControlWidgetButton(action: RadioIntent(.next)) {
                Label("Next song", systemImage: "forward.end.fill")
            }
        }
        .displayName("Next song")
        .description("Skip the current song when Pandora allows it.")
    }
}
#endif

@main
struct MicroPandoraWidgets: WidgetBundle {
    var body: some Widget {
        PlayerWidget()
        StationsWidget()
        DriveWidget()
        RecentsWidget()
        #if os(iOS)
        LiveStationWidget()
        ListenControl()
        SkipControl()
        #endif
    }
}
