import CoreGraphics
import UIKit
import XCTest
@testable import RetroTV

final class CanvasAndDrawerTests: XCTestCase {
    func testFitScalePreservesAspect() {
        // The canvas is 1200 × 1200: the shorter side decides.
        XCTAssertEqual(TVCanvasSpec.fitScale(in: CGSize(width: 600, height: 2000)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TVCanvasSpec.fitScale(in: CGSize(width: 2000, height: 600)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TVCanvasSpec.fitScale(in: .zero), 0)
    }

    func testDrawerRectsMatchArtwork() {
        XCTAssertEqual(DrawerID.allCases.count, 3)
        XCTAssertEqual(DrawerID.left.closedRect, CGRect(x: 148, y: 925, width: 190, height: 181))
        XCTAssertEqual(DrawerID.center.closedRect, CGRect(x: 353, y: 925, width: 494, height: 181))
        XCTAssertEqual(DrawerID.right.closedRect, CGRect(x: 862, y: 925, width: 190, height: 181))
        XCTAssertEqual(DrawerID.visualOrder, [.left, .center, .right])
    }

    func testOpenFrontMatchesAnimationFrame() {
        // 15_animation_frames/filled/drawer_open_08: open front at (341, 1013, 518 × 146).
        let open = DrawerGeometry.frontRect(closed: DrawerID.center.closedRect, progress: 1)
        XCTAssertEqual(open.minX, 341, accuracy: 0.5)
        XCTAssertEqual(open.minY, 1013, accuracy: 0.5)
        XCTAssertEqual(open.width, 518, accuracy: 0.5)
        XCTAssertEqual(open.height, 146, accuracy: 0.5)
        XCTAssertEqual(DrawerGeometry.frontRect(closed: DrawerID.center.closedRect, progress: 0), DrawerID.center.closedRect)
    }

    func testOpenDrawersStayOnTheCanvasAndApart() {
        let left = DrawerGeometry.frontRect(closed: DrawerID.left.closedRect, progress: 1)
        let right = DrawerGeometry.frontRect(closed: DrawerID.right.closedRect, progress: 1)
        let canvas = CGRect(origin: .zero, size: TVCanvasSpec.canvasSize)
        XCTAssertTrue(canvas.contains(left) && canvas.contains(right))
        XCTAssertLessThan(left.maxX, DrawerID.center.closedRect.minX)
        XCTAssertGreaterThan(right.minX, DrawerID.center.closedRect.maxX)
    }

    func testProgressIsClamped() {
        let r = DrawerID.left.closedRect
        XCTAssertEqual(DrawerGeometry.frontRect(closed: r, progress: 3), DrawerGeometry.frontRect(closed: r, progress: 1))
    }

    func testScreenMaskFitsScreenBounds() {
        let box = ScreenMaskShape(canvasScale: 1).path(in: .zero).boundingRect
        let b = TVCanvasSpec.screenBounds
        XCTAssertEqual(box.minX, b.minX, accuracy: 1)
        XCTAssertEqual(box.maxX, b.maxX, accuracy: 1)
        XCTAssertEqual(box.maxY, b.maxY, accuracy: 1)
        XCTAssertEqual(box.minY, b.minY, accuracy: 4)
        XCTAssertEqual(TVCanvasSpec.screenDesignSize.width / TVCanvasSpec.screenDesignSize.height, b.width / b.height, accuracy: 0.01)
    }

    func testOnlyOneDrawerOpensAtATime() {
        let defaults = UserDefaults(suiteName: "RetroTVTests.\(UUID().uuidString)")!
        let model = TelevisionModel(defaults: defaults)
        model.toggle(.center)
        XCTAssertTrue(model.isOpen(.center))
        model.toggle(.right)
        XCTAssertFalse(model.isOpen(.center))
        XCTAssertTrue(model.isOpen(.right))
        model.toggle(.right)
        XCTAssertNil(model.openDrawer)
    }

    func testPowerStatePersists() {
        let suite = "RetroTVTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let first = TelevisionModel(defaults: defaults)
        XCTAssertTrue(first.isPowerOn, "the TV starts switched on")
        first.togglePower()
        XCTAssertFalse(TelevisionModel(defaults: defaults).isPowerOn)
        defaults.removePersistentDomain(forName: suite)
    }
}

final class ProfileAndGeometryTests: XCTestCase {
    func testExactProfileMatch() {
        let p = HomeScreenProfiles.suggestedProfile(for: PixelSize(width: 1170, height: 2532))
        XCTAssertEqual(p.id, "1170x2532")
        XCTAssertFalse(p.isEstimated)
    }

    func testUnknownSizeGetsEstimatedProfile() {
        let p = HomeScreenProfiles.suggestedProfile(for: PixelSize(width: 1000, height: 2170))
        XCTAssertTrue(p.isEstimated)
        XCTAssertEqual(p.pixelWidth, 1000)
    }

    func testEveryProfileSlotFitsInsideScreenshot() {
        for profile in HomeScreenProfiles.all {
            for size in TVWidgetSize.allCases {
                for slot in GridSlot.slots(for: size) {
                    let r = profile.pixelRect(for: size, slot: slot)
                    XCTAssertTrue(profile.pixelSize.bounds.contains(r), "\(profile.id) \(size) \(slot)")
                    XCTAssertEqual(r, r.integral)
                }
            }
        }
    }

    func testMeasuredProfilesAreSymmetric() {
        for p in HomeScreenProfiles.measured {
            let leftMargin = p.columnX[0]
            let rightMargin = p.pixelWidth - (p.columnX[1] + p.smallSide)
            XCTAssertLessThanOrEqual(abs(leftMargin - rightMargin), 6, p.id)
            XCTAssertEqual(p.columnX[0] + p.wideWidth, p.columnX[1] + p.smallSide, accuracy: 4, p.id)
        }
    }

    func testNormalizedRoundTrip() {
        let size = PixelSize(width: 1290, height: 2796)
        let px = CGRect(x: 99, y: 282, width: 510, height: 510)
        let n = NormalizedRect(pixelRect: px, in: size)
        XCTAssertTrue(n.isValid)
        XCTAssertEqual(n.pixelRect(in: size), px)
    }

    func testClampingKeepsRectInside() {
        let size = PixelSize(width: 100, height: 200)
        let r = PixelMath.clampedIntegral(CGRect(x: 90.4, y: -20, width: 50, height: 50), within: size)
        XCTAssertEqual(r, CGRect(x: 50, y: 0, width: 50, height: 50))
        let huge = PixelMath.clampedIntegral(CGRect(x: 0, y: 0, width: 999, height: 999), within: size)
        XCTAssertEqual(huge, CGRect(x: 0, y: 0, width: 100, height: 200))
        XCTAssertFalse(NormalizedRect(x: 0.9, y: 0, width: 0.2, height: 0.1).isValid)
    }

    func testAssessmentFlagsProblems() {
        let p = HomeScreenProfiles.measured[0]
        XCTAssertTrue(ScreenshotAssessment.assess(PixelSize(width: 2796, height: 1290), deviceNativePixels: nil, deviceLogicalPixels: nil, profile: p).isBlocking)
        XCTAssertTrue(ScreenshotAssessment.assess(PixelSize(width: 300, height: 600), deviceNativePixels: nil, deviceLogicalPixels: nil, profile: p).isBlocking)
        let ok = ScreenshotAssessment.assess(PixelSize(width: 1290, height: 2796),
                                             deviceNativePixels: CGSize(width: 1290, height: 2796),
                                             deviceLogicalPixels: CGSize(width: 1290, height: 2796), profile: p)
        XCTAssertEqual(ok.issues, [])
        let zoomed = ScreenshotAssessment.assess(PixelSize(width: 1290, height: 2796),
                                                 deviceNativePixels: CGSize(width: 1290, height: 2796),
                                                 deviceLogicalPixels: CGSize(width: 1125, height: 2436), profile: p)
        XCTAssertTrue(zoomed.issues.contains(.displayZoomLikely))
    }

    func testTVFrameIsCentredAndUndistorted() {
        let f = WidgetFaceView.tvFrame(in: CGSize(width: 170, height: 170), size: .small, tvScale: 0.9, offsetX: 0, offsetY: 0)
        XCTAssertEqual(f.midX, 85, accuracy: 1e-6)
        XCTAssertEqual(f.height, 153, accuracy: 1e-6)
        XCTAssertEqual(f.width / f.height, TVWidgetSize.small.tvAssetAspect, accuracy: 1e-9)
    }

    func testDeepLinks() {
        XCTAssertEqual(DeepLink(url: URL(string: "retrotv://tv")!), .television)
        XCTAssertEqual(DeepLink(url: URL(string: "retrotv://widget-setup")!), .widgetSetup)
        XCTAssertNil(DeepLink(url: URL(string: "https://example.com")!))
    }
}

final class ImageProcessingTests: XCTestCase {
    /// Builds an RGBA image where each pixel's red = x, green = y (mod 256).
    private func gradientImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let buffer = ctx.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4 // row 0 of the buffer is the top row
                buffer[i] = UInt8(x % 256)
                buffer[i + 1] = UInt8(y % 256)
                buffer[i + 2] = 0
                buffer[i + 3] = 255
            }
        }
        return ctx.makeImage()!
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> (UInt8, UInt8) {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        let out = ctx.data!.bindMemory(to: UInt8.self, capacity: 4)
        return (out[0], out[1])
    }

    func testCropIsPixelExact() throws {
        let img = gradientImage(width: 200, height: 120)
        let crop = try ScreenshotProcessor.crop(img, to: CGRect(x: 30, y: 40, width: 50, height: 20))
        XCTAssertEqual(crop.width, 50)
        XCTAssertEqual(crop.height, 20)
        let (r, g) = pixel(crop, x: 0, y: 0)
        XCTAssertEqual(r, 30)
        XCTAssertEqual(g, 40)
        let (r2, g2) = pixel(crop, x: 49, y: 19)
        XCTAssertEqual(r2, 79)
        XCTAssertEqual(g2, 59)
    }

    func testCropOutOfBoundsThrows() {
        let img = gradientImage(width: 50, height: 50)
        XCTAssertThrowsError(try ScreenshotProcessor.crop(img, to: CGRect(x: 40, y: 0, width: 20, height: 10)))
        XCTAssertThrowsError(try ScreenshotProcessor.crop(img, normalized: NormalizedRect(x: -0.5, y: 0, width: 0.2, height: 0.2)))
    }

    func testOrientationIsApplied() throws {
        let img = gradientImage(width: 40, height: 80)
        let rotated = UIImage(cgImage: img, scale: 1, orientation: .right)
        let upright = try ScreenshotProcessor.upright(rotated)
        XCTAssertEqual(upright.width, 80)
        XCTAssertEqual(upright.height, 40)
    }

    func testPNGRoundTripIsLossless() throws {
        let img = gradientImage(width: 64, height: 64)
        let data = try ScreenshotProcessor.pngData(img)
        let loaded = try ScreenshotProcessor.load(data: data)
        XCTAssertEqual(loaded.pixelSize, PixelSize(width: 64, height: 64))
        let (r, g) = pixel(loaded.image, x: 17, y: 33)
        XCTAssertEqual(r, 17)
        XCTAssertEqual(g, 33)
    }

    func testUnreadableDataThrows() {
        XCTAssertThrowsError(try ScreenshotProcessor.load(data: Data([1, 2, 3])))
        XCTAssertThrowsError(try ScreenshotProcessor.load(data: Data()))
    }

    func testFittedGeometry() {
        let fit = FittedImageGeometry(imageSize: CGSize(width: 1000, height: 2000), containerSize: CGSize(width: 300, height: 300))
        XCTAssertEqual(fit.scale, 0.15, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.x, 75, accuracy: 1e-9)
        XCTAssertEqual(fit.pixelDelta(forViewDelta: CGSize(width: 15, height: 30)).width, 100, accuracy: 1e-9)
    }
}

final class StoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("RetroTVTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func config(_ size: TVWidgetSize) -> WidgetPlacementConfig {
        WidgetPlacementConfig(size: size, profileID: "1170x2532", slot: GridSlot(column: 1, row: 2),
                              screenshotPixelSize: PixelSize(width: 1170, height: 2532),
                              cropRect: NormalizedRect(x: 0.1, y: 0.2, width: 0.4, height: 0.18),
                              cropPixelSize: PixelSize(width: 474, height: 474),
                              tvScale: 0.8, tvOffsetX: 0.05, tvOffsetY: -0.02,
                              backgroundFileName: SharedWidgetStore.backgroundFileName(for: size), updatedAt: Date())
    }

    func testSaveLoadDelete() throws {
        let store = SharedWidgetStore(directory: dir, isShared: true)
        XCTAssertTrue(store.loadConfigs().isEmpty)
        try store.save(config(.small), backgroundPNG: Data([0x89, 0x50]))
        try store.save(config(.large), backgroundPNG: Data([0x89, 0x50]))
        let loaded = store.loadConfigs()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[.small]?.slot, GridSlot(column: 1, row: 2))
        XCTAssertEqual(loaded[.small]?.tvScale ?? 0, 0.8, accuracy: 1e-9)

        // A new store instance (as the widget would create) sees the same data.
        XCTAssertNotNil(SharedWidgetStore(directory: dir, isShared: true).config(for: .large))

        try store.delete(.small)
        XCTAssertNil(store.config(for: .small))
        XCTAssertNotNil(store.config(for: .large))
        try store.deleteAll()
        XCTAssertTrue(store.loadConfigs().isEmpty)
    }

    func testRejectsInvalidConfig() {
        let store = SharedWidgetStore(directory: dir, isShared: true)
        var bad = config(.small)
        bad.cropRect = NormalizedRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5)
        XCTAssertThrowsError(try store.save(bad, backgroundPNG: Data([1])))
        XCTAssertThrowsError(try store.save(config(.small), backgroundPNG: Data()))
    }

    func testSanitizeClampsAlignment() {
        var c = config(.small)
        c.tvScale = 9; c.tvOffsetX = -4; c.tvOffsetY = .nan
        let s = c.sanitized()
        XCTAssertEqual(s.tvScale, WidgetPlacementConfig.tvScaleRange.upperBound)
        XCTAssertEqual(s.tvOffsetX, WidgetPlacementConfig.tvOffsetRange.lowerBound)
        XCTAssertEqual(s.tvOffsetY, 0)
    }

    func testMissingBackgroundHidesConfig() throws {
        let store = SharedWidgetStore(directory: dir, isShared: true)
        try store.save(config(.small), backgroundPNG: Data([1]))
        try FileManager.default.removeItem(at: dir.appendingPathComponent(SharedWidgetStore.backgroundFileName(for: .small)))
        XCTAssertNil(store.config(for: .small))
    }
}

final class IconDetectorTests: XCTestCase {
    private func label(_ text: String, _ rect: CGRect) -> DetectedLabel {
        DetectedLabel(text: text, pixelRect: rect)
    }

    func testVisionBoxIsFlippedToTopLeftPixels() {
        let rect = IconDetector.pixelRect(fromVision: CGRect(x: 0.25, y: 0.75, width: 0.5, height: 0.1),
                                          imageSize: CGSize(width: 1000, height: 2000))
        XCTAssertEqual(rect.minX, 250, accuracy: 1e-6)
        XCTAssertEqual(rect.minY, 300, accuracy: 1e-6) // (1 - 0.85) * 2000
        XCTAssertEqual(rect.width, 500, accuracy: 1e-6)
        XCTAssertEqual(rect.height, 200, accuracy: 1e-6)
    }

    func testOnlyLabelsCentredInsideCropCount() {
        let crop = CGRect(x: 600, y: 1400, width: 500, height: 500)
        let labels = [
            label("Spotify", CGRect(x: 650, y: 1600, width: 120, height: 30)),   // inside
            label("WhatsApp", CGRect(x: 900, y: 1600, width: 150, height: 30)),  // inside
            label("Netflix", CGRect(x: 400, y: 1600, width: 120, height: 30)),   // left of crop
            label("Edge", CGRect(x: 560, y: 1650, width: 60, height: 30)),       // grazes edge, centre outside
        ]
        let inside = IconDetector.labels(inside: crop, from: labels).map(\.text)
        XCTAssertEqual(inside, ["Spotify", "WhatsApp"])
        XCTAssertTrue(IconDetector.labels(inside: .zero, from: labels).isEmpty)
    }

    func testSummaryWording() {
        let r = CGRect.zero
        XCTAssertEqual(IconDetector.summary(of: []), "")
        XCTAssertEqual(IconDetector.summary(of: [label("Spotify", r)]), "Spotify")
        XCTAssertEqual(IconDetector.summary(of: [label("Spotify", r), label("WhatsApp", r)]), "Spotify and WhatsApp")
        XCTAssertEqual(IconDetector.summary(of: [label("A", r), label("B", r), label("C", r), label("D", r)]), "A, B and 2 more")
    }
}

final class WallpaperMatcherTests: XCTestCase {
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A textured, deterministic "wallpaper": a gradient plus coloured blobs.
    private func makeWallpaper(seed: UInt64, size: CGSize = CGSize(width: 600, height: 1000)) -> CGImage {
        var state = seed
        func rnd() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 10_000) / 10_000
        }
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let gradient = CGGradient(colorsSpace: srgb,
                                  colors: [CGColor(red: rnd(), green: 0.4, blue: 0.2, alpha: 1),
                                           CGColor(red: 0.1, green: rnd(), blue: 0.6, alpha: 1)] as CFArray,
                                  locations: [0, 1])!
        let flip = seed % 2 == 0
        ctx.drawLinearGradient(gradient, start: CGPoint(x: flip ? size.width : 0, y: 0),
                               end: CGPoint(x: flip ? 0 : size.width, y: size.height), options: [])
        for _ in 0..<60 {
            ctx.setFillColor(CGColor(red: rnd(), green: rnd(), blue: rnd(), alpha: 1))
            let r = 20 + rnd() * 90
            ctx.fillEllipse(in: CGRect(x: rnd() * size.width - r / 2, y: rnd() * size.height - r / 2, width: r, height: r))
        }
        return ctx.makeImage()!
    }

    /// A fake Home Screen: wallpaper at `rect`, dimmed, with a grid of white "app icons" on top.
    private func makeScreenshot(wallpaper: CGImage, rect: CGRect, screen: CGSize, dim: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: Int(screen.width), height: Int(screen.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(wallpaper, in: CGRect(x: rect.minX, y: screen.height - rect.maxY, width: rect.width, height: rect.height))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: dim))
        ctx.fill(CGRect(origin: .zero, size: screen))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for row in 0..<6 {
            for col in 0..<4 {
                let x = 27 + CGFloat(col) * 90, yTop = 80 + CGFloat(row) * 100
                ctx.fill(CGRect(x: x, y: screen.height - yTop - 62, width: 62, height: 62))
            }
        }
        return ctx.makeImage()!
    }

    func testAspectFillCoversScreen() {
        let r = WallpaperMatcher.aspectFillRect(image: CGSize(width: 600, height: 1000), screen: CGSize(width: 390, height: 844))
        XCTAssertEqual(r.height, 844, accuracy: 0.01)
        XCTAssertEqual(r.width, 506.4, accuracy: 0.01)
        XCTAssertEqual(r.midX, 195, accuracy: 0.01)
    }

    func testFindsZoomedShiftedWallpaperBehindIcons() throws {
        let wallpaper = makeWallpaper(seed: 7)
        let screen = CGSize(width: 390, height: 844)
        let fill = WallpaperMatcher.aspectFillRect(image: CGSize(width: 600, height: 1000), screen: screen)
        let zoom: CGFloat = 1.12
        let truth = CGRect(x: (screen.width - fill.width * zoom) / 2 + 18,
                           y: (screen.height - fill.height * zoom) / 2 - 25,
                           width: fill.width * zoom, height: fill.height * zoom)
        let shot = makeScreenshot(wallpaper: wallpaper, rect: truth, screen: screen, dim: 0.2)

        let match = try XCTUnwrap(WallpaperMatcher.match(screenshot: shot, wallpaper: wallpaper))
        XCTAssertTrue(match.isConfident, "error \(match.error)")
        XCTAssertEqual(match.rect.width / truth.width, 1, accuracy: 0.015)
        XCTAssertEqual(match.rect.midX, truth.midX, accuracy: 4)
        XCTAssertEqual(match.rect.midY, truth.midY, accuracy: 4)
        // 20 % black overlay → wallpaper shown at ~80 % brightness.
        for g in match.gain { XCTAssertEqual(g, 0.8, accuracy: 0.08) }

        let rebuilt = try XCTUnwrap(WallpaperMatcher.renderHomeScreen(
            wallpaper: wallpaper, match: match, size: PixelSize(width: 390, height: 844), colorSpace: srgb))
        XCTAssertEqual(rebuilt.width, 390)
        XCTAssertEqual(rebuilt.height, 844)
    }

    func testDetectsBlurredHomeScreenWallpaper() throws {
        // "Same as Lock Screen" wallpapers can be shown blurred on the Home Screen.
        let wallpaper = makeWallpaper(seed: 11)
        let screen = CGSize(width: 390, height: 844)
        let truth = WallpaperMatcher.aspectFillRect(image: CGSize(width: 600, height: 1000), screen: screen)
        let blurredWallpaperOnly = try XCTUnwrap(WallpaperMatcher.renderHomeScreen(
            wallpaper: wallpaper, match: WallpaperMatch(rect: truth, error: 0, gain: [1, 1, 1], blur: 20),
            size: PixelSize(width: 390, height: 844), colorSpace: srgb))
        // Put the same white icons on the blurred background.
        let ctx = CGContext(data: nil, width: 390, height: 844, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(blurredWallpaperOnly, in: CGRect(origin: .zero, size: screen))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 27, y: 844 - 142, width: 62, height: 62))
        ctx.fill(CGRect(x: 117, y: 844 - 242, width: 62, height: 62))
        let shot = ctx.makeImage()!

        let match = try XCTUnwrap(WallpaperMatcher.match(screenshot: shot, wallpaper: wallpaper))
        XCTAssertTrue(match.isConfident, "error \(match.error)")
        XCTAssertGreaterThan(match.blur, 5, "should notice the blur")
        XCTAssertEqual(match.rect.midX, truth.midX, accuracy: 6)
        XCTAssertEqual(match.rect.midY, truth.midY, accuracy: 6)
    }

    func testRejectsADifferentPhoto() {
        let screen = CGSize(width: 390, height: 844)
        let shot = makeScreenshot(wallpaper: makeWallpaper(seed: 7),
                                  rect: WallpaperMatcher.aspectFillRect(image: CGSize(width: 600, height: 1000), screen: screen),
                                  screen: screen, dim: 0)
        let match = WallpaperMatcher.match(screenshot: shot, wallpaper: makeWallpaper(seed: 100))
        XCTAssertFalse(match?.isConfident ?? false, "error \(match?.error ?? -1)")
    }
}
