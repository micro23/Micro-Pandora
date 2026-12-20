import CryptoKit
import Foundation
import ImageIO
import Security
import UniformTypeIdentifiers

extension Playback {
    // The shared Keychain (Home widgets) and ActivityKit (Watch) have different
    // budgets. Do not shrink the Home cover just because Watch is enabled.
    func widgetRecord(coverURL: String, cached: Data? = nil, cachedWatch: Data? = nil,
                      phoneCoverID: String? = nil, includeArtwork: Bool = true) throws
        -> (bytes: Data, cover: Data?, watchCover: Data?) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var state = self
        state.artwork = nil
        state.phoneCoverID = phoneCoverID
        let text = try encoder.encode(state)
        guard includeArtwork, connected, !track.isEmpty || resumeStation != nil, let url = URL(string: coverURL), url.isFileURL else {
            return (text, nil, nil)
        }
        let needsWatch = watchPlayer == true && !track.isEmpty
        var home: (Data, Data)?
        var watch: Data?
        func homeRecord(_ image: Data) throws -> (Data, Data)? {
            state.artwork = image
            let encoded = try encoder.encode(state)
            return encoded.count <= 4096 ? (encoded, image) : nil
        }
        func fitsWatch(_ image: Data) -> Bool {
            var watchState = self
            watchState.phoneCoverID = phoneCoverID
            watchState.artwork = image
            return WatchSnapshot(watchState)?.cover != nil
        }
        if let cached { home = try homeRecord(cached) }
        if needsWatch {
            if let cachedWatch, fitsWatch(cachedWatch) { watch = cachedWatch }
            else if let cached, fitsWatch(cached) { watch = cached }
        }
        if home != nil && (!needsWatch || watch != nil) {
            return (home?.0 ?? text, home?.1, watch)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return (home?.0 ?? text, home?.1, watch)
        }
        // Prefer more pixels with modest compression to a tiny thumbnail. The
        // thumbnail is decoded from our existing on-disk song artwork only.
        // HEIF is optional; JPEG still works when HEIF encoding is unavailable.
        let variants: [(Int, UTType, Double)] = [
            (192, .heic, 0.72), (160, .heic, 0.63), (144, .heic, 0.52),
            (128, .heic, 0.5), (128, .jpeg, 0.60), (112, .jpeg, 0.54),
            (96, .jpeg, 0.52), (80, .jpeg, 0.55), (56, .jpeg, 0.50), (36, .jpeg, 0.45)
        ]
        var lastSide = 0
        var thumbnail: CGImage?
        for (side, type, quality) in variants {
            if side != lastSide {
                lastSide = side
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                kCGImageSourceThumbnailMaxPixelSize: side]
                thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }
            guard let thumbnail else { continue }
            let bytes = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil) else {
                continue
            }
            CGImageDestinationAddImage(dest, thumbnail,
                                       [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { continue }
            let image = bytes as Data
            if home == nil { home = try homeRecord(image) }
            if needsWatch && watch == nil && fitsWatch(image) { watch = image }
            if home != nil && (!needsWatch || watch != nil) { break }
        }
        return (home?.0 ?? text, home?.1, watch)
    }
}

// The current iOS signing profiles share a Keychain group, not a file/App
// Group container. Keep just one phone-quality image in a separate service.
// Each record is smaller than the existing 4 KB widget state cap; the header
// is committed last. A read racing any replacement either verifies the
// entire image or falls back to the embedded thumbnail.
struct PhoneCoverCache {
    static let chunkSize = 3_072
    static let chunkCount = 8
    static let maxBytes = chunkSize * chunkCount
    private static let minimumPhoneShortEdge = 256
    static let header = "current-art"
    static let service = "Micro-Pandora.Widget.PhoneArtwork.v1"

    static func coverID(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func store(_ image: Data, read: (String) -> Data?, write: (String, Data) -> Bool,
                      remove: (String) -> Void) -> String? {
        guard !image.isEmpty, image.count <= maxBytes else { return nil }
        let id = coverID(image)
        let reference = Data(id.utf8)
        if read(header) == reference, load(id, read: read) != nil { return id }
        // Invalidate the previously published header before mutating chunks.
        // The digest will still reject a race if deletion itself fails.
        remove(header)
        for index in 0..<chunkCount {
            let first = index * chunkSize
            if first >= image.count {
                remove(String(index))
            } else {
                let end = min(first + chunkSize, image.count)
                guard write(String(index), Data(image[first..<end])) else {
                    clear(remove: remove)
                    return nil
                }
            }
        }
        guard write(header, reference) else {
            clear(remove: remove)
            return nil
        }
        return id
    }

    static func load(_ id: String, read: (String) -> Data?) -> Data? {
        guard id.utf8.count == 64, let head = read(header), head == Data(id.utf8) else { return nil }
        var image = Data()
        for index in 0..<chunkCount {
            guard let bytes = read(String(index)) else { break }
            guard !bytes.isEmpty, bytes.count <= chunkSize else { return nil }
            image.append(bytes)
            if bytes.count < chunkSize { break }
        }
        guard !image.isEmpty, read(header) == head, coverID(image) == id else { return nil }
        return image
    }

    static func clear(remove: (String) -> Void) {
        remove(header)
        for index in 0..<chunkCount { remove(String(index)) }
    }

    private static func query(_ slot: String) -> [String: Any]? {
        guard var item = Playback.item else { return nil }
        item[kSecAttrService as String] = service
        item[kSecAttrAccount as String] = slot
        return item
    }

    private static func read(_ slot: String) -> Data? {
        guard var item = query(slot) else { return nil }
        item[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    private static func write(_ slot: String, _ data: Data) -> Bool {
        guard let item = query(slot) else { return false }
        let fields: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(item as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(item.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    private static func remove(_ slot: String) {
        if let item = query(slot) { SecItemDelete(item as CFDictionary) }
    }

    static func sharedImage(_ id: String?) -> Data? {
        id.flatMap { load($0, read: read) }
    }

    static func storeShared(_ image: Data) -> String? { store(image, read: read, write: write, remove: remove) }
    static func clearShared() { clear(remove: remove) }

    static func phoneImage(for file: String) -> Data? {
        guard let url = URL(string: file), url.isFileURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        for (side, type, quality): (Int, UTType, Double) in [
            (640, .heic, 0.72), (540, .heic, 0.62), (512, .jpeg, 0.68),
            (448, .jpeg, 0.62), (384, .jpeg, 0.54), (320, .jpeg, 0.48), (256, .jpeg, 0.42)
        ] {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                            kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceThumbnailMaxPixelSize: side]
            guard let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            guard min(photo.height, photo.width) >= minimumPhoneShortEdge else { continue }
            let data = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(encoder, photo, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(encoder), data.length <= maxBytes { return data as Data }
        }
        return nil
    }
}
