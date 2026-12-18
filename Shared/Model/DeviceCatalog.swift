import CoreGraphics
import SwiftUI

/// The 14 approved devices from the Widget Collection package
/// (`manifest.json`, schema 2). Each skin is a frame overlay with real screen
/// cut-outs plus a screen mask; screen content is drawn under the frame.
///
/// Art: `dev_<id>_frame` (RGBA, transparent screen), `dev_<id>_mask`
/// (white = visible screen), `dev_<id>_mask2` for a second screen.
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

    /// Values copied from the package manifest. Masks are hand-estimated by
    /// the artist and need checking on a real Home Screen.
    static let all: [DeviceSkinID: DeviceSkin] = {
        let list: [DeviceSkin] = [
            DeviceSkin(id: .crtSilver, name: "Silver CRT", family: .square, screens: [rect(0.1016, 0.0947, 0.9082, 0.7998)],
                       dropMedia: "drop_vhs", dropAnimation: .crtBoot, dropCase: nil, kind: .tv),
            DeviceSkin(id: .crtBlack, name: "Black CRT", family: .square, screens: [rect(0.1133, 0.1299, 0.8857, 0.7598)],
                       dropMedia: "drop_vhs", dropAnimation: .crtBoot, dropCase: nil, kind: .tv),
            DeviceSkin(id: .pocketHeartWhite, name: "White Pocket", family: .square, screens: [rect(0.1240, 0.0898, 0.8857, 0.6699)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .pocketPink, name: "Pink Pocket", family: .square, screens: [rect(0.1191, 0.1699, 0.8799, 0.6104)],
                       dropMedia: "drop_cartridge_pink", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .arcadePink, name: "Pink Arcade", family: .square, screens: [rect(0.0791, 0.1797, 0.9209, 0.7402)],
                       dropMedia: "drop_cartridge_pink", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .pixelArcadeWhite, name: "Pixel Arcade", family: .square, screens: [rect(0.1729, 0.1201, 0.8271, 0.7305)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .arcadeMetal, name: "Metal Arcade", family: .square, screens: [rect(0.1172, 0.1299, 0.8730, 0.6797)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .pixelBoot, dropCase: nil, kind: .arcade),
            DeviceSkin(id: .mp3Classic, name: "Silver MP3", family: .square, screens: [rect(0.1230, 0.0957, 0.8916, 0.4141)],
                       dropMedia: "drop_digital_envelope", dropAnimation: .fileTransfer, dropCase: nil, kind: .music),
            DeviceSkin(id: .dualClearCyan, name: "Clear Cyan", family: .wide,
                       screens: [rect(0.2051, 0.1660, 0.7549, 0.8382), rect(0.7900, 0.2353, 0.9404, 0.5273)],
                       dropMedia: "drop_chip_cyan", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .dualClearPink, name: "Clear Pink", family: .wide,
                       screens: [rect(0.2002, 0.1681, 0.7646, 0.8508), rect(0.7900, 0.2038, 0.9346, 0.5357)],
                       dropMedia: "drop_chip_violet", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .dualRedNavy, name: "Red & Navy", family: .wide,
                       screens: [rect(0.2100, 0.1828, 0.7402, 0.8151), rect(0.8203, 0.1996, 0.9297, 0.3803)],
                       dropMedia: "drop_cartridge_black", dropAnimation: .cartridgeBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .cyberClear, name: "Clear Mono", family: .wide,
                       screens: [rect(0.1396, 0.1765, 0.7402, 0.8046), rect(0.8096, 0.1849, 0.9453, 0.3214)],
                       dropMedia: "drop_chip_cyan", dropAnimation: .chipBoot, dropCase: nil, kind: .handheld),
            DeviceSkin(id: .musicDeckSilver, name: "Music Deck", family: .wide, screens: [rect(0.0449, 0.1702, 0.6797, 0.8487)],
                       dropMedia: "drop_cd", dropAnimation: .discBoot, dropCase: "drop_cd_case", kind: .music),
            DeviceSkin(id: .terminalBlack, name: "Terminal", family: .wide, screens: [rect(0.0400, 0.1429, 0.9600, 0.6723)],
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

    /// Fraction of the art's height the shell covers (opaque rows of the
    /// frame PNG). Wide consoles leave transparent strips above and below.
    var bodyHeight: CGFloat {
        switch id {
        case .dualClearCyan, .terminalBlack: return 434.0 / 476
        case .dualClearPink: return 426.0 / 476
        case .dualRedNavy: return 406.0 / 476
        case .cyberClear: return 402.0 / 476
        case .musicDeckSilver: return 446.0 / 476
        default: return 1
        }
    }

    /// How much the widget enlarges the art so the shell reaches the tile's
    /// edges: enough to close the strips, never so much that a screen is cut
    /// (each screen keeps a small margin inside the tile).
    var fillZoom: CGFloat {
        let reach = screens.map { max(0.5 - $0.minX, $0.maxX - 0.5, 0.5 - $0.minY, $0.maxY - 0.5) }.max() ?? 0.5
        let safe = 0.5 / min(reach + 0.03, 0.5)
        // Square shells: grow 5 % so the art's own outer edge (a thin light
        // anti-aliased line) falls outside the tile and iOS's corner is the edge.
        let wanted = family == .square ? 1.05 : 1 / bodyHeight
        return max(1, min(wanted, safe))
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
