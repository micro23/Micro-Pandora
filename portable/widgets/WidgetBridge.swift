import Foundation
import Security
import WidgetKit
import os

public typealias WidgetHandler = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Int32

@MainActor
enum WidgetBridge {
    static var handler: WidgetHandler?
    private static let session = UUID().uuidString
    private static var current: Playback?
    private static var saved: Playback?
    private static var savedCover = ""
    private static var lastCover = ""
    private static let writer = DispatchQueue(label: "MicroPandora.widget-state", qos: .utility)
    private nonisolated static let log = Logger(subsystem: "io.github.micro23.micro-pandora", category: "widgets")

    private nonisolated static func save(_ state: Playback, data: Data) -> Bool {
        guard let query = Playback.item else { return false }
        if !state.connected && !state.loading {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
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
        let cached = savedCover == coverURL && saved?.trackToken == value.trackToken ? saved?.artwork : nil
        // Serialize cover decoding and Keychain writes off the playback/UI thread.
        // This also keeps a late artwork update from racing a subsequent sign-out.
        writer.async { [value] in
            write(value, coverURL: coverURL, cached: cached, libraryChanged: libraryChanged)
        }
    }

    private nonisolated static func write(_ snapshot: Playback, coverURL: String, cached: Data?, libraryChanged: Bool) {
        do {
            let record = try snapshot.widgetRecord(coverURL: coverURL, cached: cached)
            guard save(snapshot, data: record.bytes) else {
                log.error("Could not share playback with the widget")
                return
            }
            DispatchQueue.main.async {
                saved = snapshot
                saved?.artwork = record.cover
                savedCover = coverURL
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.playerKind)
                if libraryChanged {
                    WidgetCenter.shared.reloadTimelines(ofKind: Playback.stationsKind)
                }
            }
        } catch {
            log.error("Unable to update widget state: \(error.localizedDescription, privacy: .private)")
        }
    }

    static func perform(_ action: String, target: String) async throws {
        // A station shortcut can wake the app before Qt has restored the account.
        for _ in 0..<40 {
            if let handler, let state = current, state.ready(for: action, target: target) {
                if let (name, value) = state.command(action, target: target) {
                    let accepted = name.withCString { command in value.withCString { handler(command, $0) } }
                    guard accepted != 0 else { throw WidgetError.busy }
                    // WidgetKit requests a timeline when perform returns. Give the
                    // player time to commit the result without blocking its main queue.
                    let expected = action == "station" ? target : state.trackToken
                    for _ in 0..<50 {
                        if let saved, saved.trackToken == current?.trackToken,
                           saved.reflects(action, target: expected) { return }
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    log.notice("Widget update pending after playback command")
                    WidgetCenter.shared.reloadAllTimelines()
                } else {
                    WidgetCenter.shared.reloadAllTimelines()
                }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        WidgetCenter.shared.reloadAllTimelines()
        throw WidgetError.busy
    }

    private enum WidgetError: Error { case busy }
}

// Registration happens on the phone's main thread.
@_cdecl("registerWidgetHandler")
@MainActor public func registerWidgetHandler(_ callback: WidgetHandler) {
    WidgetBridge.handler = callback
}

@_cdecl("updateWidgetState")
public func updateWidgetState(_ json: UnsafePointer<CChar>, _ url: UnsafePointer<CChar>) {
    // The playback worker owns the pointers only for the duration of this call.
    let state = String(cString: json), cover = String(cString: url)
    DispatchQueue.main.async { WidgetBridge.publish(state, coverURL: cover) }
}
