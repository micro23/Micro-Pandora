import SwiftUI
import WidgetKit
import os

private let widgetLog = Logger(subsystem: "io.github.micro23.micro-pandora", category: "gallery")

// Try full, wrapped text at progressively smaller sizes before the final
// bounded fallback. Compact OS surfaces can be shorter than even a small two-
// line layout; accessibility always exposes the original song and artist.
struct SongLabels: View {
    let title: String
    let artist: String
    let color: Color
    var compact = false
    var rounded = false

    private func labels(scale: CGFloat, fallback: Bool = false) -> some View {
        let titleSize = (compact ? 14.0 : 17.0) * scale
        let artistSize = (compact ? 12.0 : 14.0) * scale
        return VStack(alignment: .center, spacing: scale < 0.8 ? 0 : compact ? 1 : 2) {
            Text(verbatim: title)
                .font(.system(size: titleSize, weight: .semibold, design: rounded ? .rounded : .default))
                .lineLimit(fallback ? 2 : nil)
            if !artist.isEmpty && artist != title {
                Text(verbatim: artist)
                    .font(.system(size: artistSize, weight: rounded ? .medium : .regular))
                    .foregroundStyle(color.opacity(0.8))
                    .lineLimit(fallback ? 1 : nil)
            }
        }
        .foregroundStyle(color)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: !fallback)
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            labels(scale: 1)
            labels(scale: 0.86)
            labels(scale: 0.71)
            labels(scale: 0.71, fallback: true)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [title, artist].filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}

struct PlayerEntry: TimelineEntry {
    var date = Date()
    let state: Playback
    var phoneArtwork: Data?
}

struct PlayerProvider: TimelineProvider {
    var loadsPhoneArtwork = false

    private func entry(for state: Playback, at date: Date, context: Context) -> PlayerEntry {
        #if os(iOS)
        let isHomeSize = [.systemSmall, .systemMedium, .systemLarge].contains(context.family)
        let image = loadsPhoneArtwork && isHomeSize && !state.track.isEmpty
            ? PhoneCoverCache.sharedImage(state.phoneCoverID) : nil
        return PlayerEntry(date: date, state: state, phoneArtwork: image)
        #else
        return PlayerEntry(date: date, state: state)
        #endif
    }

    func placeholder(in context: Context) -> PlayerEntry {
        var sample = Playback()
        sample.connected = true
        sample.track = "preview"
        sample.title = "After the Rain"
        sample.artist = "Violet Skies"
        sample.station = "Glasshouse Radio"
        sample.theme = .init(background: 0x141827, foreground: 0xe2e8ff, accent: 0x92b5ff)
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
        if context.isPreview { widgetLog.notice("Micro-Pandora widget gallery requested a preview") }
        let now = Date()
        completion(context.isPreview ? placeholder(in: context) : entry(for: Playback.load().widgetSnapshot(at: now), at: now, context: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlayerEntry>) -> Void) {
        widgetLog.debug("Micro-Pandora widget timeline requested")
        let now = Date()
        let state = Playback.load().widgetSnapshot(at: now)
        var entries = [entry(for: state, at: now, context: context)]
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

struct WidgetPalette {
    let base: Color
    let ink: Color
    let accent: Color
    let album: AlbumPalette?

    init(_ theme: Playback.Theme?, swatches: [AlbumSwatch]? = nil,
         hasBackground: Bool, fullColor: Bool, dark: Bool, overArtwork: Bool = false) {
        album = hasBackground && fullColor ? AlbumPalette(swatches) : nil
        // CarPlay and StandBy may remove the card. Use system contrast there.
        base = hasBackground ? Color(rgb: album?.surfaces.first ?? theme?.background ?? 0x1a1b26) : (dark ? .black : .white)
        ink = overArtwork ? .white : hasBackground ? Color(rgb: album?.ink ?? theme?.foreground ?? 0xc0caf5) : .primary
        // CarPlay removes the background but preserves full color. Mix in
        // the system foreground to keep the accent legible over either style.
        let tint = Color(rgb: album?.accents.first ?? theme?.accent ?? 0x7aa2f7)
        accent = hasBackground ? tint : fullColor ? tint.mix(with: dark ? .white : .black, by: 0.46) : .primary
    }

    var gradient: LinearGradient {
        if let album {
            let total = album.weights.reduce(0, +)
            var cursor = 0.0
            let stops = zip(album.surfaces, album.weights).map { rgb, weight in
                defer { cursor += weight }
                return Gradient.Stop(color: Color(rgb: rgb), location: (cursor + weight / 2) / total)
            }
            return LinearGradient(stops: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [accent.opacity(0.26), .clear, ink.opacity(0.08)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct ControlFace: View {
    let icon: String
    let palette: WidgetPalette
    var selected = false
    var primary = false
    var tint: Color? = nil

    var body: some View {
        let accent = tint ?? palette.accent
        Image(systemName: icon)
            .font(.system(size: primary ? 20 : 15, weight: .semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(primary ? palette.base : selected ? accent : palette.ink)
            .widgetAccentable(selected)
            .background(primary ? accent : selected ? accent.opacity(0.22)
                        : tint?.opacity(0.17) ?? palette.ink.opacity(0.12), in: Capsule())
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
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        ControlFace(icon: configuration.isOn ? on : off, palette: palette,
                    selected: configuration.isOn && !primary, primary: primary, tint: tint)
    }
}

private struct PlayerView: View {
    let palette: WidgetPalette
    let state: Playback
    var usesCoverBackdrop = false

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
            GeometryReader { box in
                let unit = min(box.size.width, box.size.height) / 10
                HStack(spacing: unit * 0.32) {
                    ForEach(0..<5) { index in
                        Capsule().fill(index < 3 ? palette.accent : palette.ink)
                            .frame(width: unit, height: unit * CGFloat([2.4, 4.8, 6.5, 4.8, 3][index]))
                            .opacity(index == 2 ? 1 : 0.84)
                    }
                }.frame(width: box.size.width, height: box.size.height)
            }
        }
    }

    private func control(_ name: String, _ icon: String, _ action: String, path: String? = nil, enabled: Bool,
                         selected: Bool = false, primary: Bool = false, tint: Color? = nil) -> some View {
        let intent = PlayerIntent(action, path ?? state.trackToken)
        let offIcon: String? = switch action {
        case "pause", "resume": "play.fill"
        case "love", "unlove": "hand.thumbsup"
        case "ban", "unban": "hand.thumbsdown"
        case "pin", "unpin": "pin"
        default: nil
        }
        return Group {
            if let offIcon {
                Toggle(isOn: action == "pause" || selected, intent: intent) { Text(name) }
                    .toggleStyle(PlaybackToggle(palette: palette, off: offIcon,
                                                on: primary ? "pause.fill" : offIcon + ".fill", primary: primary, tint: tint))
            } else {
                Button(intent: intent) {
                    ControlFace(icon: icon, palette: palette, selected: selected, primary: primary, tint: tint)
                }.buttonStyle(.plain)
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(name)
    }

    @Environment(\.widgetFamily) private var family
    var drive = false
    var dial = false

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

    private var transportStrip: some View {
        let buttons = RadioTransportControl.strip(
            paused: !state.pausable, reconnecting: state.reconnecting,
            down: state.canRate ? state.thumbedDown : nil, snooze: state.canSnooze == true,
            skip: state.canSkip, up: state.canRate ? state.loved : nil, canToggle: !state.loading
        )
        return HStack(spacing: 4) {
            ForEach(buttons.indices, id: \.self) { index in
                let button = buttons[index]
                control(button.title, button.icon, button.command, enabled: button.enabled,
                        selected: button.selected, primary: button.primary,
                        tint: palette.album.map { Color(rgb: $0.accents[index]) })
                    .frame(minWidth: button.primary ? 34 : 18)
                    .layoutPriority(button.primary ? 1 : 0)
            }
        }
    }

    private func artwork(side: CGFloat) -> some View {
        cover.frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: side * 0.18).strokeBorder(palette.accent.opacity(0.52)))
            .accessibilityHidden(true)
    }

    private var song: some View {
        #if os(iOS)
        SongLabels(title: state.title.isEmpty ? state.station : state.title,
                   artist: state.reconnecting ? "Waiting for service…" : state.artist.isEmpty ? state.station : state.artist,
                   color: palette.ink, compact: family == .systemSmall)
        #else
        SongLabels(title: state.title.isEmpty ? state.station : state.title,
                   artist: state.reconnecting ? "Waiting for service…" : state.artist.isEmpty ? state.station : state.artist,
                   color: palette.ink, compact: family == .systemSmall)
        #endif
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
        #if os(iOS)
                if !usesCoverBackdrop {
                    artwork(side: height * 0.32)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .trailing) {
                            if drive { pin.frame(width: 34, height: 32) }
                        }
                } else if drive {
                    HStack { Spacer(); pin.frame(width: 34, height: 26) }
                }
        #else
                HStack(spacing: 5) {
                    artwork(side: height * 0.32)
                    Spacer(minLength: 0)
                    if drive { pin.frame(maxWidth: 40) }
                }
                .frame(height: height * 0.32)
        #endif
                song.frame(maxHeight: .infinity)
                progress
                transportStrip.frame(height: height * 0.29)
            }
        }
        .padding(10)
    }

    private func adjacent(_ path: String?, previous: Bool) -> some View {
        control(previous ? "Previous station" : "Next station",
                previous ? "chevron.left" : "chevron.right",
                "station", path: path, enabled: path != nil && !state.loading)
    }

    // The controls stay in the foreground when CarPlay removes the backdrop.
    // Leave taps outside the controls for the system to open the CarPlay app.
    @ViewBuilder private var stationDial: some View {
        let idle = state.track.isEmpty
        let station = idle ? state.resumeStation?.name ?? "" : state.station
        let pinned = idle ? state.resumeStation?.pinned == true : state.pinned == true
        if !state.connected || (idle && state.resumeStation == nil) {
            start
        } else {
            GeometryReader { bounds in
                let h = bounds.size.height
                let side = min(bounds.size.width * 0.39, h * (idle ? 0.39 : 0.29))
                VStack(alignment: .leading, spacing: 4) {
                    if idle {
                        Label("Station Dial", systemImage: "radio.fill")
                            .font(.subheadline.bold()).foregroundStyle(palette.accent)
                            .lineLimit(1).minimumScaleFactor(0.76).widgetAccentable()
                    }
                    #if os(iOS)
                    if usesCoverBackdrop {
                        Label(station.isEmpty ? "Micro-Pandora" : station, systemImage: pinned ? "pin.fill" : "radio")
                            .font(.caption2.bold()).foregroundStyle(palette.ink)
                            .lineLimit(1).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity)
                            .accessibilityValue(pinned ? "Pinned" : "")
                    } else if !idle {
                        artwork(side: side)
                            .frame(maxWidth: .infinity)
                            .overlay(alignment: .trailing) {
                                VStack(spacing: 2) {
                                    Text(station.isEmpty ? "Micro-Pandora" : station)
                                        .font(.caption2.bold()).lineLimit(2)
                                        .multilineTextAlignment(.center)
                                    if pinned {
                                        Image(systemName: "pin.fill").font(.caption2.bold())
                                            .accessibilityLabel("Pinned")
                                    }
                                }
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: bounds.size.width * 0.29)
                            }
                    } else {
                    HStack(spacing: 7) {
                        artwork(side: side)
                        Text(station.isEmpty ? "Micro-Pandora" : station)
                            .font(idle ? .headline.bold() : .subheadline.bold())
                            .foregroundStyle(idle ? palette.ink : palette.accent)
                            .lineLimit(2).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if pinned {
                            Image(systemName: "pin.fill").font(.caption2.bold())
                                .foregroundStyle(palette.accent).accessibilityLabel("Pinned")
                        }
                    }.frame(maxHeight: idle ? .infinity : side)
                    }
                    #else
                    HStack(spacing: 7) {
                        artwork(side: side)
                        Text(station.isEmpty ? "Micro-Pandora" : station)
                            .font(idle ? .headline.bold() : .subheadline.bold())
                            .foregroundStyle(idle ? palette.ink : palette.accent)
                            .lineLimit(2).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if pinned {
                            Image(systemName: "pin.fill").font(.caption2.bold())
                                .foregroundStyle(palette.accent).accessibilityLabel("Pinned")
                        }
                    }.frame(maxHeight: idle ? .infinity : side)
                    #endif
                    if !idle {
                        song.frame(maxHeight: .infinity)
                        progress
                    }
                    HStack(spacing: 5) {
                        adjacent(state.dialPrevious, previous: true)
                        if idle {
                            control("Play " + station, "play.fill", "station", path: state.resumeStation?.path,
                                    enabled: !state.loading, primary: true)
                        } else {
                            transport
                        }
                        adjacent(state.dialNext, previous: false)
                    }
                    .frame(height: min(50, h * 0.32))
                }
            }.padding(9)
        }
    }

    private var widePlayer: some View {
        GeometryReader { bounds in
            let height = bounds.size.height
            VStack(alignment: .leading, spacing: 6) {
                #if os(iOS)
                VStack(alignment: .center, spacing: 2) {
                    if usesCoverBackdrop {
                        Label(state.station, systemImage: state.pinned == true ? "pin.fill" : "radio")
                            .font(.caption.weight(.semibold)).foregroundStyle(palette.ink)
                            .lineLimit(1).padding(.bottom, 2)
                    } else {
                        artwork(side: min(height * 0.33, bounds.size.width * 0.28))
                            .frame(maxWidth: .infinity)
                            .overlay(alignment: .trailing) {
                                Label(state.station, systemImage: state.pinned == true ? "pin.fill" : "radio")
                                    .font(.caption.weight(.semibold)).foregroundStyle(palette.accent)
                                    .lineLimit(2).multilineTextAlignment(.center)
                                    .frame(maxWidth: bounds.size.width * 0.30)
                                    .widgetAccentable()
                                    .accessibilityValue(state.pinned == true ? "Pinned" : "")
                            }
                    }
                    song
                    if family == .systemLarge, let album = state.album, !album.isEmpty {
                        Text(album).font(.caption).lineLimit(1).foregroundStyle(palette.ink.opacity(0.8))
                    }
                }.frame(maxHeight: .infinity)
                #else
                HStack(spacing: 12) {
                    artwork(side: min(height * 0.54, bounds.size.width * 0.3))
                    VStack(alignment: .leading, spacing: 4) {
                        Label(state.station, systemImage: state.playing ? "waveform" : "radio")
                            .font(.caption.weight(.semibold)).foregroundStyle(palette.accent)
                            .lineLimit(1).widgetAccentable()
                        song
                        if state.pinned == true {
                            Label("Pinned station", systemImage: "pin.fill")
                                .font(.caption2).foregroundStyle(palette.accent).lineLimit(1)
                        }
                        if family == .systemLarge, let album = state.album, !album.isEmpty {
                            Text(album).font(.caption).lineLimit(1).foregroundStyle(palette.ink.opacity(0.8))
                        }
                    }
                }.frame(maxHeight: .infinity)
                #endif
                progress
                HStack(spacing: 6) {
                    transportStrip
                    pin.frame(maxWidth: 44)
                }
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
        if dial {
            stationDial
        } else if state.track.isEmpty {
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
        if loading {
            #if os(iOS)
            return "Tap to open Micro-Pandora and restore playback"
            #else
            return "Loading stations…"
            #endif
        }
        return connected ? "Add a station on iPhone" : "Open Micro-Pandora on iPhone to sign in"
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

#if os(iOS)
private struct AlbumCoverBackdrop: View {
    let cover: UIImage
    let palette: WidgetPalette

    var body: some View {
        GeometryReader { bounds in
            Image(uiImage: cover).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
                .frame(width: bounds.size.width, height: bounds.size.height)
                .clipped()
                .overlay(palette.gradient.opacity(0.16))
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                           .init(color: .black.opacity(0.60), location: 0.45),
                                           .init(color: .black.opacity(0.82), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .privacySensitive()
        .accessibilityHidden(true)
    }
}
#endif

private struct WidgetCard: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetFamily) private var family
    let state: Playback
    let kind: String
    var phoneArtwork: Data?

    var body: some View {
        let fullColor = renderingMode == .fullColor
        #if os(iOS)
        let playbackCard = kind == Playback.playerKind || kind == Playback.driveKind || kind == Playback.dialKind
        let homeSize = family == .systemSmall || family == .systemMedium || family == .systemLarge
        // Do not draw over a system-removed or vibrant background, such as
        // the Lock Screen accessory or certain CarPlay/StandBy presentations.
        let backdropLayout = playbackCard && homeSize && showsBackground && renderingMode != .vibrant && !state.track.isEmpty
        let cover = backdropLayout
            ? (phoneArtwork ?? state.artwork).flatMap { UIImage(data: $0) } : nil
        let usesCover = cover != nil
        #else
        let usesCover = false
        let backdropLayout = false
        #endif
        let palette = WidgetPalette(state.theme, swatches: state.albumColors, hasBackground: showsBackground && fullColor,
                                    fullColor: fullColor, dark: colorScheme == .dark, overArtwork: usesCover)
        Group {
            if kind == Playback.stationsKind { StationsView(palette: palette, state: state) }
            else if kind == Playback.recentsKind { StationsView(palette: palette, state: state, recent: true) }
            else {
                PlayerView(palette: palette, state: state, usesCoverBackdrop: backdropLayout,
                           drive: kind == Playback.driveKind, dial: kind == Playback.dialKind)
            }
        }
        .foregroundStyle(palette.ink)
        #if os(iOS)
        .widgetURL(state.widgetRestoreURL)
        #endif
        .containerBackground(for: .widget) {
            #if os(iOS)
            if let cover { AlbumCoverBackdrop(cover: cover, palette: palette) }
            else { palette.gradient.background(palette.base) }
            #else
            palette.gradient.background(palette.base)
            #endif
        }
    }
}

private struct DialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.dialKind, provider: PlayerProvider(loadsPhoneArtwork: true)) { entry in
            WidgetCard(state: entry.state, kind: Playback.dialKind, phoneArtwork: entry.phoneArtwork)
        }
        .configurationDisplayName("Station Dial")
        .description("Switch stations, play or pause, and see what’s on in CarPlay or on your Home Screen.")
        .supportedFamilies([.systemSmall])
        .containerBackgroundRemovable(true)
        .contentMarginsDisabled()
    }
}

private struct PlayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Playback.playerKind, provider: PlayerProvider(loadsPhoneArtwork: true)) { entry in
            WidgetCard(state: entry.state, kind: Playback.playerKind, phoneArtwork: entry.phoneArtwork)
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
        StaticConfiguration(kind: Playback.driveKind, provider: PlayerProvider(loadsPhoneArtwork: true)) { entry in
            WidgetCard(state: entry.state, kind: Playback.driveKind, phoneArtwork: entry.phoneArtwork)
        }
        .configurationDisplayName("Drive")
        .description("Resume your last station, pin it, snooze a song or skip ahead.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#if os(iOS)
import ActivityKit

private struct WatchCover: View {
    let state: WatchSnapshot
    let side: CGFloat
    var palette: WidgetPalette? = nil

    var body: some View {
        Group {
            if let data = state.cover, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    if let palette { palette.gradient.background(palette.base) }
                    else {
                        LinearGradient(colors: [Color(rgb: 0x225467), Color(rgb: 0x2c2662)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    Image(systemName: "waveform").foregroundStyle(palette?.accent ?? .mint)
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
    private let cover: UIImage?

    init(state: WatchSnapshot, compact: Bool, stale: Bool) {
        self.state = state
        self.compact = compact
        self.stale = stale
        // Reading shared artwork touches the Keychain; resolve once per face,
        // never once per label or transport control, and never on the Watch.
        cover = compact ? nil
            : (PhoneCoverCache.sharedImage(state.phoneCoverID) ?? state.cover).flatMap { UIImage(data: $0) }
    }

    private var palette: WidgetPalette {
        WidgetPalette(.init(background: 0x11121e, foreground: 0xffffff, accent: 0x8ef0d8),
                      swatches: state.albumColors, hasBackground: true, fullColor: true, dark: true,
                      overArtwork: cover != nil)
    }

    private var labels: some View {
        SongLabels(title: state.title, artist: stale && state.playing ? "Open on iPhone" : state.subtitle,
                   color: palette.ink, compact: compact, rounded: true)
            .frame(maxHeight: compact ? 36 : 43)
            .privacySensitive()
    }

    @ViewBuilder private var song: some View {
        if compact {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 2) {
                    WatchCover(state: state, side: 24, palette: palette)
                    labels
                }
                .fixedSize(horizontal: false, vertical: true)
                // Very short watch slots keep the centered text and full
                // control row without making the buttons smaller.
                HStack(spacing: 6) {
                    WatchCover(state: state, side: 29, palette: palette)
                    labels.frame(maxWidth: 130)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            // The iPhone Lock Screen and expanded Island share the full
            // backdrop. No empty cover tile while the first photo is arriving.
            labels
                .padding(.top, 24)
        }
    }

    private func control(_ button: RadioTransportControl) -> some View {
        let enabled = button.enabled && (!stale || button.primary)
        let index = state.transport.firstIndex(where: { $0.id == button.id }) ?? 0
        let tint = palette.album.map { Color(rgb: $0.accents[index]) } ?? palette.accent
        return Button(intent: PlayerIntent(button.command, state.token)) {
            Image(systemName: button.icon)
                .font(.system(size: button.primary ? (compact ? 20 : 24) : (compact ? 14 : 17), weight: .semibold))
                .foregroundStyle(button.primary ? Color.black : button.selected ? tint : palette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(button.primary ? tint : tint.opacity(button.selected ? 0.28 : 0.16), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(Text(button.title))
        .accessibilityAddTraits(button.selected ? .isSelected : [])
    }

    private var controls: some View {
        GeometryReader { bounds in
            let gap: CGFloat = compact ? 4 : 8
            let available = max(0, bounds.size.width - gap * 4)
            let primaryWidth = min(compact ? 54 : 78, available * 0.35)
            let sideWidth = max(0, (available - primaryWidth) / 4)
            HStack(spacing: gap) {
                ForEach(state.transport) { button in
                    control(button)
                        .frame(width: button.primary ? primaryWidth : sideWidth,
                               height: button.primary ? bounds.size.height : (compact ? 30 : 39))
                }
            }
        }
        .frame(height: compact ? 38 : 46)
    }

    var body: some View {
        VStack(spacing: compact ? 5 : 6) {
            song
            if !stale || !state.playing { controls }
        }
        .padding(.horizontal, compact ? 6 : 14)
        .padding(.vertical, compact ? 3 : 12)
        .frame(maxWidth: .infinity, maxHeight: compact ? .infinity : nil)
        .background {
            if let cover {
                AlbumCoverBackdrop(cover: cover, palette: palette)
            } else {
                palette.gradient.background(palette.base)
            }
        }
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
            let tint = AlbumPalette(context.state.albumColors).map { Color(rgb: $0.accents[0]) } ?? .mint
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    WatchPlayerFace(state: context.state, compact: false, stale: context.isStale)
                }
            } compactLeading: {
                WatchCover(state: context.state, side: 22)
            } compactTrailing: {
                Image(systemName: context.state.playing ? "waveform" : "pause.fill").foregroundStyle(tint)
            } minimal: {
                WatchCover(state: context.state, side: 21)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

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
    init() {
        widgetLog.notice("Micro-Pandora widget bundle initialized")
    }

    var body: some Widget {
        DialWidget()
        PlayerWidget()
        StationsWidget()
        DriveWidget()
        RecentsWidget()
        #if os(iOS)
        LiveStationWidget()
        WatchPlayerWidget()
        ListenControl()
        SkipControl()
        #endif
    }
}
