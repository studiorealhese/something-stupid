import CoreGraphics
import Foundation

/// Extensible description of how the television is dressed. Phase 1 ships the
/// plain grayscale default with no decorations; later phases add stickers,
/// notes and colours here without touching the rendering stack.
struct TVAppearance: Codable, Hashable {
    /// Free-positioned items layered over the TV, drawn in ascending `zIndex`.
    var decorations: [TVDecoration] = []
    /// Reserved for a future colour/theme system (Settings). Unused in v0.1.
    var themeID: String = "grayscale"

    static let `default` = TVAppearance()
}

/// A sticker, note or accessory placed in the shared 800 × 900 canvas.
struct TVDecoration: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case sticker
        case note
        case accessory
    }

    var id: UUID = UUID()
    var kind: Kind
    /// Asset catalog image name (transparent PNG).
    var assetName: String
    /// Centre in canvas coordinates (0…800, 0…900).
    var center: CGPoint
    /// Size in canvas points before `scale`.
    var size: CGSize
    var rotationDegrees: Double = 0
    var scale: Double = 1
    var zIndex: Double = 0
    /// When true the item is clipped to the screen mask (e.g. screen stickers).
    var clipsToScreen: Bool = false
}
