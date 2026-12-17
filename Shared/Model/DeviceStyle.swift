import CoreGraphics
import SwiftUI

/// The object on the stage and in the widget. `glossy` is the V3 pearl CRT
/// (default), `studio` the fully recolourable layered TV with three drawers,
/// and the rest are the Dreamy illustrated consoles. Raster devices are drawn
/// into the same 1200 × 1200 canvas, so stickers keep working everywhere.
enum DeviceID: String, Codable, CaseIterable, Identifiable {
    case glossy, crt, arcade, handheld, flip, pager, music, studio

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .glossy: return "Pearl TV"
        case .studio: return "Studio TV"
        case .crt: return "Little CRT"
        case .arcade: return "Pocket Arcade"
        case .handheld: return "Bubble Handheld"
        case .flip: return "Flip Phone"
        case .pager: return "Pocket Messenger"
        case .music: return "Music Console"
        }
    }

    var subtitle: String {
        switch self {
        case .glossy: return "Glossy pearl CRT with a drawer"
        case .studio: return "Every colour, five shapes, three drawers"
        case .crt: return "Illustrated mini TV"
        case .arcade: return "Big screen, D-pad"
        case .handheld: return "Wide screen, jewel buttons"
        case .flip: return "Y2K flip phone"
        case .pager: return "Pocket messenger"
        case .music: return "Wide music display"
        }
    }

    /// True for the single-image devices (everything but the layered TV).
    var isRaster: Bool { self != .studio }
    /// The layered TV has its own drawers; the glossy TV has one in its art;
    /// the consoles sit on a small native drawer.
    var hasArtDrawer: Bool { self == .glossy }

    var assetName: String {
        switch self {
        case .glossy: return "device_glossy_closed"
        case .studio: return "shape_preview_classic"
        default: return "device_\(rawValue)"
        }
    }

    /// Image used in the widget (the glossy TV has a drawer-less render).
    var widgetAssetName: String { self == .glossy ? "device_glossy_widget" : assetName }
    var openAssetName: String? { self == .glossy ? "device_glossy_open" : nil }
    /// Soft mask of the light shell (Dreamy pack). Colours multiply through it.
    var tintMaskName: String? {
        switch self {
        case .glossy, .studio: return nil
        default: return "device_\(rawValue)_tint"
        }
    }

    /// Source image size in pixels.
    var pixelSize: CGSize {
        switch self {
        case .glossy: return CGSize(width: 1199, height: 1312)
        case .crt, .pager: return CGSize(width: 1312, height: 1199)
        case .arcade: return CGSize(width: 1086, height: 1448)
        case .handheld: return CGSize(width: 1536, height: 1024)
        case .flip: return CGSize(width: 1024, height: 1536)
        case .music: return CGSize(width: 1774, height: 887)
        case .studio: return TVCanvasSpec.canvasSize
        }
    }

    /// Opaque part of the art in source pixels (x, y, w, h).
    fileprivate var alphaBounds: CGRect {
        switch self {
        case .glossy: return CGRect(x: 178, y: 50, width: 840, height: 1200)
        case .crt: return CGRect(x: 126, y: 30, width: 1170 - 126, height: 1176)
        case .arcade: return CGRect(x: 56, y: 13, width: 1026, height: 1434)
        case .handheld: return CGRect(x: 15, y: 39, width: 1520, height: 988 - 39)
        case .pager: return CGRect(x: 143, y: 21, width: 1150 - 143, height: 1186 - 21)
        case .flip: return CGRect(x: 189, y: 9, width: 830 - 189, height: 1527 - 9)
        case .music: return CGRect(x: 22, y: 24, width: 1750 - 22, height: 860 - 24)
        case .studio: return CGRect(origin: .zero, size: TVCanvasSpec.canvasSize)
        }
    }

    /// Rounded screen clip in source pixels (`screen_clip.svg`) and its corner radius.
    fileprivate var screenClip: (rect: CGRect, radius: CGFloat)? {
        switch self {
        case .crt: return (CGRect(x: 276, y: 327, width: 742, height: 590), 73)
        case .arcade: return (CGRect(x: 148, y: 139, width: 783, height: 775), 96)
        case .handheld: return (CGRect(x: 163, y: 170, width: 1206, height: 495), 61)
        case .pager: return (CGRect(x: 271, y: 289, width: 745, height: 635), 79)
        case .flip: return (CGRect(x: 245, y: 145, width: 531, height: 575), 66)
        case .music: return (CGRect(x: 276, y: 220, width: 1214, height: 338), 42)
        case .glossy, .studio: return nil
        }
    }

    /// Order shown in "Choose your console".
    static let pickerOrder: [DeviceID] = [.glossy, .crt, .arcade, .handheld, .flip, .pager, .music, .studio]
}

/// Where one device's art, screen, drawer and widget crop sit in the canvas.
struct DeviceGeometry: Equatable {
    enum Variant { case stage, widget }

    let device: DeviceID
    let variant: Variant
    /// Where the art image is drawn (canvas units). Zero for the layered TV.
    let artRect: CGRect
    /// Bounding box of the screen (canvas units).
    let screenRect: CGRect
    /// Glossy drawer front, tappable (canvas units).
    let drawerRect: CGRect?
    /// Native drawer drawn under a console (canvas units).
    let nativeDrawerRect: CGRect?
    /// Channel knob on the glossy TV (canvas units).
    let knobRect: CGRect?
    /// Part of the canvas the widget shows (raster devices: same for both sizes).
    let rasterWidgetRegion: CGRect?

    var assetName: String { variant == .widget ? device.widgetAssetName : device.assetName }
    var pixelScale: CGFloat { artRect.width / device.pixelSize.width }

    /// Screen content is laid out this wide (screen points) and scaled up.
    static let designWidth: CGFloat = TVCanvasSpec.screenDesignSize.width

    var screenDesignSize: CGSize {
        if !device.isRaster { return TVCanvasSpec.screenDesignSize }
        return CGSize(width: Self.designWidth, height: Self.designWidth * screenRect.height / max(screenRect.width, 1))
    }

    var screenContentScale: CGFloat { screenRect.width / screenDesignSize.width }

    func widgetRegion(for size: TVWidgetSize) -> CGRect {
        rasterWidgetRegion ?? TVCanvasSpec.widgetRegion(for: size)
    }

    /// Converts a point in source pixels into canvas units.
    func canvasPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: artRect.minX + x * pixelScale, y: artRect.minY + y * pixelScale)
    }

    func canvasRect(_ r: CGRect) -> CGRect {
        let o = canvasPoint(r.minX, r.minY)
        return CGRect(x: o.x, y: o.y, width: r.width * pixelScale, height: r.height * pixelScale)
    }

    static func stage(_ device: DeviceID) -> DeviceGeometry { make(device, variant: .stage) }
    static func widget(_ device: DeviceID) -> DeviceGeometry { make(device, variant: .widget) }

    private static func make(_ device: DeviceID, variant: Variant) -> DeviceGeometry {
        let canvas = CGRect(origin: .zero, size: TVCanvasSpec.canvasSize)
        if device == .studio {
            return DeviceGeometry(device: device, variant: variant, artRect: .zero, screenRect: TVCanvasSpec.screenBounds,
                                  drawerRect: nil, nativeDrawerRect: nil, knobRect: nil, rasterWidgetRegion: nil)
        }
        // Consoles leave room for a native drawer on the stage.
        // Consoles leave room for a native drawer; the widget uses the same
        // placement so stickers line up in both.
        let box = device == .glossy ? canvas : CGRect(x: 60, y: 10, width: 1080, height: 900)
        let art = fit(device.pixelSize, in: box)
        let k = art.width / device.pixelSize.width
        func map(_ r: CGRect) -> CGRect {
            CGRect(x: art.minX + r.minX * k, y: art.minY + r.minY * k, width: r.width * k, height: r.height * k)
        }
        let screen: CGRect
        if let clip = device.screenClip {
            screen = map(clip.rect)
        } else {
            screen = map(GlossyScreenPath.bounds(widget: variant == .widget))
        }
        var drawer: CGRect?
        var knob: CGRect?
        var nativeDrawer: CGRect?
        if device == .glossy && variant == .stage {
            drawer = map(CGRect(x: 305, y: 1072, width: 588, height: 112))
            knob = map(CGRect(x: 522, y: 878, width: 152, height: 152))
        } else if variant == .stage {
            let bottom = map(device.alphaBounds).maxY
            nativeDrawer = CGRect(x: 330, y: min(bottom + 40, 1020), width: 540, height: 130)
        }
        // The glossy widget render (no drawer) has its own bounds.
        let a = map(device == .glossy && variant == .widget ? CGRect(x: 122, y: 48, width: 942, height: 1178) : device.alphaBounds)
        let pad = max(a.width, a.height) * 0.03
        let region = a.insetBy(dx: -pad, dy: -pad).intersection(canvas)
        return DeviceGeometry(device: device, variant: variant, artRect: art, screenRect: screen,
                              drawerRect: drawer, nativeDrawerRect: nativeDrawer, knobRect: knob,
                              rasterWidgetRegion: variant == .widget ? region : nil)
    }

    /// Aspect-fits `size` into `box`, centred.
    static func fit(_ size: CGSize, in box: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return box }
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
    }

    /// The screen outline in canvas units, shifted so `origin` is (0, 0) and scaled by `scale`.
    func screenPath(scale k: CGFloat, origin: CGPoint) -> Path {
        switch device {
        case .studio:
            return ScreenMaskPath.path(scale: k, origin: origin)
        case .glossy:
            return GlossyScreenPath.path(widget: variant == .widget) { x, y in
                let p = canvasPoint(x, y)
                return CGPoint(x: (p.x - origin.x) * k, y: (p.y - origin.y) * k)
            }
        default:
            let r = screenRect.offsetBy(dx: -origin.x, dy: -origin.y)
            let radius = (device.screenClip?.radius ?? 40) * pixelScale
            return Path(roundedRect: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k),
                        cornerRadius: radius * k, style: .continuous)
        }
    }
}

/// Clip for content laid out over exactly the device's screen rect.
struct DeviceScreenShape: Shape {
    var geometry: DeviceGeometry
    var scale: CGFloat

    func path(in rect: CGRect) -> Path {
        geometry.screenPath(scale: scale, origin: geometry.screenRect.origin)
    }
}

/// The curved glass of the V3 glossy TV (`tv_closed_display_mask.svg`,
/// `tv_widget_display_mask.svg`), in source pixels.
enum GlossyScreenPath {
    static func bounds(widget: Bool) -> CGRect {
        widget ? CGRect(x: 282, y: 393, width: 634, height: 504) : CGRect(x: 325, y: 359, width: 550, height: 445)
    }

    static func path(widget: Bool, map: (CGFloat, CGFloat) -> CGPoint) -> Path {
        var p = Path()
        if widget {
            // M282 530 Q290 426 413 413 Q600 393 787 413 Q905 426 916 530 L905 783
            // Q895 868 779 883 Q600 897 421 883 Q301 868 292 783 Z
            p.move(to: map(282, 530))
            p.addQuadCurve(to: map(413, 413), control: map(290, 426))
            p.addQuadCurve(to: map(787, 413), control: map(600, 393))
            p.addQuadCurve(to: map(916, 530), control: map(905, 426))
            p.addLine(to: map(905, 783))
            p.addQuadCurve(to: map(779, 883), control: map(895, 868))
            p.addQuadCurve(to: map(421, 883), control: map(600, 897))
            p.addQuadCurve(to: map(292, 783), control: map(301, 868))
        } else {
            // M325 495 Q330 392 448 376 Q600 359 751 376 Q864 392 875 495 L863 711
            // Q857 782 753 791 Q600 804 449 791 Q343 782 337 711 Z
            p.move(to: map(325, 495))
            p.addQuadCurve(to: map(448, 376), control: map(330, 392))
            p.addQuadCurve(to: map(751, 376), control: map(600, 359))
            p.addQuadCurve(to: map(875, 495), control: map(864, 392))
            p.addLine(to: map(863, 711))
            p.addQuadCurve(to: map(753, 791), control: map(857, 782))
            p.addQuadCurve(to: map(449, 791), control: map(600, 804))
            p.addQuadCurve(to: map(337, 711), control: map(343, 782))
        }
        p.closeSubpath()
        return p
    }
}
