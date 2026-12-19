import Foundation
import Security
import WidgetKit
import os
#if os(iOS)
import ActivityKit
import UIKit
#endif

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
                #if os(iOS)
                if current == snapshot && lastCover == coverURL { refreshWatch() }
                #endif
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
    #if os(iOS)
    WidgetBridge.observeForeground()
    #endif
}

@_cdecl("updateWidgetState")
public func updateWidgetState(_ json: UnsafePointer<CChar>, _ url: UnsafePointer<CChar>) {
    // The playback worker owns the pointers only for the duration of this call.
    let state = String(cString: json), cover = String(cString: url)
    DispatchQueue.main.async { WidgetBridge.publish(state, coverURL: cover) }
}

#if os(iOS)
extension WidgetBridge {
    private typealias Card = Activity<WatchPlayerAttributes>
    private static var foreground: NSObjectProtocol?
    private static var card: Card?
    private static var previous: WatchSnapshot?
    private static var ending: Task<Void, Never>?
    private static var pending: Task<Void, Never>?
    private static var dismissed = false

    // Activity is not Sendable in the iOS SDK. Pass only value types
    // across executors and resolve the live instance where it is used.
    private nonisolated static func endCard(_ id: String) async {
        guard let activity = Activity<WatchPlayerAttributes>.activities.first(where: { $0.id == id }) else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    private nonisolated static func updateCard(_ id: String, with state: WatchSnapshot) async {
        guard let activity = Activity<WatchPlayerAttributes>.activities.first(where: { $0.id == id }) else { return }
        await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60)))
    }

    static func observeForeground() {
        guard foreground == nil else { return }
        // A previous process cannot service this launch's track tokens.
        for id in Card.activities.map({ $0.id }) {
            Task { await endCard(id) }
        }
        foreground = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { _ in
            Task { @MainActor in refreshWatch() }
        }
    }

    private static func finishWatch() {
        pending?.cancel()
        previous = nil
        dismissed = false
        if let id = card?.id {
            card = nil
            Task { await endCard(id) }
        }
    }

    static func refreshWatch() {
        guard var state = current else { return }
        guard state.watchPlayer == true, state.connected else {
            ending?.cancel()
            ending = nil
            finishWatch()
            return
        }
        if saved?.trackToken == state.trackToken { state.artwork = saved?.artwork }
        guard let next = WatchSnapshot(state) else {
            // Keep the same card during a brief gap between Pandora items.
            // Starting a replacement from the background isn't permitted.
            if card != nil && ending == nil {
                ending = Task {
                    try? await Task.sleep(for: .seconds(12))
                    guard !Task.isCancelled else { return }
                    finishWatch()
                    ending = nil
                }
            }
            return
        }
        ending?.cancel()
        ending = nil
        if let active = card, active.activityState == .dismissed || active.activityState == .ended {
            dismissed = true
            card = nil
        }
        guard !dismissed, previous != next else { return }
        if let id = card?.id {
            let prior = pending
            pending = Task {
                await prior?.value
                guard !Task.isCancelled, card?.id == id, previous == next else { return }
                await updateCard(id, with: next)
            }
            previous = next
        } else if UIApplication.shared.applicationState == .active && ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                let content = ActivityContent(state: next, staleDate: Date().addingTimeInterval(15 * 60))
                card = try Card.request(attributes: WatchPlayerAttributes(), content: content, pushType: nil)
                previous = next
            } catch {
                log.notice("Could not start Watch player")
            }
        }
    }
}
#endif
