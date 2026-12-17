import CoreGraphics
import SwiftUI

/// What the device's screen shows. Hardware (the frame art) and screen
/// content are separate: every style works on every device.
enum ScreenStyle: String, Codable, CaseIterable, Identifiable, Hashable {
    /// Song title and artist.
    case song
    /// Album artwork, with a small caption.
    case artwork
    /// Chunky pixel LCD text.
    case pixel
    /// One of my photos fills the screen; the song sits on top.
    case photo
    /// Very small type, lots of space.
    case minimal
    /// Green-on-black terminal readout.
    case terminal

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .song: return "Song"
        case .artwork: return "Cover"
        case .pixel: return "Pixel LCD"
        case .photo: return "Photo"
        case .minimal: return "Minimal"
        case .terminal: return "Terminal"
        }
    }
}

/// Screen colours. The shell art is pre-coloured, so "Colors" in the
/// Studio only changes the screen (no material masks exist yet).
enum ScreenPalette: String, Codable, CaseIterable, Identifiable, Hashable {
    case night, paper, lcd, ice, bubblegum, cyber, phosphor, grape

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .night: return "Night"
        case .paper: return "Paper"
        case .lcd: return "LCD"
        case .ice: return "Ice"
        case .bubblegum: return "Bubblegum"
        case .cyber: return "Cyber"
        case .phosphor: return "Phosphor"
        case .grape: return "Grape"
        }
    }

    var background: Color {
        switch self {
        case .night: return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .paper: return Color(red: 0.97, green: 0.97, blue: 0.96)
        case .lcd: return Color(red: 0.66, green: 0.72, blue: 0.58)
        case .ice: return Color(red: 0.80, green: 0.89, blue: 0.99)
        case .bubblegum: return Color(red: 1.0, green: 0.80, blue: 0.89)
        case .cyber: return Color(red: 0.03, green: 0.05, blue: 0.12)
        case .phosphor: return Color(red: 0.02, green: 0.06, blue: 0.03)
        case .grape: return Color(red: 0.20, green: 0.10, blue: 0.32)
        }
    }

    var ink: Color {
        switch self {
        case .night: return .white
        case .paper: return Color(red: 0.07, green: 0.07, blue: 0.08)
        case .lcd: return Color(red: 0.12, green: 0.16, blue: 0.10)
        case .ice: return Color(red: 0.05, green: 0.14, blue: 0.35)
        case .bubblegum: return Color(red: 0.42, green: 0.05, blue: 0.24)
        case .cyber: return Color(red: 0.35, green: 0.95, blue: 1.0)
        case .phosphor: return Color(red: 0.42, green: 1.0, blue: 0.52)
        case .grape: return Color(red: 1.0, green: 0.86, blue: 0.98)
        }
    }

    var isDark: Bool { [.night, .cyber, .phosphor, .grape].contains(self) }
}

/// A texture laid over the screen colour (existing `pattern_*` art) or a photo.
enum ScreenBackdrop: String, Codable, CaseIterable, Identifiable, Hashable {
    case none, dots, grid, stars, checker, scanlines, photo

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .none: return "Plain"
        case .dots: return "Dots"
        case .grid: return "Grid"
        case .stars: return "Stars"
        case .checker: return "Checker"
        case .scanlines: return "Scanlines"
        case .photo: return "Photo"
        }
    }

    /// `pattern_<id>` in Shared/Art.xcassets.
    var patternAsset: String? {
        switch self {
        case .dots, .grid, .stars, .checker: return "pattern_\(rawValue)"
        case .none, .scanlines, .photo: return nil
        }
    }
}

enum ScreenFont: String, Codable, CaseIterable, Identifiable, Hashable {
    case rounded, mono, serif, handwritten, condensed

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .rounded: return "Bubble"
        case .mono: return "Mono"
        case .serif: return "Serif"
        case .handwritten: return "Hand"
        case .condensed: return "Tight"
        }
    }

    func font(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        switch self {
        case .rounded: return .system(size: size, weight: weight, design: .rounded)
        case .mono: return .system(size: size, weight: weight, design: .monospaced)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .handwritten: return .custom("Noteworthy-Bold", size: size * 1.05)
        case .condensed: return .system(size: size, weight: .heavy, design: .default).width(.condensed)
        }
    }
}

/// One sticker on a device. Position and size are normalized to the
/// device art (0…1 of its width/height), so the same placement works in the
/// app, the small widget and the medium widget.
struct PlacedSticker: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    /// Catalog ID (`StickerCatalog`), e.g. "frog_heart".
    var stickerID: String
    /// Centre, normalized to the device art.
    var x: Double
    var y: Double
    /// Width as a fraction of the device art's width.
    var size: Double = 0.24
    var rotation: Double = 0
    var z: Double = 0

    static let minSize = 0.08
    static let maxSize = 0.6
}

/// Everything personal about one device. Kept per device, so switching
/// devices never loses a look.
struct DeviceLook: Codable, Hashable {
    var style: ScreenStyle = .song
    var palette: ScreenPalette = .night
    var backdrop: ScreenBackdrop = .none
    var font: ScreenFont = .rounded
    var stickers: [PlacedSticker] = []
    /// App Group media file used when `backdrop == .photo` or `style == .photo`.
    var photoFileName: String?

    static let maxStickers = 12

    /// Sensible starting look per device so each feels right out of the box.
    static func starter(for id: DeviceSkinID) -> DeviceLook {
        var look = DeviceLook()
        switch id {
        case .pocketPink, .pocketHeartWhite: look.palette = .lcd; look.style = .pixel; look.font = .mono
        case .arcadePink: look.palette = .bubblegum; look.style = .pixel; look.font = .mono
        case .pixelArcadeWhite, .arcadeMetal: look.palette = .night; look.style = .pixel; look.font = .mono
        case .mp3Classic: look.palette = .ice; look.style = .song; look.font = .rounded
        case .terminalBlack: look.palette = .phosphor; look.style = .terminal; look.font = .mono
        case .cyberClear: look.palette = .cyber; look.style = .song; look.font = .mono
        case .dualClearPink: look.palette = .bubblegum; look.style = .artwork
        case .dualClearCyan: look.palette = .cyber; look.style = .artwork
        case .dualRedNavy: look.palette = .night; look.style = .artwork
        case .musicDeckSilver: look.palette = .night; look.style = .artwork
        case .crtSilver, .crtBlack: look.palette = .night; look.style = .song
        }
        return look
    }
}

/// Which device was on the old stage → closest new device (migration).
extension DeviceSkinID {
    init(migrating old: DeviceID) {
        switch old {
        case .glossy, .studio: self = .crtSilver
        case .crt: self = .crtBlack
        case .arcade: self = .arcadeMetal
        case .handheld: self = .dualClearCyan
        case .flip: self = .pocketPink
        case .pager: self = .pocketHeartWhite
        case .music: self = .musicDeckSilver
        }
    }
}

/// What a screen shows right now, independent of style and device.
/// Built from Spotify (or demo) data in the app; stored for the widget.
struct ScreenContent: Codable, Hashable {
    enum Kind: String, Codable {
        /// Spotify isn't connected.
        case connect
        /// Nothing playing / reading is too old.
        case idle
        case song
        /// A Drop's message on screen (revealed gift).
        case message
    }

    var kind: Kind
    var title: String = ""
    var subtitle: String = ""
    var isPlaying: Bool = false
    /// True for demo songs; the screen then says DEMO.
    var isSimulated: Bool = false
    /// Tentative "same song" with a friend (never called a Jam).
    var sharedWith: String?
    /// Cached album art in the App Group media folder.
    var artworkFileName: String?
    /// When this reading was taken (Spotify reading time, not render time).
    var capturedAt: Date = .now

    static let connect = ScreenContent(kind: .connect, title: "Connect Spotify", subtitle: "to show your music")
    static let idle = ScreenContent(kind: .idle, title: "Nothing playing", subtitle: "")
}
