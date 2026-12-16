import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Widget state, TV snapshots and screen media in the App Group container.
///
///   RetroTV/widget-state.json        – `WidgetState`
///   RetroTV/tv-body-small.png        – TV body as customised (no screen content)
///   RetroTV/tv-decor-small.png       – stickers layer (transparent)
///   RetroTV/media/…                  – photos, videos, posters, rendered crops, artwork
extension SharedWidgetStore {
    static let widgetStateFileName = "widget-state.json"

    enum SnapshotLayer: String {
        case body = "tv-body"
        case decor = "tv-decor"
    }

    static func snapshotFileName(_ layer: SnapshotLayer, size: TVWidgetSize) -> String {
        "\(layer.rawValue)-\(size.rawValue).png"
    }

    var mediaDirectory: URL { directory.appendingPathComponent("media", isDirectory: true) }

    func mediaURL(_ fileName: String) -> URL {
        // Never allow path traversal out of the media folder.
        mediaDirectory.appendingPathComponent((fileName as NSString).lastPathComponent)
    }

    // MARK: Widget state

    func loadWidgetState() -> WidgetState? {
        let url = directory.appendingPathComponent(Self.widgetStateFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.stateDecoder.decode(WidgetState.self, from: data)
    }

    func saveWidgetState(_ state: WidgetState) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.stateEncoder.encode(state)
        try data.write(to: directory.appendingPathComponent(Self.widgetStateFileName), options: .atomic)
    }

    // MARK: Snapshots

    func saveSnapshot(_ png: Data, layer: SnapshotLayer, size: TVWidgetSize) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: directory.appendingPathComponent(Self.snapshotFileName(layer, size: size)), options: .atomic)
    }

    func removeSnapshot(layer: SnapshotLayer, size: TVWidgetSize) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(Self.snapshotFileName(layer, size: size)))
    }

    func snapshot(_ layer: SnapshotLayer, size: TVWidgetSize, maxPixelSize: Int) -> CGImage? {
        Self.downsampledImage(at: directory.appendingPathComponent(Self.snapshotFileName(layer, size: size)), maxPixelSize: maxPixelSize)
    }

    // MARK: Media

    @discardableResult
    func writeMedia(_ data: Data, fileName: String) throws -> URL {
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        let url = mediaURL(fileName)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }

    func removeMedia(_ fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        try? FileManager.default.removeItem(at: mediaURL(fileName))
    }

    func mediaExists(_ fileName: String?) -> Bool {
        guard let fileName, !fileName.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: mediaURL(fileName).path)
    }

    func mediaImage(_ fileName: String?, maxPixelSize: Int) -> CGImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        return Self.downsampledImage(at: mediaURL(fileName), maxPixelSize: maxPixelSize)
    }

    /// Deletes media files no longer referenced by `keep`.
    func pruneMedia(keeping keep: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: mediaDirectory.path) else { return }
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: mediaURL(file))
        }
    }

    // MARK: Helpers

    static func downsampledImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 16),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func jpegData(_ image: CGImage, quality: Double = 0.85) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static let stateEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let stateDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
