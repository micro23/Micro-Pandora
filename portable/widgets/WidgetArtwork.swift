import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Playback {
    // The shared Keychain (Home widgets) and ActivityKit (Watch) have different
    // budgets. Do not shrink the Home cover just because Watch is enabled.
    func widgetRecord(coverURL: String, cached: Data? = nil, cachedWatch: Data? = nil) throws
        -> (bytes: Data, cover: Data?, watchCover: Data?) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var state = self
        state.artwork = nil
        let text = try encoder.encode(state)
        guard connected, !track.isEmpty || resumeStation != nil, let url = URL(string: coverURL), url.isFileURL else {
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
