import CoreGraphics

/// The shared 1200 × 1200 coordinate system from `Design/v2/layer_manifest.json`.
/// Every layer PNG is 1200 × 1200 px and registered at 1×, so each image is
/// exactly `canvasSize` points and all layers line up 1:1.
enum TVCanvasSpec {
    static let canvasSize = CGSize(width: 1200, height: 1200)

    /// Raster layer asset names (Layers.xcassets). Drawer fronts are drawn in
    /// SwiftUI from the same SVG geometry so they can animate open.
    enum Layer: String, CaseIterable, Identifiable {
        case antenna = "tv_antenna"
        case cabinet = "tv_cabinet"
        case legs = "tv_legs_stand"
        case bezel = "tv_bezel"
        case screen = "tv_screen"
        case controls = "tv_controls"
        case reflection = "tv_reflection"
        case screenMask = "tv_screen_mask"

        var id: String { rawValue }
    }

    /// Bounding box of `12_screen_mask.svg` (x, y, w, h).
    static let screenBounds = CGRect(x: 326, y: 340, width: 544, height: 380)

    /// Screen content is designed at this size (screen points) and scaled up to
    /// `screenBounds`, so text sizes stay the same across artwork revisions.
    static let screenDesignSize = CGSize(width: 388.6, height: 271.4)
    static var screenContentScale: CGFloat { screenBounds.width / screenDesignSize.width }

    /// Closed drawer fronts from `07_drawer_left`, `09_drawer_center`, `08_drawer_right`.
    static let drawerLeftRect = CGRect(x: 148, y: 925, width: 190, height: 181)
    static let drawerCenterRect = CGRect(x: 353, y: 925, width: 494, height: 181)
    static let drawerRightRect = CGRect(x: 862, y: 925, width: 190, height: 181)

    /// The four "channel" dots and the three "power" bars in `06_controls.svg`.
    static let channelDotsCenter = CGPoint(x: 577, y: 780)
    static let channelDotsHitSize = CGSize(width: 150, height: 56)
    static let powerBarsCenter = CGPoint(x: 858, y: 779)
    static let powerBarsHitSize = CGSize(width: 96, height: 56)

    /// Ink colour and stroke used by every SVG master.
    static let inkGray: CGFloat = 0x11 / 255.0
    static let strokeWidth: CGFloat = 10

    /// Part of the canvas each widget size shows, matching the precomposed
    /// `WidgetTVSmall` (TV only, 820 × 730 px) and `WidgetTVLarge`
    /// (TV + cabinet, 1024 × 1050 px) artwork exactly.
    static func widgetRegion(for size: TVWidgetSize) -> CGRect {
        switch size {
        case .small: return CGRect(x: 190, y: 135, width: 820, height: 730)
        case .large: return CGRect(x: 88, y: 135, width: 1024, height: 1050)
        }
    }

    /// Scale factor that fits the canvas into `size` without distortion.
    static func fitScale(in size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 0 }
        return min(size.width / canvasSize.width, size.height / canvasSize.height)
    }

    /// Maps a point from the v1 800 × 900 canvas (saved stickers) into this one,
    /// keeping it in the same place relative to the screen.
    static func migrateV1(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - 358) * v1Scale + screenBounds.midX, y: (p.y - 388.5) * v1Scale + screenBounds.midY)
    }
    static let v1Scale: CGFloat = 1.45
}

/// The three cabinet drawers. Raw values are stable ids (`drawer.N` in UI tests).
enum DrawerID: Int, CaseIterable, Identifiable, Codable {
    /// Heart drawer in the middle: letters.
    case center = 0
    /// Left drawer: gifts.
    case left = 1
    /// Right drawer: stickers.
    case right = 2

    var id: Int { rawValue }

    /// Left-to-right order on the cabinet.
    static let visualOrder: [DrawerID] = [.left, .center, .right]

    var closedRect: CGRect {
        switch self {
        case .left: return TVCanvasSpec.drawerLeftRect
        case .center: return TVCanvasSpec.drawerCenterRect
        case .right: return TVCanvasSpec.drawerRightRect
        }
    }

    var accessibilityName: String {
        switch self {
        case .left: return "Left drawer"
        case .center: return "Heart drawer"
        case .right: return "Right drawer"
        }
    }
}
