import CoreGraphics
import Foundation

// MARK: - Screen background (photos, video, patterns)

/// A photo or video the user picked for the TV screen. Files live in the App
/// Group media folder and never leave the device.
struct MediaItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case photo, video }

    var id: String = UUID().uuidString
    var kind: Kind
    /// Original file (photo as imported, or the copied movie).
    var fileName: String
    /// Still frame for videos (used by the widget and as a placeholder).
    var posterFileName: String?
    var pixelWidth: Int
    var pixelHeight: Int
    /// Visible part of the media, normalized; its pixel aspect matches the screen.
    var crop: NormalizedRect = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
    /// Pre-cropped, screen-sized JPEG the widget can decode cheaply.
    var renderedFileName: String?

    var pixelSize: PixelSize { PixelSize(width: pixelWidth, height: pixelHeight) }
}

struct ScreenBackground: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case plain, photos, video, pattern
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .plain: return "Plain"
            case .photos: return "Photos"
            case .video: return "Video"
            case .pattern: return "Patterns"
            }
        }
    }

    var kind: Kind = .plain
    var photos: [MediaItem] = []
    var video: MediaItem?
    var pattern: TVPatternID = .dots
    /// 0.5 … 1.5, multiplies the media brightness.
    var brightness: Double = 1.0
    /// 0 … 0.8, black overlay behind text.
    var dim: Double = 0.3
    /// Seconds per photo when several are chosen.
    var slideshowInterval: Double = 8

    static let brightnessRange: ClosedRange<Double> = 0.5...1.5
    static let dimRange: ClosedRange<Double> = 0...0.8

    /// True when the screen shows media or a dark pattern, so text should be light.
    var prefersLightText: Bool {
        switch kind {
        case .plain: return false
        case .photos: return !photos.isEmpty
        case .video: return video != nil
        case .pattern: return pattern.isDark || dim >= 0.35
        }
    }

    func sanitized() -> ScreenBackground {
        var copy = self
        copy.brightness = brightness.isFinite ? min(max(brightness, Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound) : 1
        copy.dim = dim.isFinite ? min(max(dim, Self.dimRange.lowerBound), Self.dimRange.upperBound) : 0.3
        copy.slideshowInterval = slideshowInterval.isFinite ? min(max(slideshowInterval, 3), 60) : 8
        return copy
    }
}

// MARK: - Lyrics style

enum LyricsPreset: String, Codable, CaseIterable, Identifiable {
    case classicKaraoke, handwritten, vintageCaptions, minimalCentered, typewriter, softCinematic, wordHighlight
    /// Lines scroll up like a lyrics app (in the app; the widget shows one line).
    case rolling
    /// Chunky words pop in, one by one, in bright colours.
    case colorPop
    /// Glowing sign letters.
    case neon
    /// Bold words stack up; the newest word is huge.
    case poster

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classicKaraoke: return "Classic karaoke"
        case .handwritten: return "Handwritten"
        case .vintageCaptions: return "Vintage captions"
        case .minimalCentered: return "Minimal centered"
        case .typewriter: return "Typewriter"
        case .softCinematic: return "Soft cinematic"
        case .wordHighlight: return "Word highlight"
        case .rolling: return "Rolling lyrics"
        case .colorPop: return "Colour pop"
        case .neon: return "Neon"
        case .poster: return "Poster"
        }
    }
}

struct LyricsStyle: Codable, Hashable {
    enum TextSize: String, Codable, CaseIterable, Identifiable {
        case small, medium, large
        var id: String { rawValue }
        var displayName: String { rawValue.capitalized }
        /// Point size in canvas units (the screen is 370 × 287).
        var points: CGFloat {
            switch self {
            case .small: return 24
            case .medium: return 30
            case .large: return 38
            }
        }
    }

    enum Position: String, Codable, CaseIterable, Identifiable {
        case top, center, bottom
        var id: String { rawValue }
        var displayName: String { rawValue.capitalized }
    }

    enum Alignment: String, Codable, CaseIterable, Identifiable {
        case leading, center, trailing
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .leading: return "Left"
            case .center: return "Center"
            case .trailing: return "Right"
            }
        }
    }

    enum ColorMode: String, Codable, CaseIterable, Identifiable {
        case automatic, light, dark, custom
        var id: String { rawValue }
        var displayName: String { rawValue.capitalized }
    }

    enum Transition: String, Codable, CaseIterable, Identifiable {
        case fade, slide, typewriter, none
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .fade: return "Fade"
            case .slide: return "Slide up"
            case .typewriter: return "Typewriter"
            case .none: return "None"
            }
        }
    }

    var preset: LyricsPreset = .classicKaraoke
    var size: TextSize = .medium
    var position: Position = .center
    var alignment: Alignment = .center
    var colorMode: ColorMode = .automatic
    var customColor: TVColor = .ink
    var highlightColor: TVColor = .ink
    var transition: Transition = .fade
    /// Extra dimming behind lyrics, 0 … 0.8 (on top of the background dim).
    var backgroundDim: Double = 0
    var showNextLine: Bool = true

    static let `default` = LyricsStyle()

    /// The look each preset starts from. Users can change everything afterwards.
    static func defaults(for preset: LyricsPreset) -> LyricsStyle {
        var s = LyricsStyle()
        s.preset = preset
        switch preset {
        case .classicKaraoke:
            s.transition = .fade
        case .handwritten:
            s.transition = .fade
        case .vintageCaptions:
            s.position = .bottom
            s.size = .small
            s.colorMode = .light
            s.transition = .none
            s.backgroundDim = 0.6
        case .minimalCentered:
            s.transition = .fade
            s.showNextLine = true
        case .typewriter:
            s.alignment = .leading
            s.transition = .typewriter
        case .softCinematic:
            s.colorMode = .light
            s.backgroundDim = 0.55
            s.transition = .fade
        case .wordHighlight:
            s.transition = .none
            s.highlightColor = .ink
        case .rolling:
            s.alignment = .leading
            s.position = .top
            s.transition = .none
            s.showNextLine = false
        case .colorPop:
            s.colorMode = .light
            s.backgroundDim = 0.35
            s.transition = .none
            s.showNextLine = false
        case .neon:
            s.colorMode = .light
            s.backgroundDim = 0.5
            s.transition = .fade
            s.showNextLine = false
        case .poster:
            s.alignment = .leading
            s.size = .large
            s.transition = .none
            s.showNextLine = false
        }
        return s
    }
}

// MARK: - Music

struct TrackInfo: Codable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var artworkURL: URL?
    var durationMs: Int
    /// open.spotify.com link (opens the Spotify app when installed).
    var spotifyURL: URL?
}

enum PlaybackSource: String, Codable {
    /// Real data from the Spotify Web API.
    case spotify
    /// Development data. Always labelled "Demo" on screen.
    case simulated
}

/// One reading of what is playing, with enough to interpolate progress.
struct PlaybackSnapshot: Codable, Hashable {
    var track: TrackInfo?
    var isPlaying: Bool
    var progressMs: Int
    var capturedAt: Date
    var source: PlaybackSource

    /// Playback position at `date`, assuming playback continued normally.
    func progress(at date: Date) -> Int {
        guard let track else { return 0 }
        guard isPlaying else { return min(max(progressMs, 0), track.durationMs) }
        let elapsed = max(0, date.timeIntervalSince(capturedAt)) * 1000
        return min(max(progressMs + Int(elapsed), 0), track.durationMs)
    }

    /// True when the snapshot is too old to describe "now".
    func isStale(at date: Date, maxAge: TimeInterval = 15 * 60) -> Bool {
        date.timeIntervalSince(capturedAt) > maxAge
    }
}

enum ScreenDisplayMode: String, Codable, CaseIterable, Identifiable {
    case song, album, lyrics
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

/// Everything the TV screen needs to draw, independent of where it is drawn
/// (app or widget). Built by `ScreenStateBuilder` in the app.
struct ScreenState: Codable, Hashable {
    enum Kind: String, Codable {
        /// Power off: dark glass.
        case off
        /// Spotify not connected (my channel).
        case connect
        /// Nothing playing / friend offline: "No signal".
        case idle
        /// A song on my channel or a friend's channel.
        case song
        /// Same Frequency: confirmed listening together (never an official Spotify Jam).
        case together
    }

    var kind: Kind
    /// Small caps label above the title, e.g. "MY CHANNEL", "JULES • ON AIR".
    var channelLabel: String = ""
    var title: String = ""
    var subtitle: String = ""
    var track: TrackInfo?
    var displayMode: ScreenDisplayMode = .song
    var lyricLine: String?
    var nextLyricLine: String?
    /// Set when any of the content is simulated; the screen then shows "DEMO".
    var isSimulated: Bool = false
    /// Cached album art in the App Group media folder (for the widget).
    var artworkFileName: String?
    /// Small "Same frequency ♡" indicator on the screen, when the user shows it.
    var sharedListening: SharedListeningBadge?

    static let off = ScreenState(kind: .off)
    static let noSignal = ScreenState(kind: .idle, title: "No signal", subtitle: "Nothing playing")
    static let connect = ScreenState(kind: .connect, title: "Connect Spotify", subtitle: "to tune in")
}

/// The shared-listening indicator drawn in the corner of the TV screen.
struct SharedListeningBadge: Codable, Hashable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        /// Filled pill (ink on light screens, paper on dark ones).
        case pill
        /// Outlined pill.
        case outline
        /// Just the words.
        case text
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .pill: return "Filled"
            case .outline: return "Outline"
            case .text: return "Text only"
            }
        }
    }

    var text: String
    var style: Style = .pill
}

// MARK: - Widget

enum WidgetMode: String, Codable, CaseIterable, Identifiable {
    case floating, classic
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .floating: return "Floating"
        case .classic: return "Classic"
        }
    }
}

struct ClassicBackground: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case color, pattern, photo
        var id: String { rawValue }
        var displayName: String { rawValue.capitalized }
    }

    var kind: Kind = .color
    var color: TVColor = TVColor(hex: 0xEDEDED)
    var pattern: TVPatternID = .dots
    /// Square-ish JPEG in the media folder.
    var photoFileName: String?
}

/// One line of the widget's pre-computed lyric schedule.
struct WidgetLyricEntry: Codable, Hashable {
    var date: Date
    var line: String
    var next: String?
}

/// The single file the widget reads (besides images). Written by the app.
struct WidgetState: Codable, Hashable {
    static let currentVersion = 1

    var version: Int = WidgetState.currentVersion
    var mode: WidgetMode = .floating
    var classicBackground = ClassicBackground()
    var screen: ScreenState = .noSignal
    var screenBackground = ScreenBackground()
    var appearanceScreenColor: TVColor = TVColor(hex: 0xF2F2F2)
    var lyricsStyle: LyricsStyle = .default
    /// Upcoming lyric lines; the widget turns them into timeline entries.
    var lyricSchedule: [WidgetLyricEntry] = []
    /// When the current song is expected to end (the widget then shows idle).
    var playbackEndsAt: Date?
    var unreadNotes: Int = 0
    var unopenedGifts: Int = 0
    /// Bumped whenever the TV body / decoration snapshots are re-rendered.
    var snapshotRevision: Int = 0
    /// Diagnostics: a time stamp the widget draws so refresh latency can be
    /// measured by eye on a real iPhone (Settings → Diagnostics).
    var diagnosticPing: Date?
    /// Device on the stage (nil: written by an older app, layered TV).
    var device: DeviceID?
    var updatedAt: Date = .now

    // Redesign (all optional so older files still decode).
    /// The chosen device of the 14-device collection.
    var skin: DeviceSkinID?
    /// The chosen device's look (stickers, screen style, colours, font).
    var look: DeviceLook?
    /// The device (and its look) for square widgets (small, large) and for
    /// wide widgets (medium, extra large): a device only shows in its shape.
    var squareSkin: DeviceSkinID?
    var squareLook: DeviceLook?
    var wideSkin: DeviceSkinID?
    var wideLook: DeviceLook?
    /// What the screen shows, with the time Spotify reported it.
    var content: ScreenContent?
}
