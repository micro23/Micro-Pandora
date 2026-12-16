import UIKit
import WidgetKit
import os

public typealias WidgetHandler = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void

@MainActor
enum WidgetBridge {
    static var handler: WidgetHandler?
    private static let session = UUID().uuidString
    private static var current: Playback?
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
        value.session = session
        guard value != current || lastCover != coverURL else { return }
        let old = current
        current = value
        lastCover = coverURL
        let libraryChanged = old?.theme != value.theme || old?.stations != value.stations || old?.stationPath != value.stationPath ||
            old?.playing != value.playing || old?.loading != value.loading || old?.connected != value.connected
        // Serialize cover decoding and Keychain writes off the playback/UI thread.
        // This also keeps a late artwork update from racing a subsequent sign-out.
        writer.async { [value] in
            write(value, coverURL: coverURL, libraryChanged: libraryChanged)
        }
    }

    private nonisolated static func write(_ snapshot: Playback, coverURL: String, libraryChanged: Bool) {
        var value = snapshot
        do {
            if value.connected, !value.track.isEmpty, let url = URL(string: coverURL), url.isFileURL,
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
            WidgetCenter.shared.reloadTimelines(ofKind: Playback.playerKind)
            if libraryChanged {
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.stationsKind)
            }
        } catch {
            log.error("Unable to update widget state: \(error.localizedDescription, privacy: .private)")
        }
    }

    static func perform(_ action: String, target: String) async throws {
        // A station shortcut can wake the app before Qt has restored the account.
        for _ in 0..<40 {
            if let handler, let state = current, !state.loading {
                if let (name, value) = state.command(action, target: target) {
                    name.withCString { command in value.withCString { handler(command, $0) } }
                } else {
                    WidgetCenter.shared.reloadAllTimelines()
                }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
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
