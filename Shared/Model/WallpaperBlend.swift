import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// "Seamless" widgets: the widget's background is the exact piece of the
/// user's Home Screen wallpaper behind it, cut from a screenshot, so the
/// device looks like it sits directly on the wallpaper.
///
/// iOS limits (can't be worked around): widgets can't read the wallpaper, so a
/// screenshot is needed; it must be redone after changing wallpaper, Display
/// Zoom or the widget's position; tinted / clear Home Screen styles remove the
/// background; the stock wallpaper "parallax"/depth effects can shift a few px.
enum BlendFamily: String, Codable, CaseIterable, Identifiable, Hashable {
    case small, medium
    var id: String { rawValue }
    var displayName: String { self == .small ? "Small" : "Medium" }

    /// Slots in the Home Screen grid (small: 2 columns × 3 rows; medium: 3 rows).
    var slots: [BlendSlot] {
        switch self {
        case .small: return (0..<3).flatMap { r in (0..<2).map { BlendSlot(column: $0, row: r) } }
        case .medium: return (0..<3).map { BlendSlot(column: 0, row: $0) }
        }
    }
}

struct BlendSlot: Codable, Hashable, Identifiable {
    var column: Int
    var row: Int
    var id: String { "\(column)-\(row)" }

    func label(for family: BlendFamily) -> String {
        let row = ["Top", "Middle", "Bottom"][min(max(row, 0), 2)]
        return family == .medium ? "\(row) row" : "\(row) \(column == 0 ? "left" : "right")"
    }
}

struct BlendPlacement: Codable, Hashable {
    var family: BlendFamily
    var slot: BlendSlot
    var profileID: String
    var screenshotSize: PixelSize
    /// Fine-tuning in screenshot pixels (profiles can be a few px off).
    var nudgeX: Int = 0
    var nudgeY: Int = 0
    var createdAt: Date = .now

    /// Background image file in the App Group media folder.
    static func imageFileName(_ family: BlendFamily) -> String { "blend-\(family.rawValue).jpg" }
}

extension HomeScreenProfile {
    /// Widget rectangle in screenshot pixels for the redesign's sizes. Medium
    /// widgets are as wide as large ones and as tall as small ones.
    func blendRect(_ family: BlendFamily, slot: BlendSlot, nudgeX: Int = 0, nudgeY: Int = 0) -> CGRect {
        let col = min(max(slot.column, 0), columnX.count - 1)
        let row = min(max(slot.row, 0), rowY.count - 1)
        let size = family == .small ? CGSize(width: smallSide, height: smallSide) : CGSize(width: wideWidth, height: smallSide)
        let x = family == .small ? columnX[col] : columnX[0]
        let rect = CGRect(x: x + nudgeX, y: rowY[row] + nudgeY, width: Int(size.width), height: Int(size.height))
        return PixelMath.clampedIntegral(rect, within: pixelSize)
    }
}

extension SharedWidgetStore {
    private var blendConfigURL: URL { directory.appendingPathComponent("blend-config.json") }

    func blendPlacements() -> [BlendFamily: BlendPlacement] {
        guard let data = try? Data(contentsOf: blendConfigURL),
              let raw = try? JSONDecoder().decode([String: BlendPlacement].self, from: data) else { return [:] }
        var result: [BlendFamily: BlendPlacement] = [:]
        for (key, value) in raw { if let family = BlendFamily(rawValue: key), value.family == family { result[family] = value } }
        return result
    }

    /// Saves a placement and its cropped wallpaper piece.
    func saveBlend(_ placement: BlendPlacement, crop: CGImage) throws {
        guard let jpeg = SharedWidgetStore.jpegData(crop, quality: 0.92) else { throw CocoaError(.fileWriteUnknown) }
        _ = try writeMedia(jpeg, fileName: BlendPlacement.imageFileName(placement.family))
        var all = blendPlacements()
        all[placement.family] = placement
        try writeBlend(all)
    }

    func removeBlend(_ family: BlendFamily) {
        var all = blendPlacements()
        all[family] = nil
        try? writeBlend(all)
        try? FileManager.default.removeItem(at: mediaURL(BlendPlacement.imageFileName(family)))
    }

    func blendImage(_ family: BlendFamily, maxPixelSize: Int = 1100) -> CGImage? {
        guard blendPlacements()[family] != nil else { return nil }
        return mediaImage(BlendPlacement.imageFileName(family), maxPixelSize: maxPixelSize)
    }

    private func writeBlend(_ all: [BlendFamily: BlendPlacement]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let raw = Dictionary(uniqueKeysWithValues: all.map { ($0.key.rawValue, $0.value) })
        try JSONEncoder().encode(raw).write(to: blendConfigURL, options: .atomic)
    }
}
