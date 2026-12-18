import UIKit
import WidgetKit
import os

public typealias WidgetHandler = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void

@MainActor
enum WidgetBridge {
    static var handler: WidgetHandler?
    private static let session = UUID().uuidString
    private static var current: Playback?
    private static var firstStation: String?
    private static var lastCover = ""
    private static let writer = DispatchQueue(label: "MicroPandora.widget-state", qos: .userInitiated)
    private nonisolated static let log = Logger(subsystem: "io.github.micro23.micro-pandora", category: "widgets")

    private nonisolated static func save(_ state: Playback) throws -> Bool {
        guard let query = Playback.item else { return false }
        if !state.connected && !state.loading {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var compact = state
        var data = try encoder.encode(compact)
        if data.count > 4096, compact.artwork != nil {
            compact.artwork = nil
            data = try encoder.encode(compact)
        }
        guard data.count <= 4096 else { return false }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func publish(_ json: String, coverURL: String) {
        guard var value = try? JSONDecoder().decode(Playback.self, from: Data(json.utf8)) else {
            log.error("Invalid widget state")
            return
        }
        // Keep the time anchor with the snapshot. Turning the page later
        // must not jump the progress indicator back to its original position.
        value.session = session
        value.captured = Date()
        StationActivityController.publish(value)
        let old = current
        current = value
        lastCover = coverURL
        if !value.connected || value.stations != old?.stations { firstStation = nil }
        let libraryChanged = old?.theme != value.theme || old?.stations != value.stations || old?.stationPath != value.stationPath ||
            old?.recentStations != value.recentStations || old?.track != value.track ||
            old?.playing != value.playing || old?.loading != value.loading || old?.connected != value.connected
        enqueue(value, libraryChanged: libraryChanged)
    }

    private static func enqueue(_ state: Playback, libraryChanged: Bool) {
        let page = state.page(startingAt: firstStation).compact()
        // Serialize cover decoding and Keychain writes off the playback/UI thread.
        // This also keeps a late artwork update from racing a subsequent sign-out.
        writer.async { [lastCover] in
            write(page, coverURL: lastCover, libraryChanged: libraryChanged)
        }
    }

    private nonisolated static func write(_ snapshot: Playback, coverURL: String, libraryChanged: Bool) {
        var value = snapshot
        do {
            if value.connected, let url = URL(string: coverURL), url.isFileURL,
               let image = UIImage(contentsOfFile: url.path) {
                let metadataSize = try PropertyListEncoder().encode(value).count
                let budget = min(2900, 4096 - metadataSize - 128)
                for side in [104, 80, 60, 44, 32] {
                    let size = CGSize(width: side, height: side)
                    if let icon = image.preparingThumbnail(of: size)?.jpegData(compressionQuality: 0.64),
                       icon.count <= budget {
                        value.artwork = icon
                        break
                    }
                }
            }
            guard try save(value) else {
                log.error("Could not share playback with the widget")
                return
            }
            WidgetCenter.shared.reloadTimelines(ofKind: Playback.dialKind)
            WidgetCenter.shared.reloadTimelines(ofKind: Playback.playerKind)
            WidgetCenter.shared.reloadTimelines(ofKind: Playback.driveKind)
            if libraryChanged {
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.stationsKind)
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.recentsKind)
            }
        } catch {
            log.error("Unable to update widget state: \(error.localizedDescription, privacy: .private)")
        }
    }

    static func readyPlayer() async throws -> Playback? {
        // A station shortcut can wake the app before Qt has restored the account.
        for _ in 0..<80 {
            if handler != nil, let state = current, !state.loading { return state }
            try await Task.sleep(for: .milliseconds(100))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return nil
    }

    static func perform(_ action: String, target: String) async throws {
        guard let state = try await readyPlayer(), let handler else { return }
        let command = action == "radio"
            ? RadioAction(rawValue: target).flatMap { state.command($0) }
            : state.command(action, target: target)
        if action == "page", state.connected, state.stations.contains(where: { $0.path == target }) {
            firstStation = target
            enqueue(state, libraryChanged: true)
        } else if let (name, value) = command {
            name.withCString { command in value.withCString { handler(command, $0) } }
            // The phone publishes asynchronously after the native player
            // accepts a request. Give a cold station start time to reach audio.
            for _ in 0..<(name == "play" ? 40 : 5) {
                guard let latest = current, latest.connected else { break }
                if name == "play" {
                    if latest.stationPath == value && latest.playing { break }
                } else if latest != state { break }
                try await Task.sleep(for: .milliseconds(100))
            }
        } else {
            WidgetCenter.shared.reloadAllTimelines()
        }
        if command?.0 == "play" || command?.0 == "resume" || (action == "radio" && target == RadioAction.listen.rawValue) {
            await StationActivityController.startFromIntent { current }
        }
        // WidgetKit can request a timeline immediately on return.
        await withCheckedContinuation { done in writer.async { done.resume() } }
    }
}

// These two C entry points are invoked by the phone's Qt main thread.
@_cdecl("registerWidgetHandler")
@MainActor public func registerWidgetHandler(_ callback: WidgetHandler) {
    WidgetBridge.handler = callback
}

@_cdecl("updateWidgetState")
@MainActor public func updateWidgetState(_ json: UnsafePointer<CChar>, _ url: UnsafePointer<CChar>) {
    WidgetBridge.publish(String(cString: json), coverURL: String(cString: url))
}
