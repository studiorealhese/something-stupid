import CoreGraphics
import SwiftUI

/// The 14 approved devices from the Widget Collection package
/// (`manifest.json`, schema 2). Each skin is a frame overlay with real screen
/// cut-outs plus a screen mask; screen content is drawn under the frame.
///
/// Art: `dev_<id>_frame` (RGBA, transparent screen), `dev_<id>_mask`
/// (white = visible screen), `dev_<id>_mask2` for a second screen,
/// `dev_<id>_tile` (the frame with its shell filling the whole canvas).
/// The base art is pre-coloured; there are no material masks, so the app
/// never tints the shell (README "production limitations").
enum DeviceSkinID: String, Codable, CaseIterable, Identifiable, Hashable {
    case crtSilver = "crt_silver"
    case crtBlack = "crt_black"
    case pocketHeartWhite = "pocket_heart_white"
    case pocketPink = "pocket_pink"
    case arcadePink = "arcade_pink"
    case pixelArcadeWhite = "pixel_arcade_white"
    case arcadeMetal = "arcade_metal"
    case mp3Classic = "mp3_classic"
    case dualClearCyan = "dual_clear_cyan"
    case dualClearPink = "dual_clear_pink"
    case dualRedNavy = "dual_red_navy"
    case cyberClear = "cyber_clear"
    case musicDeckSilver = "music_deck_silver"
    case terminalBlack = "terminal_black"

    var id: String { rawValue }
    var skin: DeviceSkin { DeviceSkin.all[self]! }
}

/// How a device's art fits the two WidgetKit families.
enum DeviceFamily: String, Codable, Hashable {
    /// 1024 × 1024 art: native in the small widget.
    case square
    /// 1024 × 476 art: native in the medium widget.
    case wide

    var canvas: CGSize { self == .square ? CGSize(width: 1024, height: 1024) : CGSize(width: 1024, height: 476) }
    var aspect: CGFloat { canvas.width / canvas.height }
}

/// The object shown, and the short in-app ritual played, when a Drop is
/// opened on this device. No slot, no drag (drop_animation_specs.json).
enum DropAnimationID: String, Codable, Hashable {
    case crtBoot = "crt_boot"
    case cartridgeBoot = "cartridge_boot"
    case pixelBoot = "pixel_boot"
    case chipBoot = "chip_boot"
    case discBoot = "disc_boot"
    case floppyBoot = "floppy_boot"
    case fileTransfer = "file_transfer"

    /// Total length from the spec (Reduce Motion uses a 200 ms crossfade).
    var durationMs: Int {
        switch self {
        case .crtBoot: return 1400
        case .cartridgeBoot, .chipBoot: return 1500
        case .pixelBoot, .floppyBoot: return 1350
        case .discBoot: return 1600
        case .fileTransfer: return 1200
        }
    }
}

struct DeviceSkin: Hashable, Identifiable {
    let id: DeviceSkinID
    let name: String
    let family: DeviceFamily
    /// Screens as normalized (x0, y0, x1, y1) in the art canvas. The first is
    /// the main display; a second, smaller one exists on the dual consoles.
    let screens: [CGRect]
    /// `drop_<name>` asset shown during the Drop ritual.
    let dropMedia: String
    let dropAnimation: DropAnimationID
    /// Optional open jewel case shown first on the music deck.
    let dropCase: String?
    /// Category used to group the picker; purely descriptive.
    let kind: Kind

    enum Kind: String, Hashable { case tv, handheld, arcade, music, computer }

    var frameAsset: String { "dev_\(id.rawValue)_frame" }
    /// The frame with its shell carried out to the canvas edges, for widgets
    /// the device fills edge to edge.
    var tileAsset: String { "dev_\(id.rawValue)_tile" }
    var maskAsset: String { "dev_\(id.rawValue)_mask" }
    var secondaryMaskAsset: String? { screens.count > 1 ? "dev_\(id.rawValue)_mask2" : nil }
    var mainScreen: CGRect { screens[0] }

    /// Generic package name for the Drop object (UI copy).
    var dropObjectName: String {
        switch dropAnimation {
        case .crtBoot: return "tape"
        case .cartridgeBoot, .pixelBoot: return "cartridge"
        case .chipBoot: return "memory chip"
        case .discBoot: return "disc"
        case .floppyBoot: return "floppy"
        case .fileTransfer: return "file"
        }
    }

    private static func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Screen rects measured from the art itself by `Design/fit_device_art.py`,
    /// which also builds the frame, tile and mask images.
    static let all: [DeviceSkinID: DeviceSkin] = {
        let list: [DeviceSkin] = [
            DeviceSkin(id: .crtSilver, name: "Silver CRT", family: .square, screens: [rect(0.0771, 0.0918, 0.9238, 0.8105)],
                       dropMedia: "drop_vhs", dropAnimation: .crtBoot, dropCase: nil, kind: .tv),
            DeviceSkin(id: .crtBlack, name: "Black CRT", family: .square, screens: [rect(0.0908, 0.1133, 0.9102, 0.7812)],
                       dropMedia: "drop_vhs", dropAnimation: .crtBoot, dropCase: nil, kind: .tv),
            DeviceSkin(id: .pocketHeartWhite, name: "White Pocket", family: .square, screens: [rect(0.1162, 0.0977, 0.8887, 0.6895)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .pocketPink, name: "Pink Pocket", family: .square, screens: [rect(0.1348, 0.1553, 0.8643, 0.6143)],
                       dropMedia: "drop_cartridge_pink", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .arcadePink, name: "Pink Arcade", family: .square, screens: [rect(0.0830, 0.1953, 0.9160, 0.7217)],
                       dropMedia: "drop_cartridge_pink", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .pixelArcadeWhite, name: "Pixel Arcade", family: .square, screens: [rect(0.1191, 0.1045, 0.8838, 0.7236)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .arcadeMetal, name: "Metal Arcade", family: .square, screens: [rect(0.1074, 0.1455, 0.8877, 0.6777)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .mp3Classic, name: "Silver MP3", family: .square, screens: [rect(0.1123, 0.0908, 0.8896, 0.4121)],
                       dropMedia: "drop_digital_envelope", dropAnimation: .fileTransfer, dropCase: nil, kind: .music),
            DeviceSkin(id: .dualClearCyan, name: "Clear Cyan", family: .wide,
                       screens: [rect(0.2070, 0.1681, 0.7510, 0.8382), rect(0.7969, 0.2311, 0.9502, 0.5189)],
                       dropMedia: "drop_chip_cyan", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .dualClearPink, name: "Clear Pink", family: .wide,
                       screens: [rect(0.2041, 0.1660, 0.7207, 0.8277), rect(0.7715, 0.2206, 0.9404, 0.5168)],
                       dropMedia: "drop_chip_violet", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .dualRedNavy, name: "Red & Navy", family: .wide,
                       screens: [rect(0.2158, 0.1744, 0.7295, 0.8214), rect(0.7705, 0.2017, 0.9248, 0.4349)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .cyberClear, name: "Clear Mono", family: .wide,
                       screens: [rect(0.1494, 0.1702, 0.7207, 0.8130), rect(0.7559, 0.1849, 0.8916, 0.3214)],
                       dropMedia: "drop_chip_cyan", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .musicDeckSilver, name: "Music Deck", family: .wide, screens: [rect(0.0449, 0.1261, 0.6533, 0.8445)],
                       dropMedia: "drop_cd", dropAnimation: .discBoot, dropCase: "drop_cd_case", kind: .music),
            DeviceSkin(id: .terminalBlack, name: "Terminal", family: .wide, screens: [rect(0.0439, 0.1134, 0.9561, 0.7353)],
                       dropMedia: "drop_floppy", dropAnimation: .floppyBoot, dropCase: nil, kind: .computer),
        ]
        return Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    }()

    /// The shell colour at the device's edge, sampled from its art. The
    /// widget fills its whole tile with it, so the device *is* the widget
    /// (edge to edge, iOS's own rounded corners) instead of sitting in a box.
    var bodyColor: TVColor {
        switch id {
        case .crtSilver: return TVColor(hex: 0x9A9B9C)
        case .crtBlack: return TVColor(hex: 0x222022)
        case .pocketHeartWhite: return TVColor(hex: 0xCFCFD0)
        case .pocketPink: return TVColor(hex: 0xE393B6)
        case .arcadePink: return TVColor(hex: 0xF8A5CE)
        case .pixelArcadeWhite: return TVColor(hex: 0x1C1C1D)
        case .arcadeMetal: return TVColor(hex: 0x929399)
        case .mp3Classic: return TVColor(hex: 0xDFE1E2)
        case .dualClearCyan: return TVColor(hex: 0xC4C3CD)
        case .dualClearPink: return TVColor(hex: 0xEBAACB)
        case .dualRedNavy: return TVColor(hex: 0x23314B)
        case .cyberClear: return TVColor(hex: 0xC3C0C7)
        case .musicDeckSilver: return TVColor(hex: 0xB5B6B8)
        case .terminalBlack: return TVColor(hex: 0x262728)
        }
    }

    /// How much a full-bleed widget enlarges the tile art. The art already
    /// carries the shell to every edge, so this only trims the soft border; a
    /// screen always keeps a small margin inside the tile.
    var fillZoom: CGFloat {
        let reach = screens.map { max(0.5 - $0.minX, $0.maxX - 0.5, 0.5 - $0.minY, $0.maxY - 0.5) }.max() ?? 0.5
        return max(1, min(1.05, 0.5 / min(reach + 0.03, 0.5)))
    }

    /// Picker order: square devices, then wide ones.
    static let ordered: [DeviceSkin] = DeviceSkinID.allCases.map { $0.skin }
}

/// The 67 individual stickers (`stk_<id>`), 288 × 288 transparent PNGs.
enum StickerCatalog {
    static let cuteComic = ["angel_wings", "axolotl", "bunny_black", "butterfly_blue", "butterfly_pink", "cat_bow", "cherries_bow",
                            "daisy", "flip_phone", "frog_charm", "frog_headphones", "frog_heart", "frog_sleep", "frog_smile",
                            "glitter_star", "jelly_heart", "music_note", "pager", "panda", "pig", "spider_comic", "spider_dangling",
                            "spider_hood_hero", "web_heart_red", "web_pixel"]
    static let retro = ["bat", "bunny", "cassette", "cd", "checker_flag", "cherries", "chrome_heart", "chrome_star", "cloud",
                        "controller", "diary", "envelope", "floppy", "flower_charm", "flower_pixel", "ghost_bow", "headphones",
                        "heart_broken", "heart_pink", "key", "kiss", "lightning", "moon", "mushroom_purple", "opal_butterfly",
                        "outline_heart", "pink_bow", "potion", "purple_star", "rhinestone_heart", "robot", "safety_pin", "skull",
                        "sleepy_cat", "smiley", "sparkle", "speech_bubble", "star_blue", "star_yellow", "strawberry", "web_heart",
                        "winged_heart"]
    static let all = cuteComic + retro

    static func assetName(_ id: String) -> String { "stk_\(id)" }
    static func displayName(_ id: String) -> String { id.replacingOccurrences(of: "_", with: " ") }
}
