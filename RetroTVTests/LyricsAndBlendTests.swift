import CoreGraphics
import UIKit
import XCTest
@testable import RetroTV

/// Lyrics on device screens and seamless (wallpaper-matched) widgets.
final class LyricsAndBlendTests: XCTestCase {

    // MARK: Lyrics

    func testLyricsIsAScreenStyleWithMotionAndSize() {
        XCTAssertTrue(ScreenStyle.allCases.contains(.lyrics))
        XCTAssertEqual(LyricMotion.allCases.count, 5)
        XCTAssertEqual(LyricSize.allCases.count, 3)
        XCTAssertLessThan(LyricSize.small.scale, LyricSize.large.scale)
    }

    func testLyricChoicesRoundTrip() throws {
        var look = DeviceLook()
        look.style = .lyrics
        look.lyricMotion = .karaoke
        look.lyricSize = .large
        let back = try JSONDecoder().decode(DeviceLook.self, from: JSONEncoder().encode(look))
        XCTAssertEqual(back, look)
    }

    func testLooksSavedBeforeLyricsStillDecode() throws {
        let old = #"{"style":"pixel","palette":"lcd","backdrop":"dots","font":"mono","stickers":[]}"#
        let look = try JSONDecoder().decode(DeviceLook.self, from: Data(old.utf8))
        XCTAssertEqual(look.style, .pixel)
        XCTAssertEqual(look.palette, .lcd)
        XCTAssertEqual(look.lyricMotion, .fade)
        XCTAssertEqual(look.lyricSize, .medium)
    }

    func testDemoLyricsExistAndSpotifySongsExplainWhyNot() async throws {
        let track = try XCTUnwrap(DemoCatalog.tracks.first { DemoCatalog.lyrics[$0.id] != nil })
        let lyrics = try await SampleLyricsProvider().lyrics(for: track)
        XCTAssertFalse(lyrics?.lines.isEmpty ?? true)
        XCTAssertTrue(AppModel.noLyricsNote(simulated: false).contains("licensed"))
        XCTAssertTrue(AppModel.noLyricsNote(simulated: false, testLyrics: true).contains("test lyrics"))
        XCTAssertFalse(AppModel.noLyricsNote(simulated: true).isEmpty)
    }

    func testScreenContentCarriesLyricLines() throws {
        var c = ScreenContent(kind: .song, title: "T", subtitle: "A")
        c.lyricLine = "first line"
        c.nextLyricLine = "second"
        c.lineProgress = 0.5
        let back = try JSONDecoder().decode(ScreenContent.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.lyricLine, "first line")
        XCTAssertEqual(back.nextLyricLine, "second")
    }

    // MARK: Seamless widgets

    func testBlendRectsFitEveryKnownIPhone() {
        for profile in HomeScreenProfiles.all {
            for family in BlendFamily.allCases {
                for slot in family.slots {
                    let r = profile.blendRect(family, slot: slot)
                    XCTAssertTrue(profile.pixelSize.bounds.contains(r), "\(profile.id) \(family) \(slot.id) leaves the screen")
                    XCTAssertEqual(r.height, CGFloat(profile.smallSide), accuracy: 1)
                    XCTAssertEqual(r.width, CGFloat(family == .small ? profile.smallSide : profile.wideWidth), accuracy: 1)
                }
            }
        }
    }

    func testSmallColumnsAndMediumRows() {
        let p = HomeScreenProfiles.measured[0]
        let right = p.blendRect(.small, slot: BlendSlot(column: 1, row: 0))
        XCTAssertEqual(right.minX, CGFloat(p.columnX[1]))
        let bottom = p.blendRect(.medium, slot: BlendSlot(column: 0, row: 2))
        XCTAssertEqual(bottom.minY, CGFloat(p.rowY[2]))
        XCTAssertEqual(bottom.minX, CGFloat(p.columnX[0]))
        XCTAssertEqual(BlendFamily.small.slots.count, 6)
        XCTAssertEqual(BlendFamily.medium.slots.count, 3)
    }

    func testNudgeMovesTheCropButStaysOnScreen() {
        let p = HomeScreenProfiles.measured[0]
        let base = p.blendRect(.small, slot: BlendSlot(column: 0, row: 0))
        let moved = p.blendRect(.small, slot: BlendSlot(column: 0, row: 0), nudgeX: 4, nudgeY: -6)
        XCTAssertEqual(moved.minX - base.minX, 4)
        XCTAssertEqual(moved.minY - base.minY, -6)
        let far = p.blendRect(.small, slot: BlendSlot(column: 1, row: 2), nudgeX: 5000, nudgeY: 5000)
        XCTAssertTrue(p.pixelSize.bounds.contains(far))
    }

    func testBlendSaveLoadAndRemove() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SharedWidgetStore(directory: dir, isShared: false)
        let crop = try XCTUnwrap(Self.image(width: 474, height: 474))
        let placement = BlendPlacement(family: .small, slot: BlendSlot(column: 1, row: 1), profileID: "1179x2556",
                                       screenshotSize: PixelSize(width: 1179, height: 2556))
        try store.saveBlend(placement, crop: crop)
        XCTAssertEqual(store.blendPlacements()[.small]?.slot, BlendSlot(column: 1, row: 1))
        XCTAssertNil(store.blendPlacements()[.medium])
        let loaded = try XCTUnwrap(store.blendImage(.small))
        XCTAssertEqual(loaded.width, 474)
        XCTAssertNil(store.blendImage(.medium))
        store.removeBlend(.small)
        XCTAssertNil(store.blendImage(.small))
        XCTAssertTrue(store.blendPlacements().isEmpty)
    }

    private static func image(width: Int, height: Int) -> CGImage? {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        ctx?.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.9, alpha: 1))
        ctx?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx?.makeImage()
    }
}

/// The widget's ~30 MB memory limit: device art is drawn from smaller copies there.
final class WidgetArtMemoryTests: XCTestCase {
    func testEveryDeviceFrameAndMaskHasASmallCopy() throws {
        for skin in DeviceSkinID.allCases.map(\.skin) {
            for name in [skin.frameAsset, skin.tileAsset, skin.maskAsset] + [skin.secondaryMaskAsset].compactMap({ $0 }) {
                let small = try XCTUnwrap(ArtImage.small(name, maxPixels: 720), "\(name) should load")
                let longest = max(small.size.width * small.scale, small.size.height * small.scale)
                XCTAssertLessThanOrEqual(longest, 720, name)
                XCTAssertGreaterThan(longest, 300, name)
            }
        }
    }

    func testTheAppStillUsesFullSizeArt() {
        XCTAssertNil(ArtImage.maxPixels, "only the widget extension shrinks art")
    }
}

/// The widget fills its tile with the device (no white box) without cutting
/// off a screen.
final class WidgetFullBleedTests: XCTestCase {
    func testZoomNeverCutsAScreen() {
        for skin in DeviceSkin.ordered {
            let zoom = skin.fillZoom
            XCTAssertGreaterThanOrEqual(zoom, 1, skin.name)
            for screen in skin.screens {
                // After scaling about the centre, every screen edge stays inside the tile.
                for edge in [screen.minX, screen.maxX, screen.minY, screen.maxY] {
                    let scaled = 0.5 + (edge - 0.5) * zoom
                    XCTAssert(scaled > 0 && scaled < 1, "\(skin.name) screen cut at zoom \(zoom)")
                }
            }
        }
    }

    /// No bands or loose corner pixels: a tile is solid everywhere but its screens.
    func testTileArtIsSolidToEveryEdge() throws {
        for skin in DeviceSkin.ordered {
            let image = try XCTUnwrap(UIImage(named: skin.tileAsset)?.cgImage, skin.tileAsset)
            let w = image.width, h = image.height
            var alpha = [UInt8](repeating: 0, count: w * h)
            let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
                guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            XCTAssertTrue(drawn)
            var lowest: UInt8 = 255
            for x in 0..<w {
                lowest = min(lowest, alpha[x])
                lowest = min(lowest, alpha[(h - 1) * w + x])
            }
            for y in 0..<h {
                lowest = min(lowest, alpha[y * w])
                lowest = min(lowest, alpha[y * w + w - 1])
            }
            XCTAssertGreaterThan(lowest, 250, "\(skin.name) has a see-through edge")
            for screen in skin.screens {
                let x = Int(screen.midX * CGFloat(w))
                let y = Int(screen.midY * CGFloat(h))
                let covered: UInt8 = alpha[y * w + x]
                XCTAssertLessThan(covered, 5, "\(skin.name) screen is covered")
            }
        }
    }

    func testEveryTileHasAShellColour() {
        XCTAssertEqual(DeviceSkinID.crtSilver.skin.fillZoom, 1.05, accuracy: 0.001)
        XCTAssertTrue(DeviceSkinID.dualRedNavy.skin.bodyColor.isDark)
        XCTAssertFalse(DeviceSkinID.pocketPink.skin.bodyColor.isDark)
    }
}

/// Lyrics have to reach the widget, and all of them.
@MainActor
final class WidgetLyricsDeliveryTests: XCTestCase {
    func testLyricsThatLoadAfterTheSongAreStillSentToTheWidget() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = SharedWidgetStore(directory: folder, isShared: false)
        let sync = WidgetSync(store: store)
        var state = WidgetState()
        state.content = ScreenContent(kind: .song, title: "Song", subtitle: "Artist", isPlaying: true,
                                      capturedAt: Date(timeIntervalSince1970: 1_000))
        sync.write(state)
        XCTAssertEqual(store.loadWidgetState()?.lyricSchedule.count, 0)
        state.lyricSchedule = [WidgetLyricEntry(date: Date(timeIntervalSince1970: 1_005), line: "first line", next: nil)]
        sync.write(state)
        XCTAssertEqual(store.loadWidgetState()?.lyricSchedule.first?.line, "first line")
    }
}
