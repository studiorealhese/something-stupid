import CoreGraphics
import Foundation

/// Home Screen widget-grid geometry for one screenshot resolution, in screenshot
/// pixels. Values for known devices are starting points measured by the
/// community for standard (non-zoomed) Display Zoom; they are *not* guaranteed
/// for every iOS version, so the setup flow always allows manual calibration.
struct HomeScreenProfile: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var pixelWidth: Int
    var pixelHeight: Int
    var scale: Int
    /// Side of a small (square) widget in pixels.
    var smallSide: Int
    /// Width of medium/large widgets in pixels.
    var wideWidth: Int
    /// Height of a large widget in pixels.
    var largeHeight: Int
    /// X origin of the left and right small-widget columns.
    var columnX: [Int]
    /// Y origin of the top, middle and bottom small-widget rows.
    var rowY: [Int]
    /// True when derived by scaling another profile rather than measured.
    var isEstimated: Bool

    var pixelSize: PixelSize { PixelSize(width: pixelWidth, height: pixelHeight) }
    var pointSize: CGSize {
        CGSize(width: CGFloat(pixelWidth) / CGFloat(scale), height: CGFloat(pixelHeight) / CGFloat(scale))
    }

    func widgetPixelSize(_ size: TVWidgetSize) -> CGSize {
        switch size {
        case .small: return CGSize(width: smallSide, height: smallSide)
        case .large: return CGSize(width: wideWidth, height: largeHeight)
        }
    }

    /// Pixel rectangle of a widget in a slot, clamped to the screenshot.
    func pixelRect(for size: TVWidgetSize, slot: GridSlot) -> CGRect {
        let col = min(max(slot.column, 0), columnX.count - 1)
        let row = min(max(slot.row, 0), rowY.count - 1)
        let origin = CGPoint(x: columnX[size == .large ? 0 : col], y: rowY[row])
        let rect = CGRect(origin: origin, size: widgetPixelSize(size))
        return PixelMath.clampedIntegral(rect, within: pixelSize)
    }

    /// Builds an estimated profile for a resolution by scaling a measured one.
    func scaled(toWidth width: Int, height: Int, scale: Int, id: String, name: String) -> HomeScreenProfile {
        let sx = Double(width) / Double(pixelWidth)
        let sy = Double(height) / Double(pixelHeight)
        func rx(_ v: Int) -> Int { Int((Double(v) * sx).rounded()) }
        func ry(_ v: Int) -> Int { Int((Double(v) * sy).rounded()) }
        let small = rx(smallSide)
        let gapY = (rowY.count > 1 ? rowY[1] - rowY[0] : smallSide) - smallSide
        return HomeScreenProfile(
            id: id, name: name, pixelWidth: width, pixelHeight: height, scale: scale,
            smallSide: small, wideWidth: rx(wideWidth),
            largeHeight: small * 2 + Int((Double(gapY) * sy).rounded()),
            columnX: columnX.map(rx), rowY: rowY.map(ry), isEstimated: true)
    }
}

enum HomeScreenProfiles {
    /// Measured profiles keyed by screenshot pixel size (portrait).
    static let measured: [HomeScreenProfile] = [
        HomeScreenProfile(id: "1290x2796", name: "iPhone 14 Pro Max / 15 Plus / 15 Pro Max / 16 Plus",
                          pixelWidth: 1290, pixelHeight: 2796, scale: 3, smallSide: 510, wideWidth: 1092, largeHeight: 1146,
                          columnX: [99, 681], rowY: [282, 918, 1554], isEstimated: false),
        HomeScreenProfile(id: "1284x2778", name: "iPhone 12 Pro Max / 13 Pro Max / 14 Plus",
                          pixelWidth: 1284, pixelHeight: 2778, scale: 3, smallSide: 510, wideWidth: 1092, largeHeight: 1146,
                          columnX: [96, 678], rowY: [246, 882, 1518], isEstimated: false),
        HomeScreenProfile(id: "1179x2556", name: "iPhone 14 Pro / 15 / 15 Pro / 16",
                          pixelWidth: 1179, pixelHeight: 2556, scale: 3, smallSide: 474, wideWidth: 1014, largeHeight: 1062,
                          columnX: [82, 622], rowY: [270, 858, 1446], isEstimated: false),
        HomeScreenProfile(id: "1170x2532", name: "iPhone 12 / 12 Pro / 13 / 13 Pro / 14",
                          pixelWidth: 1170, pixelHeight: 2532, scale: 3, smallSide: 474, wideWidth: 1014, largeHeight: 1062,
                          columnX: [78, 618], rowY: [231, 819, 1407], isEstimated: false),
        HomeScreenProfile(id: "1242x2688", name: "iPhone XS Max / 11 Pro Max",
                          pixelWidth: 1242, pixelHeight: 2688, scale: 3, smallSide: 507, wideWidth: 1080, largeHeight: 1137,
                          columnX: [81, 654], rowY: [228, 858, 1488], isEstimated: false),
        HomeScreenProfile(id: "1125x2436", name: "iPhone X / XS / 11 Pro",
                          pixelWidth: 1125, pixelHeight: 2436, scale: 3, smallSide: 465, wideWidth: 987, largeHeight: 1035,
                          columnX: [69, 591], rowY: [213, 783, 1353], isEstimated: false),
        HomeScreenProfile(id: "1080x2340", name: "iPhone 12 mini / 13 mini",
                          pixelWidth: 1080, pixelHeight: 2340, scale: 3, smallSide: 436, wideWidth: 936, largeHeight: 980,
                          columnX: [72, 570], rowY: [212, 756, 1300], isEstimated: false),
        HomeScreenProfile(id: "828x1792", name: "iPhone XR / 11",
                          pixelWidth: 828, pixelHeight: 1792, scale: 2, smallSide: 338, wideWidth: 720, largeHeight: 758,
                          columnX: [54, 436], rowY: [160, 580, 1000], isEstimated: false),
        HomeScreenProfile(id: "750x1334", name: "iPhone SE (2nd/3rd gen) / 8",
                          pixelWidth: 750, pixelHeight: 1334, scale: 2, smallSide: 296, wideWidth: 642, largeHeight: 648,
                          columnX: [54, 400], rowY: [60, 412, 764], isEstimated: false),
    ]

    /// Newer resolutions without measured data: estimated from the closest profile.
    static let estimated: [HomeScreenProfile] = [
        measured[2].scaled(toWidth: 1206, height: 2622, scale: 3, id: "1206x2622",
                           name: "iPhone 16 Pro / 17 / 17 Pro (estimated)"),
        measured[0].scaled(toWidth: 1320, height: 2868, scale: 3, id: "1320x2868",
                           name: "iPhone 16 Pro Max / 17 Pro Max (estimated)"),
        measured[0].scaled(toWidth: 1260, height: 2736, scale: 3, id: "1260x2736",
                           name: "iPhone Air (estimated)"),
    ]

    static var all: [HomeScreenProfile] { measured + estimated }

    static func profile(id: String) -> HomeScreenProfile? {
        all.first { $0.id == id }
    }

    /// Picks a profile for a screenshot. Exact pixel matches win; otherwise an
    /// estimated profile is derived from the profile with the closest aspect ratio.
    static func suggestedProfile(for size: PixelSize) -> HomeScreenProfile {
        if let exact = all.first(where: { $0.pixelWidth == size.width && $0.pixelHeight == size.height }) {
            return exact
        }
        let aspect = Double(size.height) / Double(max(size.width, 1))
        let base = measured.min { a, b in
            abs(Double(a.pixelHeight) / Double(a.pixelWidth) - aspect) < abs(Double(b.pixelHeight) / Double(b.pixelWidth) - aspect)
        } ?? measured[0]
        let scale = size.width >= 1000 ? 3 : 2
        return base.scaled(toWidth: size.width, height: size.height, scale: scale,
                           id: "custom-\(size.width)x\(size.height)",
                           name: "Custom \(size.width) × \(size.height) (estimated)")
    }
}

/// Result of inspecting an imported screenshot.
struct ScreenshotAssessment: Equatable {
    enum Issue: Equatable {
        case landscape
        case tooSmall
        case unusualAspect
        case doesNotMatchThisDevice
        case displayZoomLikely
        case estimatedProfile
    }

    var pixelSize: PixelSize
    var issues: [Issue]
    var isBlocking: Bool { issues.contains(.landscape) || issues.contains(.tooSmall) }

    /// - Parameters:
    ///   - deviceNativePixels: `UIScreen.nativeBounds.size` (portrait pixels).
    ///   - deviceLogicalPixels: `UIScreen.bounds.size × scale` – differs from the
    ///     native size when Display Zoom is enabled.
    static func assess(_ size: PixelSize, deviceNativePixels: CGSize?, deviceLogicalPixels: CGSize?, profile: HomeScreenProfile) -> ScreenshotAssessment {
        var issues: [Issue] = []
        if size.width > size.height { issues.append(.landscape) }
        if min(size.width, size.height) < 640 { issues.append(.tooSmall) }
        let aspect = Double(max(size.width, size.height)) / Double(max(min(size.width, size.height), 1))
        if !issues.contains(.landscape), aspect < 1.70 || aspect > 2.30 { issues.append(.unusualAspect) }
        if let native = deviceNativePixels {
            let nw = Int(min(native.width, native.height).rounded()), nh = Int(max(native.width, native.height).rounded())
            if nw != size.width || nh != size.height { issues.append(.doesNotMatchThisDevice) }
            if let logical = deviceLogicalPixels {
                let lw = Int(min(logical.width, logical.height).rounded())
                if abs(lw - nw) > 2 { issues.append(.displayZoomLikely) }
            }
        }
        if profile.isEstimated { issues.append(.estimatedProfile) }
        return ScreenshotAssessment(pixelSize: size, issues: issues)
    }
}
