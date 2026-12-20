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
    private static var firstStation: String?
    private static var revision: UInt64 = 0
    private static var savedCover = ""
    private static var libraryReloadNeeded = false
    private static var savedWatchCover: Data?
    private static var savedPhoneCoverID: String?
    private static var lastCover = ""
    #if os(iOS)
    private static var phoneArtworkRequested: String?
    private static var resolvedArtwork: (cover: String, token: String)?
    private static var preparedPhoneArt: (token: String, cover: String, bytes: Data?)?
    private static let photoEncoder = DispatchQueue(label: "MicroPandora.phone-artwork", qos: .utility)
    #endif
    private static let writer = DispatchQueue(label: "MicroPandora.widget-state", qos: .userInitiated)
    private nonisolated static let log = Logger(subsystem: "io.github.micro23.micro-pandora", category: "widgets")

    private nonisolated static func save(_ state: Playback, data: Data) -> Bool {
        guard let query = Playback.item else { return false }
        if !state.connected && !state.loading {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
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
        value.session = session
        value.captured = current?.captured
        guard value != current || lastCover != coverURL else { return }
        // Paging reuses this anchor so it never rewinds the progress display.
        value.captured = Date()
        #if os(iOS)
        StationActivityController.publish(value)
        #endif
        let old = current
        current = value
        lastCover = coverURL
        #if os(iOS)
        // Start/update with real track text immediately, without waiting for
        // a cover conversion or a Keychain write. The writer supplies artwork.
        refreshWatch()
        #endif
        if !value.connected || value.stations != old?.stations { firstStation = nil }
        let libraryChanged = old?.theme != value.theme || old?.stations != value.stations || old?.stationPath != value.stationPath ||
            old?.recentStations != value.recentStations || old?.track != value.track ||
            old?.playing != value.playing || old?.loading != value.loading || old?.connected != value.connected
        enqueue(value, libraryChanged: libraryChanged)
    }

    private static func enqueue(_ state: Playback, libraryChanged: Bool, preparedPhoneArtwork: Data? = nil, artworkPrepared: Bool = false) {
        let value = state.page(startingAt: firstStation).compact()
        let coverURL = lastCover
        revision &+= 1
        let id = revision
        libraryReloadNeeded = libraryReloadNeeded || libraryChanged
        // Local cover filenames identify the artwork itself, so tracks from
        // the same album can reuse the already encoded image.
        let sameCover = !coverURL.isEmpty && savedCover == coverURL
        let cached = sameCover ? saved?.artwork : nil
        let cachedWatch = sameCover ? savedWatchCover : nil
        let cachedPhoneID = sameCover ? savedPhoneCoverID : nil
        #if os(iOS)
        if !state.connected || state.track.isEmpty {
            phoneArtworkRequested = nil
            preparedPhoneArt = nil
            resolvedArtwork = nil
        }
        let artworkResolved = resolvedArtwork?.cover == coverURL && resolvedArtwork?.token == state.trackToken
        // A new song must publish its titles and controls before either cover
        // transcode runs. Cached art for the same album is cheap to reuse.
        let deferArtwork = state.connected && !state.track.isEmpty && !coverURL.isEmpty &&
            !artworkPrepared && !artworkResolved && cached == nil && cachedWatch == nil && cachedPhoneID == nil
        #else
        let deferArtwork = false
        #endif
        writer.async { [value] in
            write(value, id: id, coverURL: coverURL, cached: cached, cachedWatch: cachedWatch,
                  cachedPhoneID: cachedPhoneID, preparedPhoneArtwork: preparedPhoneArtwork,
                  includeArtwork: !deferArtwork, artworkPrepared: artworkPrepared)
        }
        #if os(iOS)
        if cachedPhoneID == nil && !artworkPrepared && !artworkResolved { preparePhoneArtwork(for: state, coverURL: coverURL) }
        #endif
    }

    #if os(iOS)
    private static func preparePhoneArtwork(for state: Playback, coverURL: String) {
        guard state.connected && !state.track.isEmpty && !coverURL.isEmpty else { return }
        let token = state.trackToken
        let request = token + "|" + coverURL
        guard request != phoneArtworkRequested else { return }
        phoneArtworkRequested = request
        photoEncoder.async {
            let image = PhoneCoverCache.phoneImage(for: coverURL)
            DispatchQueue.main.async {
                guard let latest = current, latest.connected, latest.trackToken == token,
                      lastCover == coverURL, phoneArtworkRequested == request else { return }
                preparedPhoneArt = (token, coverURL, image)
                publishPreparedPhoneArt()
            }
        }
    }

    private static func publishPreparedPhoneArt() {
        guard let prepared = preparedPhoneArt else { return }
        guard let latest = current, latest.connected, latest.trackToken == prepared.token,
              lastCover == prepared.cover else {
            preparedPhoneArt = nil
            return
        }
        // Let the plain metadata write acknowledge the newly playing track
        // before the higher-quality photo is allowed to replace its timeline.
        guard saved?.trackToken == prepared.token, savedCover == prepared.cover else { return }
        preparedPhoneArt = nil
        enqueue(latest, libraryChanged: false, preparedPhoneArtwork: prepared.bytes, artworkPrepared: true)
    }
    #endif

    private nonisolated static func write(_ snapshot: Playback, id: UInt64, coverURL: String, cached: Data?,
                                          cachedWatch: Data?, cachedPhoneID: String?, preparedPhoneArtwork: Data?,
                                          includeArtwork: Bool, artworkPrepared: Bool) {
        do {
            #if os(iOS)
            let phoneCoverID: String?
            if !snapshot.connected {
                PhoneCoverCache.clearShared()
                phoneCoverID = nil
            } else if snapshot.track.isEmpty || coverURL.isEmpty {
                phoneCoverID = nil
            } else {
                phoneCoverID = cachedPhoneID ?? preparedPhoneArtwork.flatMap(PhoneCoverCache.storeShared)
            }
            #else
            let phoneCoverID: String? = nil
            #endif
            let record = try snapshot.widgetRecord(coverURL: coverURL, cached: cached, cachedWatch: cachedWatch,
                                                   phoneCoverID: phoneCoverID, includeArtwork: includeArtwork)
            guard save(snapshot, data: record.bytes) else {
                log.error("Could not share playback with the widget")
                return
            }
            DispatchQueue.main.async {
                saved = snapshot
                saved?.artwork = record.cover
                savedCover = coverURL
                savedWatchCover = record.watchCover
                savedPhoneCoverID = phoneCoverID
                #if os(iOS)
                if artworkPrepared {
                    resolvedArtwork = (coverURL, snapshot.trackToken)
                    // A track update may have already queued metadata while
                    // ImageIO was working. Reapply art to that newer snapshot
                    // rather than letting it overwrite the just-written cover.
                    if revision != id, let latest = current, latest.trackToken == snapshot.trackToken,
                       lastCover == coverURL, phoneCoverID != nil || record.cover != nil || record.watchCover != nil {
                        enqueue(latest, libraryChanged: false)
                    }
                }
                #endif
                // A newer snapshot is already queued. Spend the timeline
                // refresh on that state, not the replaced blank/older card.
                guard revision == id else { return }
                #if os(iOS)
                refreshWatch()
                #endif
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.playerKind)
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.dialKind)
                WidgetCenter.shared.reloadTimelines(ofKind: Playback.driveKind)
                if libraryReloadNeeded {
                    libraryReloadNeeded = false
                    WidgetCenter.shared.reloadTimelines(ofKind: Playback.stationsKind)
                    WidgetCenter.shared.reloadTimelines(ofKind: Playback.recentsKind)
                }
                #if os(iOS)
                publishPreparedPhoneArt()
                #endif
            }
        } catch {
            log.error("Unable to update widget state: \(error.localizedDescription, privacy: .private)")
        }
    }

    static func readyPlayer() async throws -> Playback? {
        // A station shortcut can wake the app before Qt has restored the account.
        for _ in 0..<80 {
            if handler != nil, let state = current, state.connected, !state.loading { return state }
            try await Task.sleep(for: .milliseconds(100))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return nil
    }

    static func perform(_ action: String, target: String) async throws {
        for _ in 0..<80 {
            if let handler, let state = current,
               state.ready(for: action == "page" ? "station" : action, target: target),
               action != "radio" || !state.loading {
                if action == "page" {
                    firstStation = target
                    enqueue(state, libraryChanged: true)
                } else {
                    let request = action == "radio"
                        ? RadioAction(rawValue: target).flatMap { state.command($0) }
                        : state.command(action, target: target)
                    if let (name, value) = request {
                        let accepted = name.withCString { command in value.withCString { handler(command, $0) } }
                        guard accepted != 0 else { throw WidgetError.busy }
                        // Wait for the stored timeline to acknowledge this action,
                        // not just for an unrelated change to the current song.
                        let expected = name == "play" ? value : state.trackToken
                        var acknowledged = false
                        #if os(iOS)
                        var startedByIntent = false
                        #endif
                        for _ in 0..<(name == "play" ? 100 : 50) {
                            #if os(iOS)
                            // Start from the accepted command's own live track
                            // while we still have the LiveActivityIntent context.
                            // Don't make activity creation depend on saving art.
                            if !startedByIntent, let live = current, live.watchPlayer == true, !live.track.isEmpty,
                               (name == "play" && live.stationPath == expected && live.canPause)
                                || (name == "resume" && live.trackToken == expected && live.canPause) {
                                startedByIntent = true
                                refreshWatch(fromLiveActivityIntent: true)
                            }
                            #endif
                            if let saved, saved.trackToken == current?.trackToken,
                               saved.reflects(name == "play" ? "station" : name, target: expected),
                               name != "play" || saved.liveStation != true || saved.watchPlayer == true || saved.playing {
                                acknowledged = true
                                break
                            }
                            try await Task.sleep(for: .milliseconds(40))
                        }
                        if !acknowledged { WidgetCenter.shared.reloadAllTimelines() }
                    } else {
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    #if os(iOS)
                    if request?.0 == "play" || request?.0 == "resume" ||
                        (action == "radio" && target == RadioAction.listen.rawValue) {
                        if current?.watchPlayer == true {
                            refreshWatch(fromLiveActivityIntent: true)
                        } else {
                            await StationActivityController.startFromIntent { current }
                        }
                    }
                    #endif
                }
                if action == "page" {
                    await withCheckedContinuation { done in writer.async { done.resume() } }
                }
                // Playback already acknowledged its snapshot above. Do not
                // hold the AppIntent/UI until unrelated queued writes drain.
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
    private static var watchStateObserver: Task<Void, Never>?
    private static var watchLifecycle = WatchActivityLifecycle()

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
        watchLifecycle.playbackStopped()
        if let id = card?.id {
            card = nil
            watchStateObserver?.cancel()
            watchStateObserver = nil
            Task { await endCard(id) }
        }
    }

    static func refreshWatch(fromLiveActivityIntent: Bool = false) {
        guard let state = current else { return }
        guard state.watchPlayer == true, state.connected else {
            ending?.cancel()
            ending = nil
            finishWatch()
            return
        }
        if WatchActivityLifecycle.isConfirmedStop(state) {
            // A confirmed stop must reset suppression even if ActivityKit
            // already removed the old handle. A reconnect keeps the card.
            ending?.cancel()
            ending = nil
            finishWatch()
            return
        }
        guard let next = state.watchSnapshot(coverURL: lastCover, savedToken: saved?.trackToken,
                                             savedURL: savedCover, savedCover: savedWatchCover,
                                             savedPhoneCoverID: savedPhoneCoverID) else {
            // Keep the same card during a brief gap between Pandora items.
            // Starting a replacement from the background isn't permitted.
            if (card != nil || watchLifecycle.dismissed) && ending == nil {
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
        if let active = card {
            if active.activityState == .ended { return } // Let the observer distinguish End from removal.
            handleWatchEnd(active.activityState, id: active.id)
        }
        guard !watchLifecycle.dismissed, previous != next else { return }
        if let id = card?.id {
            let prior = pending
            pending = Task {
                await prior?.value
                guard !Task.isCancelled, card?.id == id, previous == next else { return }
                await updateCard(id, with: next)
            }
            previous = next
        } else if WatchActivityAdmission.mayStart(foreground: UIApplication.shared.applicationState == .active,
                                                    fromLiveActivityIntent: fromLiveActivityIntent,
                                                    enabled: ActivityAuthorizationInfo().areActivitiesEnabled) {
            do {
                let content = ActivityContent(state: next, staleDate: Date().addingTimeInterval(15 * 60))
                let active = try Card.request(attributes: WatchPlayerAttributes(), content: content, pushType: nil)
                card = active
                previous = next
                observeWatchState(active)

            } catch {
                log.notice("Could not start Watch player")
            }
        }
    }
    private static func handleWatchEnd(_ state: ActivityState, id: String) {
        guard card?.id == id, state == .dismissed || state == .ended else { return }
        watchLifecycle.activityDisappeared(userDismissed: state == .dismissed)
        pending?.cancel()
        watchStateObserver?.cancel()
        watchStateObserver = nil
        card = nil
        previous = nil
    }

    private static func observeWatchState(_ active: Card) {
        watchStateObserver?.cancel()
        watchStateObserver = Task { @MainActor in
            for await state in active.activityStateUpdates {
                guard !Task.isCancelled, card?.id == active.id else { return }
                if state == .ended || state == .dismissed {
                    if state == .ended {
                        // An End can be followed by a removal; give ActivityKit
                        // time to settle before replacing a still-ended card.
                        try? await Task.sleep(for: .milliseconds(750))
                        guard !Task.isCancelled, card?.id == active.id else { return }
                    }
                    let settled = active.activityState
                    guard settled == .ended || settled == .dismissed else { continue }
                    handleWatchEnd(settled, id: active.id)
                    // A removal might be intentional; treat it as final until
                    // playback restarts. Only replace a still-ended activity.
                    if settled == .ended { refreshWatch() }
                    return
                }
            }
        }
    }

}
#endif
