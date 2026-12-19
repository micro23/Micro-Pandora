import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Playback {
    // One atomic record keeps an old song's artwork from appearing on a skip.
    // The existing signing profiles share a Keychain group, not a file container.
    func widgetRecord(coverURL: String, cached: Data? = nil) throws -> (bytes: Data, cover: Data?) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var state = self
        state.artwork = nil
        let text = try encoder.encode(state)
        guard connected, !track.isEmpty || resumeStation != nil, let url = URL(string: coverURL), url.isFileURL else {
            return (text, nil)
        }
        func record(_ image: Data) throws -> (Data, Data)? {
            state.artwork = image
            // When the Watch player is enabled, fit the base64 cover in the
            // smaller JSON budget too. Fall through to the next thumbnail size.
            if state.watchPlayer == true && !state.track.isEmpty && WatchSnapshot(state)?.cover == nil { return nil }
            let encoded = try encoder.encode(state)
            return encoded.count <= 4096 ? (encoded, image) : nil
        }
        if let cached, let result = try record(cached) { return result }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return (text, nil) }
        // Downsample at decode time. Try a detailed HEIF cover first, then
        // JPEG for devices or background states without an HEIF encoder.
        for (side, type, quality) in [(192, UTType.heic, 0.68), (128, .heic, 0.60),
                                       (108, .jpeg, 0.66), (80, .jpeg, 0.60),
                                       (56, .jpeg, 0.55), (36, .jpeg, 0.46)] {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                            kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceThumbnailMaxPixelSize: side]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return (text, nil)
            }
            let bytes = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil) else {
                continue
            }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(dest), let result = try record(bytes as Data) { return result }
        }
        return (text, nil)
    }
}
