import CoreGraphics

/// The shared 800 × 900 logical coordinate system from `Design/layer_manifest.json`.
/// Every layer PNG is 1600 × 1800 (2×) and is registered in the asset catalog as @2x,
/// so each image is exactly `canvasSize` points and all layers line up 1:1.
enum TVCanvasSpec {
    static let canvasSize = CGSize(width: 800, height: 900)
    static let pngScale: CGFloat = 2

    /// Layer asset names in back-to-front order (manifest order).
    enum Layer: String, CaseIterable, Identifiable {
        case antenna = "01_antenna"
        case cabinet = "02_cabinet"
        case shell = "03_tv_shell"
        case bezel = "04_screen_bezel"
        case screen = "05_screen"
        case controls = "06_controls"
        case drawerTopLeft = "07_drawer_tl"
        case drawerTopRight = "08_drawer_tr"
        case drawerBottomLeft = "09_drawer_bl"
        case drawerBottomRight = "10_drawer_br"
        case screenMask = "12_screen_mask"
        case decorationOverlay = "13_decoration_overlay"

        var id: String { rawValue }
    }

    /// `screen_bounds` from the manifest (x, y, w, h).
    static let screenBounds = CGRect(x: 173, y: 245, width: 370, height: 287)

    /// `drawer_hit_rects` from the manifest, in TL, TR, BL, BR order.
    static let drawerRects: [CGRect] = [
        CGRect(x: 70, y: 705, width: 328, height: 63),
        CGRect(x: 402, y: 705, width: 328, height: 63),
        CGRect(x: 70, y: 777, width: 328, height: 63),
        CGRect(x: 402, y: 777, width: 328, height: 63),
    ]

    /// Control positions measured from `06_controls.svg`.
    static let knobCenter = CGPoint(x: 621, y: 403)
    static let knobRadius: CGFloat = 27
    static let powerCenter = CGPoint(x: 621, y: 479)
    static let powerRadius: CGFloat = 20

    /// Ink colour and stroke used by every SVG master.
    static let inkGray: CGFloat = 0x17 / 255.0
    static let strokeWidth: CGFloat = 5

    /// Part of the canvas each widget size shows, matching the precomposed
    /// `WidgetTVSmall` (antenna + TV, 888 × 930 px) and `WidgetTVLarge`
    /// (TV + cabinet, 1050 × 1297 px) artwork exactly.
    static func widgetRegion(for size: TVWidgetSize) -> CGRect {
        switch size {
        case .small: return CGRect(x: 106, y: 22, width: 588, height: 616)
        case .large: return CGRect(x: 52, y: 22, width: 696, height: 860)
        }
    }

    /// Scale factor that fits the canvas into `size` without distortion.
    static func fitScale(in size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 0 }
        return min(size.width / canvasSize.width, size.height / canvasSize.height)
    }
}

/// The four cabinet drawers.
enum DrawerID: Int, CaseIterable, Identifiable, Codable {
    case topLeft = 0, topRight, bottomLeft, bottomRight

    var id: Int { rawValue }

    var layer: TVCanvasSpec.Layer {
        switch self {
        case .topLeft: return .drawerTopLeft
        case .topRight: return .drawerTopRight
        case .bottomLeft: return .drawerBottomLeft
        case .bottomRight: return .drawerBottomRight
        }
    }

    var closedRect: CGRect { TVCanvasSpec.drawerRects[rawValue] }

    var accessibilityName: String {
        switch self {
        case .topLeft: return "Top left drawer"
        case .topRight: return "Top right drawer"
        case .bottomLeft: return "Bottom left drawer"
        case .bottomRight: return "Bottom right drawer"
        }
    }
}
