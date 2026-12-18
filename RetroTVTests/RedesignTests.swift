import UIKit
import XCTest
@testable import RetroTV

/// Logic behind the redesign: device looks, universal Drops, grants.
final class RedesignTests: XCTestCase {
    private func profile(_ id: String) -> Profile { Profile(id: id, displayName: id.capitalized) }

    // MARK: Devices

    func testEveryDeviceHasAssetsNamesAndScreens() {
        XCTAssertEqual(DeviceSkinID.allCases.count, 14)
        for id in DeviceSkinID.allCases {
            let skin = id.skin
            XCTAssertFalse(skin.screens.isEmpty, "\(id) has no screen")
            for r in skin.screens {
                XCTAssertTrue(r.minX >= 0 && r.minY >= 0 && r.maxX <= 1 && r.maxY <= 1, "\(id) screen rect is not normalized")
            }
            XCTAssertNotNil(UIImage(named: skin.frameAsset), "\(skin.frameAsset) missing")
            XCTAssertNotNil(UIImage(named: skin.tileAsset), "\(skin.tileAsset) missing")
            XCTAssertNotNil(UIImage(named: skin.maskAsset), "\(skin.maskAsset) missing")
            if let second = skin.secondaryMaskAsset { XCTAssertNotNil(UIImage(named: second), "\(second) missing") }
            XCTAssertNotNil(UIImage(named: skin.dropMedia), "\(skin.dropMedia) missing")
        }
    }

    func testAllStickersExist() {
        XCTAssertEqual(StickerCatalog.all.count, 67)
        XCTAssertEqual(Set(StickerCatalog.all).count, 67, "duplicate sticker IDs")
        for id in StickerCatalog.all { XCTAssertNotNil(UIImage(named: StickerCatalog.assetName(id)), "\(id) missing") }
    }

    func testOldDevicesMigrate() {
        XCTAssertEqual(DeviceSkinID(migrating: .crt), .crtBlack)
        XCTAssertEqual(DeviceSkinID(migrating: .music), .musicDeckSilver)
        for old in DeviceID.allCases { _ = DeviceSkinID(migrating: old) }
    }

    func testLookRoundTripsAndOldStateDecodes() throws {
        var look = DeviceLook.starter(for: .terminalBlack)
        look.stickers = [PlacedSticker(stickerID: "cd", x: 0.2, y: 0.8, size: 0.2, rotation: 12, z: 1)]
        let back = try JSONDecoder().decode(DeviceLook.self, from: JSONEncoder().encode(look))
        XCTAssertEqual(back, look)

        // A widget state written before the redesign still decodes.
        var old = WidgetState()
        old.device = .arcade
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "skin"); json.removeValue(forKey: "look"); json.removeValue(forKey: "content")
        let decoded = try JSONDecoder().decode(WidgetState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.skin)
        XCTAssertEqual(decoded.device, .arcade)
    }

    @MainActor
    func testPerDeviceLooksAndStickerEditing() {
        let store = JSONFileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = CustomizationModel(store: store)
        model.skin = .pocketPink
        model.currentLook.palette = .grape
        let added = model.addPlacedSticker("cd")
        XCTAssertNotNil(added)
        model.skin = .crtBlack
        XCTAssertTrue(model.currentLook.stickers.isEmpty, "looks are per device")
        model.skin = .pocketPink
        XCTAssertEqual(model.currentLook.palette, .grape)
        XCTAssertEqual(model.currentLook.stickers.count, 1)

        var moved = model.currentLook.stickers[0]
        moved.x = 3; moved.size = 9
        model.updatePlacedSticker(moved)
        XCTAssertEqual(model.currentLook.stickers[0].x, 1, "clamped to the device")
        XCTAssertEqual(model.currentLook.stickers[0].size, PlacedSticker.maxSize)

        let again = CustomizationModel(store: store)
        XCTAssertEqual(again.skin, .pocketPink, "saved")
        XCTAssertEqual(again.currentLook.stickers.count, 1)
        again.removePlacedSticker(moved.id)
        XCTAssertTrue(again.currentLook.stickers.isEmpty)
    }

    // MARK: Drops

    private func dropDraft() -> MixtapeDraft {
        var d = MixtapeDraft()
        d.title = "A Drop"
        d.design.dropVersion = 1
        return d
    }

    func testEmptyDropIsRejected() {
        XCTAssertThrowsError(try MixtapeRules.validate(dropDraft()))
    }

    func testMessageOnlyStickerOnlyAndMusicOnlyDrops() throws {
        var message = dropDraft(); message.design.letter = "hi"
        XCTAssertEqual(try MixtapeRules.validate(message).design.cdKind, .memory, "server needs cdKind for no-song gifts")

        var stickers = dropDraft(); stickers.design.giftStickers = ["cd", "cd", "not_a_sticker", "bat"]
        XCTAssertEqual(try MixtapeRules.validate(stickers).design.giftStickers, ["cd", "bat"])

        var song = dropDraft(); song.tracks = [MixtapeTrack(id: "4uLU6hMCjMI75M1A2tKUQC", title: "T", artist: "A", durationMs: 1000)]
        XCTAssertEqual(try MixtapeRules.validate(song).design.cdKind, .single)

        var playlist = dropDraft(); playlist.design.playlistURL = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=x"
        let clean = try MixtapeRules.validate(playlist)
        XCTAssertEqual(clean.design.playlistURL, "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertEqual(clean.design.cdKind, .mixtape)

        var tooMany = dropDraft(); tooMany.design.giftStickers = Array(StickerCatalog.all.prefix(6))
        XCTAssertThrowsError(try MixtapeRules.validate(tooMany))

        var badLink = dropDraft(); badLink.design.playlistURL = "https://example.com/x"
        XCTAssertThrowsError(try MixtapeRules.validate(badLink))
    }

    func testDropFieldsRoundTripAndOldDesignsDecode() throws {
        var d = dropDraft(); d.design.giftStickers = ["cd"]; d.design.dropPalette = .lcd; d.design.dropFont = .mono
        let clean = try MixtapeRules.validate(d)
        let back = try JSONDecoder().decode(MixtapeDesign.self, from: JSONEncoder().encode(clean.design))
        XCTAssertEqual(back.giftStickers, ["cd"])
        XCTAssertEqual(back.dropPalette, .lcd)
        XCTAssertTrue(back.isDrop)
        let old = try JSONDecoder().decode(MixtapeDesign.self, from: Data("{}".utf8))
        XCTAssertFalse(old.isDrop)
    }

    @MainActor
    func testStickersAreGrantedOncePerDrop() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let keeper = DropKeeper(defaults: defaults)
        var d = dropDraft(); d.design.giftStickers = ["cd", "bat"]
        let clean = try MixtapeRules.validate(d)
        let drop = Mixtape(id: "d1", sender: profile("jules"), recipient: profile("me"), title: clean.title, dedication: "",
                           design: clean.design, tracks: [], createdAt: .now, openedAt: .now)
        XCTAssertEqual(keeper.grantStickers(from: drop), ["cd", "bat"])
        XCTAssertEqual(keeper.grantStickers(from: drop), [], "re-opening doesn't duplicate")
        XCTAssertEqual(DropKeeper(defaults: defaults).giftedStickers.count, 2, "persisted")
        XCTAssertEqual(DropKeeper(defaults: defaults).grantStickers(from: drop), [], "still once after relaunch")
    }

    func testDropMessageFallsBackToDedication() {
        let tape = Mixtape(id: "m", sender: profile("a"), recipient: profile("b"), title: "t", dedication: " for you ",
                           design: MixtapeDesign(), tracks: [], createdAt: .now, openedAt: nil)
        XCTAssertEqual(tape.dropMessage, "for you")
    }
}

extension RedesignTests {
    func testPhotoOnlyDropAndPhotoLimits() throws {
        var d = MixtapeDraft(); d.title = "A Drop"; d.design.dropVersion = 1
        d.design.photoPaths = ["abc/1.jpg"]
        XCTAssertEqual(try MixtapeRules.validate(d).design.photoPaths, ["abc/1.jpg"])
        d.design.photoPaths = ["abc/../x.jpg"]
        XCTAssertThrowsError(try MixtapeRules.validate(d))
        d.design.photoPaths = (0...4).map { "abc/\($0).jpg" }
        XCTAssertThrowsError(try MixtapeRules.validate(d), "at most four photos")
    }
}

/// A device only shows in widgets of its own shape; each shape keeps the last
/// device chosen.
@MainActor
final class WidgetShapeTests: XCTestCase {
    func testSquareAndWideWidgetsKeepTheLastDeviceOfTheirShape() {
        let store = JSONFileStore.temporary()
        let model = CustomizationModel(store: store)
        model.skin = .pocketPink
        model.skin = .dualClearPink
        XCTAssertEqual(model.squareSkin, .pocketPink, "picking a wide device keeps the square widget's device")
        XCTAssertEqual(model.wideSkin, .dualClearPink)
        model.skin = .crtBlack
        XCTAssertEqual(model.squareSkin, .crtBlack)
        XCTAssertEqual(model.wideSkin, .dualClearPink, "picking a square device keeps the wide widget's device")

        let reloaded = CustomizationModel(store: store)
        XCTAssertEqual(reloaded.squareSkin, .crtBlack)
        XCTAssertEqual(reloaded.wideSkin, .dualClearPink)
    }

    func testEveryDeviceFitsOnlyWidgetsOfItsShape() {
        for skin in DeviceSkin.ordered {
            for size in WidgetSize.allCases {
                XCTAssertEqual(skin.family.fitsNatively(size), (skin.family == .wide) == size.isWide, "\(skin.name) \(size)")
            }
        }
    }
}
