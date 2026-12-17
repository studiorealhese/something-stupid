import CoreGraphics
import Foundation
import SwiftUI

/// An sRGB colour that survives JSON (SwiftUI `Color` is not Codable).
struct TVColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = Self.unit(red); self.green = Self.unit(green); self.blue = Self.unit(blue)
    }

    init(white: Double) { self.init(red: white, green: white, blue: white) }

    /// `0xRRGGBB`
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(_ color: Color) {
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b))
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    /// Relative luminance (WCAG), used to pick readable text colours.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
    }

    var isDark: Bool { luminance < 0.4 }

    static let white = TVColor(white: 1)
    static let ink = TVColor(hex: 0x171717)
    static let paper = TVColor(hex: 0xFAFAFA)
    static let silver = TVColor(hex: 0xDDDDDD)

    private static func unit(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 1 }
}

/// Tileable patterns from `14_backgrounds` (Shared/Art.xcassets, 256 × 256 pt).
enum TVPatternID: String, Codable, CaseIterable, Identifiable {
    case dots, checker, stripes, grid, stars, white, charcoal

    var id: String { rawValue }
    var assetName: String { "pattern_\(rawValue)" }

    var displayName: String {
        switch self {
        case .dots: return "Dots"
        case .checker: return "Checker"
        case .stripes: return "Stripes"
        case .grid: return "Grid"
        case .stars: return "Stars"
        case .white: return "White"
        case .charcoal: return "Charcoal"
        }
    }

    var isDark: Bool { self == .charcoal }
    /// Patterns that make sense layered over the TV body (plain fills do not).
    static let bodyPatterns: [TVPatternID] = [.dots, .checker, .stripes, .grid, .stars]
}

/// TV body silhouettes from `02_tv_core/shapes`. All share the same screen.
enum TVShapeID: String, Codable, CaseIterable, Identifiable {
    case classic, bubble, boxy, cat, oval

    var id: String { rawValue }
    var shellAssetName: String { "shell_\(rawValue)" }
    var previewAssetName: String { "shape_preview_\(rawValue)" }

    var displayName: String {
        switch self {
        case .classic: return "Classic"
        case .bubble: return "Bubble"
        case .boxy: return "Boxy"
        case .cat: return "Kitty"
        case .oval: return "Oval"
        }
    }
}

/// How the television is dressed. Colours multiply the grayscale artwork, so
/// black outlines stay black and white fills take the colour.
struct TVAppearance: Codable, Hashable {
    var bodyColor: TVColor = .white
    var cabinetColor: TVColor = .white
    /// Screen glass colour while the TV is on and no background is chosen.
    var screenColor: TVColor = TVColor(hex: 0xF2F2F2)
    var bodyPattern: TVPatternID?
    /// Free-positioned items layered over the TV, drawn in ascending `zIndex`.
    var decorations: [TVDecoration] = []
    var themeID: String = "grayscale"
    var shape: TVShapeID = .classic
    var showsAntenna: Bool = false
    /// Which device is on the stage (V3 glossy pearl TV by default).
    var device: DeviceID = .glossy
    /// 2 = 1200 × 1200 canvas (v2 artwork). Older saves are migrated on load.
    var canvasVersion: Int = 2

    static let `default` = TVAppearance()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bodyColor = try c.decodeIfPresent(TVColor.self, forKey: .bodyColor) ?? .white
        cabinetColor = try c.decodeIfPresent(TVColor.self, forKey: .cabinetColor) ?? .white
        screenColor = try c.decodeIfPresent(TVColor.self, forKey: .screenColor) ?? TVColor(hex: 0xF2F2F2)
        bodyPattern = try c.decodeIfPresent(TVPatternID.self, forKey: .bodyPattern)
        decorations = try c.decodeIfPresent([TVDecoration].self, forKey: .decorations) ?? []
        themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? "grayscale"
        shape = (try? c.decodeIfPresent(TVShapeID.self, forKey: .shape)) ?? .classic
        showsAntenna = try c.decodeIfPresent(Bool.self, forKey: .showsAntenna) ?? false
        device = (try? c.decodeIfPresent(DeviceID.self, forKey: .device)) ?? .glossy
        let version = try c.decodeIfPresent(Int.self, forKey: .canvasVersion) ?? 1
        if version < 2 {
            decorations = decorations.map { d in
                var m = d
                m.center = TVCanvasSpec.migrateV1(d.center)
                m.size = CGSize(width: d.size.width * TVCanvasSpec.v1Scale, height: d.size.height * TVCanvasSpec.v1Scale)
                return m.sanitized()
            }
        }
        canvasVersion = 2
    }

    /// Body colour presets offered in the studio (the first is the default).
    static let bodyPresets: [TVColor] = [
        .white, TVColor(hex: 0xDDDDDD), TVColor(hex: 0xA8A8A8), TVColor(hex: 0x555555), TVColor(hex: 0x2A2A2A),
        TVColor(hex: 0xF6C9C9), TVColor(hex: 0xF9E3A6), TVColor(hex: 0xC8E6C9),
        TVColor(hex: 0xBFD7F2), TVColor(hex: 0xD9C8F0), TVColor(hex: 0xF7D3B5),
    ]

    static let screenPresets: [TVColor] = [
        TVColor(hex: 0xF2F2F2), TVColor(hex: 0xDDDDDD), TVColor(hex: 0x222222),
        TVColor(hex: 0x1E2A22), TVColor(hex: 0x1B2233), TVColor(hex: 0xF3E9D2),
    ]
}

/// A sticker or accessory placed in the shared 1200 × 1200 canvas. Placement is
/// kept apart from ownership: `itemID` points at an inventory item, which says
/// who owns it and where it came from.
struct TVDecoration: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case sticker
        case note
        case accessory
    }

    var id: UUID = UUID()
    var kind: Kind
    /// Asset catalog image name for built-in stickers (transparent PNG).
    var assetName: String
    /// Centre in canvas coordinates (0…1200, 0…1200).
    var center: CGPoint
    /// Size in canvas points before `scale`.
    var size: CGSize
    var rotationDegrees: Double = 0
    var scale: Double = 1
    var zIndex: Double = 0
    /// When true the item is clipped to the screen mask (e.g. screen stickers).
    var clipsToScreen: Bool = false
    /// Inventory item this placement shows (nil for legacy items).
    var itemID: String?
    /// File name of a custom sticker image in the media folder.
    var customImageFileName: String?

    static let scaleRange: ClosedRange<Double> = 0.3...3.0

    /// Keeps the decoration inside the canvas with a sane size.
    func sanitized() -> TVDecoration {
        var copy = self
        let c = TVCanvasSpec.canvasSize
        copy.center = CGPoint(x: min(max(center.x.isFinite ? center.x : c.width / 2, 0), c.width),
                              y: min(max(center.y.isFinite ? center.y : c.height / 2, 0), c.height))
        copy.scale = scale.isFinite ? min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound) : 1
        copy.rotationDegrees = rotationDegrees.isFinite ? rotationDegrees.truncatingRemainder(dividingBy: 360) : 0
        return copy
    }
}
