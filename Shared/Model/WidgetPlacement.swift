import CoreGraphics
import Foundation

/// Widget sizes offered by RetroTV. Small = TV only, Large = TV + cabinet.
/// (Medium is optional in the brief and intentionally not offered yet.)
enum TVWidgetSize: String, Codable, CaseIterable, Identifiable, Hashable {
    case small
    case large

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .large: return "Large"
        }
    }

    var detail: String {
        switch self {
        case .small: return "2 × 2 icons · TV only"
        case .large: return "4 × 4 icons · TV and cabinet"
        }
    }

    /// Precomposed transparent artwork in `Shared/Art.xcassets`.
    var tvAssetName: String {
        switch self {
        case .small: return "WidgetTVSmall"
        case .large: return "WidgetTVLarge"
        }
    }

    /// Pixel size of `tvAssetName` (width / height), used for layout math.
    var tvAssetAspect: CGFloat {
        switch self {
        case .small: return 888.0 / 930.0
        case .large: return 1050.0 / 1297.0
        }
    }

    /// Default height of the TV as a fraction of the widget height.
    var defaultTVScale: CGFloat {
        switch self {
        case .small: return 0.90
        case .large: return 0.94
        }
    }
}

/// A slot in the Home Screen widget grid (column/row in *widget* units:
/// small widgets have 2 columns × 3 rows, large widgets 1 column × 2 rows).
struct GridSlot: Codable, Hashable, Identifiable {
    var column: Int
    var row: Int

    var id: String { "\(column)-\(row)" }

    static func slots(for size: TVWidgetSize) -> [GridSlot] {
        switch size {
        case .small:
            return (0..<3).flatMap { row in (0..<2).map { GridSlot(column: $0, row: row) } }
        case .large:
            return [GridSlot(column: 0, row: 0), GridSlot(column: 0, row: 1)]
        }
    }

    func label(for size: TVWidgetSize) -> String {
        let rowName = ["Top", "Middle", "Bottom"][min(max(row, 0), 2)]
        switch size {
        case .small: return "\(rowName) \(column == 0 ? "left" : "right")"
        case .large: return row == 0 ? "Top half" : "Lower half"
        }
    }
}

/// A rectangle expressed as fractions (0…1) of an image's pixel size.
struct NormalizedRect: Codable, Hashable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    init(pixelRect: CGRect, in imageSize: PixelSize) {
        let w = Double(max(imageSize.width, 1)), h = Double(max(imageSize.height, 1))
        x = Double(pixelRect.minX) / w
        y = Double(pixelRect.minY) / h
        width = Double(pixelRect.width) / w
        height = Double(pixelRect.height) / h
    }

    /// Converts back to an integral pixel rectangle clamped inside the image.
    func pixelRect(in imageSize: PixelSize) -> CGRect {
        let w = Double(imageSize.width), h = Double(imageSize.height)
        let raw = CGRect(x: x * w, y: y * h, width: width * w, height: height * h)
        return PixelMath.clampedIntegral(raw, within: imageSize)
    }

    var isValid: Bool {
        [x, y, width, height].allSatisfy { $0.isFinite }
            && width > 0 && height > 0
            && x >= -1e-9 && y >= -1e-9
            && x + width <= 1 + 1e-9 && y + height <= 1 + 1e-9
    }
}

struct PixelSize: Codable, Hashable {
    var width: Int
    var height: Int

    var cgSize: CGSize { CGSize(width: width, height: height) }
    var isPortrait: Bool { height > width }
    var bounds: CGRect { CGRect(origin: .zero, size: cgSize) }
}

enum PixelMath {
    /// Rounds a rectangle to whole pixels and moves/shrinks it so it lies fully
    /// inside the image. Never returns an empty rectangle for a non-empty image.
    static func clampedIntegral(_ rect: CGRect, within size: PixelSize) -> CGRect {
        let maxW = CGFloat(max(size.width, 1)), maxH = CGFloat(max(size.height, 1))
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        var w = min(max(rect.width.rounded(), 1), maxW)
        var h = min(max(rect.height.rounded(), 1), maxH)
        var x = rect.minX.rounded()
        var y = rect.minY.rounded()
        x = min(max(x, 0), maxW - w)
        y = min(max(y, 0), maxH - h)
        w = min(w, maxW - x)
        h = min(h, maxH - y)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Everything the widget needs, saved as JSON in the App Group container.
struct WidgetPlacementConfig: Codable, Hashable {
    static let currentVersion = 1

    var version: Int = WidgetPlacementConfig.currentVersion
    var size: TVWidgetSize
    var profileID: String
    var slot: GridSlot
    var screenshotPixelSize: PixelSize
    /// Crop in normalized screenshot coordinates (after orientation is applied).
    var cropRect: NormalizedRect
    /// Pixel size of the saved background PNG.
    var cropPixelSize: PixelSize
    /// TV height as a fraction of widget height.
    var tvScale: Double
    /// TV centre offset as a fraction of widget width / height.
    var tvOffsetX: Double
    var tvOffsetY: Double
    var backgroundFileName: String
    var updatedAt: Date

    static let tvScaleRange: ClosedRange<Double> = 0.40...1.10
    static let tvOffsetRange: ClosedRange<Double> = -0.30...0.30

    /// Returns a copy with alignment values forced into their valid ranges.
    func sanitized() -> WidgetPlacementConfig {
        var copy = self
        copy.tvScale = tvScale.isFinite ? min(max(tvScale, Self.tvScaleRange.lowerBound), Self.tvScaleRange.upperBound) : Double(size.defaultTVScale)
        copy.tvOffsetX = tvOffsetX.isFinite ? min(max(tvOffsetX, Self.tvOffsetRange.lowerBound), Self.tvOffsetRange.upperBound) : 0
        copy.tvOffsetY = tvOffsetY.isFinite ? min(max(tvOffsetY, Self.tvOffsetRange.lowerBound), Self.tvOffsetRange.upperBound) : 0
        return copy
    }
}
