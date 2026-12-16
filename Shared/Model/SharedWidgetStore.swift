import CoreGraphics
import Foundation
import ImageIO

/// Reads and writes the widget configuration and cropped wallpaper in the
/// App Group container shared by the app and the widget extension.
///
/// Layout inside the container:
///   RetroTV/widget-config.json            – [TVWidgetSize.rawValue: WidgetPlacementConfig]
///   RetroTV/background-small.png          – cropped wallpaper (lossless PNG)
///   RetroTV/background-large.png
///
/// The original screenshot is never written to disk.
struct SharedWidgetStore {
    enum StoreError: Error, LocalizedError {
        case invalidConfiguration
        case emptyImageData

        var errorDescription: String? {
            switch self {
            case .invalidConfiguration: return "The widget configuration is invalid."
            case .emptyImageData: return "The cropped wallpaper could not be encoded."
            }
        }
    }

    static let infoPlistAppGroupKey = "RetroTVAppGroupID"
    static let configFileName = "widget-config.json"

    let directory: URL
    /// False when the App Group container is unavailable (e.g. an unsigned
    /// simulator build). Data then stays private to the current process and the
    /// widget will show its neutral fallback.
    let isSharedWithWidget: Bool

    init(directory: URL, isShared: Bool) {
        self.directory = directory
        self.isSharedWithWidget = isShared
    }

    /// The App Group store, falling back to Application Support if the
    /// entitlement is missing so the app never crashes.
    static func live(fileManager: FileManager = .default) -> SharedWidgetStore {
        let groupID = Bundle.main.object(forInfoDictionaryKey: infoPlistAppGroupKey) as? String
        if let groupID, !groupID.isEmpty,
           let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            return SharedWidgetStore(directory: container.appendingPathComponent("RetroTV", isDirectory: true), isShared: true)
        }
        let fallback = (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
        return SharedWidgetStore(directory: fallback.appendingPathComponent("RetroTV", isDirectory: true), isShared: false)
    }

    static func backgroundFileName(for size: TVWidgetSize) -> String { "background-\(size.rawValue).png" }

    private var configURL: URL { directory.appendingPathComponent(Self.configFileName) }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Configs

    func loadConfigs() -> [TVWidgetSize: WidgetPlacementConfig] {
        guard let data = try? Data(contentsOf: configURL),
              let raw = try? Self.decoder.decode([String: WidgetPlacementConfig].self, from: data) else { return [:] }
        var result: [TVWidgetSize: WidgetPlacementConfig] = [:]
        for (key, value) in raw {
            guard let size = TVWidgetSize(rawValue: key), value.size == size, value.cropRect.isValid else { continue }
            guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(value.backgroundFileName).path) else { continue }
            result[size] = value.sanitized()
        }
        return result
    }

    func config(for size: TVWidgetSize) -> WidgetPlacementConfig? { loadConfigs()[size] }

    /// Saves the PNG first, then the JSON, so the widget never sees a config
    /// that points at a missing image.
    func save(_ config: WidgetPlacementConfig, backgroundPNG: Data) throws {
        guard config.cropRect.isValid, config.backgroundFileName == Self.backgroundFileName(for: config.size) else {
            throw StoreError.invalidConfiguration
        }
        guard !backgroundPNG.isEmpty else { throw StoreError.emptyImageData }
        try ensureDirectory()
        try backgroundPNG.write(to: directory.appendingPathComponent(config.backgroundFileName), options: .atomic)
        var all = rawConfigs()
        all[config.size.rawValue] = config.sanitized()
        try writeConfigs(all)
    }

    func delete(_ size: TVWidgetSize) throws {
        var all = rawConfigs()
        all[size.rawValue] = nil
        try writeConfigs(all)
        let url = directory.appendingPathComponent(Self.backgroundFileName(for: size))
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func deleteAll() throws {
        for size in TVWidgetSize.allCases { try delete(size) }
        if FileManager.default.fileExists(atPath: configURL.path) { try FileManager.default.removeItem(at: configURL) }
    }

    private func rawConfigs() -> [String: WidgetPlacementConfig] {
        guard let data = try? Data(contentsOf: configURL) else { return [:] }
        return (try? Self.decoder.decode([String: WidgetPlacementConfig].self, from: data)) ?? [:]
    }

    private func writeConfigs(_ configs: [String: WidgetPlacementConfig]) throws {
        try ensureDirectory()
        let data = try Self.encoder.encode(configs)
        try data.write(to: configURL, options: .atomic)
    }

    // MARK: Background image

    /// Loads the saved crop, downsampled (never upscaled) so its longest side is
    /// at most `maxPixelSize`. Widgets have a tight memory budget.
    func background(for size: TVWidgetSize, maxPixelSize: Int = 1400) -> CGImage? {
        let url = directory.appendingPathComponent(Self.backgroundFileName(for: size))
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
