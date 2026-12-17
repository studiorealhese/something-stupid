import SwiftUI

/// Screen clip from `Design/v2/02_tv_core/12_screen_mask.svg`. Coordinates are canvas units; `origin`
/// shifts the shape so it can clip a view that starts at the screen's corner.
struct ScreenMaskShape: Shape {
    var canvasScale: CGFloat
    var origin: CGPoint = .zero

    func path(in rect: CGRect) -> Path {
        let k = canvasScale
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - origin.x) * k, y: (y - origin.y) * k) }
        var path = Path()
        // M326 385 Q337 350 382 349 Q599 336 815 349 Q865 354 869 392
        // L829 687 Q822 716 785 719 H416 Q379 715 367 686 Z
        path.move(to: p(326, 385))
        path.addQuadCurve(to: p(382, 349), control: p(337, 350))
        path.addQuadCurve(to: p(815, 349), control: p(599, 336))
        path.addQuadCurve(to: p(869, 392), control: p(865, 354))
        path.addLine(to: p(829, 687))
        path.addQuadCurve(to: p(785, 719), control: p(822, 716))
        path.addLine(to: p(416, 719))
        path.addQuadCurve(to: p(367, 686), control: p(379, 715))
        path.closeSubpath()
        return path
    }

    /// The mask for a view laid out over exactly the screen bounds.
    static func local(scale: CGFloat) -> ScreenMaskShape {
        ScreenMaskShape(canvasScale: scale, origin: TVCanvasSpec.screenBounds.origin)
    }
}

/// The layered TV's screen outline as a path (used by `DeviceGeometry`).
enum ScreenMaskPath {
    static func path(scale k: CGFloat, origin: CGPoint) -> Path {
        ScreenMaskShape(canvasScale: k, origin: origin).path(in: .zero)
    }
}

/// What the TV screen shows, laid out at `TVCanvasSpec.screenDesignSize` and
/// scaled up to the screen's size in the canvas (`size`). Callers scale it to
/// the TV's size. The
/// background (photo, video, pattern) is supplied by the caller because the
/// app plays video while the widget shows a still frame.
struct TVScreenView<Background: View>: View {
    var state: ScreenState
    var backgroundConfig: ScreenBackground
    var screenColor: TVColor
    var lyricsStyle: LyricsStyle
    var artwork: CGImage?
    /// 0…1 through the current lyric line (word highlight, typewriter).
    var lineProgress: Double = 0.5
    /// Animate lyric changes (app only).
    var animatesLyrics: Bool = false
    /// Screen geometry of the device (layered TV when nil).
    var geometry: DeviceGeometry? = nil
    @ViewBuilder var background: () -> Background

    static var size: CGSize { TVCanvasSpec.screenBounds.size }
    static var designSize: CGSize { TVCanvasSpec.screenDesignSize }

    /// Screen size in canvas units.
    private var size: CGSize { geometry?.screenRect.size ?? Self.size }
    /// Layout size (screen points) before scaling up to `size`.
    private var designSize: CGSize { geometry?.screenDesignSize ?? Self.designSize }
    private var contentScale: CGFloat { size.width / max(designSize.width, 1) }
    /// Glossy and console screens are black glass with a pixel-style display font.
    private var isDisplayGlass: Bool { geometry?.device.isRaster ?? false }
    private var face: Font.Design { isDisplayGlass ? .monospaced : .rounded }
    /// Display glass is near-black whatever the layered TV's screen colour is.
    private var glass: TVColor { isDisplayGlass ? TVColor(hex: 0x0B0B0B) : screenColor }

    var body: some View {
        screenContent
            .frame(width: designSize.width, height: designSize.height)
            .scaleEffect(contentScale)
            .frame(width: size.width, height: size.height)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
    }

    private var screenContent: some View {
        ZStack {
            if state.kind == .off {
                OffGlass()
            } else {
                glass.color
                if hasMediaBackground {
                    background()
                        .frame(width: designSize.width, height: designSize.height)
                        .modifier(BrightnessModifier(value: backgroundConfig.brightness))
                        .clipped()
                    Color.black.opacity(backgroundConfig.dim)
                }
                content
                    .foregroundStyle(textColor)
                if state.isSimulated {
                    DemoBadge(light: lightText)
                }
                if let badge = state.sharedListening, state.kind == .song || state.kind == .together {
                    SharedListeningBadgeView(badge: badge, light: lightText)
                }
            }
        }
        .frame(width: designSize.width, height: designSize.height)
        .clipped()
    }

    private var hasMediaBackground: Bool {
        switch backgroundConfig.kind {
        case .plain: return false
        case .photos: return !backgroundConfig.photos.isEmpty
        case .video: return backgroundConfig.video != nil
        case .pattern: return true
        }
    }

    private var lightText: Bool {
        hasMediaBackground ? (backgroundConfig.prefersLightText || backgroundConfig.kind != .pattern) : glass.isDark
    }

    private var textColor: Color { lightText ? .white : Color(white: TVCanvasSpec.inkGray) }

    @ViewBuilder
    private var content: some View {
        switch state.kind {
        case .off:
            EmptyView()
        case .connect:
            VStack(spacing: 6) {
                Text(state.title).font(.system(size: 26, weight: .bold, design: face))
                Text(state.subtitle).font(.system(size: 18, design: face)).opacity(0.75)
            }
            .multilineTextAlignment(.center)
            .padding(24)
        case .idle:
            VStack(spacing: 8) {
                Text(state.title).font(.system(size: 30, weight: .bold, design: .monospaced))
                Text(state.subtitle).font(.system(size: 17, design: face)).opacity(0.75)
            }
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding(24)
        case .song, .together:
            switch state.displayMode {
            case .song: songCard
            case .album: albumCard
            case .lyrics: lyrics
            }
        }
    }

    private var songCard: some View {
        VStack(spacing: 8) {
            if !state.channelLabel.isEmpty {
                Text(state.channelLabel.uppercased())
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .tracking(2)
                    .opacity(0.7)
            }
            Text(state.title)
                .font(.system(size: 30, weight: .bold, design: face))
                .lineLimit(2)
            Text(state.subtitle)
                .font(.system(size: 19, design: face))
                .lineLimit(1)
                .opacity(0.8)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.55)
        .padding(.horizontal, 28)
    }

    private var albumCard: some View {
        VStack(spacing: 10) {
            Group {
                if let artwork {
                    Image(decorative: artwork, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    VinylIcon()
                }
            }
            .frame(width: 128, height: 128)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(textColor.opacity(0.9), lineWidth: 3))
            Text(state.title)
                .font(.system(size: 21, weight: .bold, design: face))
                .lineLimit(1)
            Text(state.subtitle)
                .font(.system(size: 15, design: face))
                .lineLimit(1)
                .opacity(0.8)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 26)
    }

    @ViewBuilder
    private var lyrics: some View {
        if let line = state.lyricLine, !line.isEmpty {
            LyricsLinesView(line: line, next: state.nextLyricLine, style: lyricsStyle,
                            lightBackground: !lightText, lineProgress: lineProgress, animates: animatesLyrics)
        } else {
            VStack(spacing: 8) {
                Text(state.title).font(.system(size: 24, weight: .bold, design: face)).lineLimit(2)
                Text("Lyrics aren't available for this song")
                    .font(.system(size: 15, design: face))
                    .opacity(0.75)
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .padding(26)
        }
    }

    private var accessibilityText: String {
        switch state.kind {
        case .off: return "Screen off"
        case .connect, .idle: return "\(state.title). \(state.subtitle)"
        case .song, .together:
            var parts = [state.channelLabel, state.title, state.subtitle]
            if state.displayMode == .lyrics, let line = state.lyricLine { parts.append(line) }
            if let badge = state.sharedListening { parts.insert(badge.text, at: 0) }
            if state.isSimulated { parts.append("Demo data") }
            return parts.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }
}

extension TVScreenView where Background == EmptyView {
    init(state: ScreenState, backgroundConfig: ScreenBackground, screenColor: TVColor, lyricsStyle: LyricsStyle,
         artwork: CGImage? = nil, lineProgress: Double = 0.5, animatesLyrics: Bool = false) {
        self.init(state: state, backgroundConfig: backgroundConfig, screenColor: screenColor, lyricsStyle: lyricsStyle,
                  artwork: artwork, lineProgress: lineProgress, animatesLyrics: animatesLyrics) { EmptyView() }
    }
}

/// Dark glass with a glint, from `05_music_states/off.svg`.
private struct OffGlass: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: TVCanvasSpec.inkGray)
            // The glint from `14_screen_reflection.svg`, in light grey on dark glass.
            Path { p in
                p.move(to: CGPoint(x: 25, y: 66))
                p.addQuadCurve(to: CGPoint(x: 72, y: 27), control: CGPoint(x: 33, y: 33))
                p.move(to: CGPoint(x: 34, y: 86))
                p.addLine(to: CGPoint(x: 38, y: 77))
                p.move(to: CGPoint(x: 319, y: 250))
                p.addQuadCurve(to: CGPoint(x: 349, y: 225), control: CGPoint(x: 343, y: 243))
            }
            .stroke(Color(white: 0x55 / 255.0), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }
}

private struct DemoBadge: View {
    var light: Bool
    var body: some View {
        Text("DEMO")
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .tracking(1.5)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(light ? Color.black : Color.white)
            .background(RoundedRectangle(cornerRadius: 4).fill(light ? Color.white.opacity(0.85) : Color.black.opacity(0.75)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, 22)
            .padding(.trailing, 30)
    }
}

/// "Same frequency ♡" in the top-left corner of the screen (opposite DEMO).
struct SharedListeningBadgeView: View {
    var badge: SharedListeningBadge
    /// True when the screen behind is dark.
    var light: Bool

    var body: some View {
        let ink = light ? Color.white : Color(white: TVCanvasSpec.inkGray)
        let paper = light ? Color(white: TVCanvasSpec.inkGray) : Color.white
        Text(badge.text)
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, badge.style == .text ? 0 : 9)
            .padding(.vertical, 3)
            .foregroundStyle(badge.style == .pill ? paper : ink)
            .background {
                switch badge.style {
                case .pill: Capsule().fill(ink)
                case .outline: Capsule().stroke(ink, lineWidth: 2)
                case .text: EmptyView()
                }
            }
            .frame(maxWidth: 230, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 20)
            .padding(.leading, 30)
            .accessibilityHidden(true)
    }
}

/// Simple record drawn when there is no album art.
struct VinylIcon: View {
    var body: some View {
        ZStack {
            Color(white: 0.93)
            Circle().fill(Color(white: 0.12)).padding(14)
            Circle().stroke(Color(white: 0.45), lineWidth: 3).padding(34)
            Circle().fill(Color.white).frame(width: 22, height: 22)
        }
    }
}

/// `value` < 1 darkens multiplicatively, > 1 brightens.
struct BrightnessModifier: ViewModifier {
    var value: Double
    func body(content: Content) -> some View {
        if value < 1 {
            content.colorMultiply(Color(white: max(value, 0)))
        } else {
            content.brightness(min((value - 1) * 0.6, 0.5))
        }
    }
}

/// A tiling pattern from `14_backgrounds` (256 pt tiles).
struct PatternFill: View {
    var pattern: TVPatternID

    var body: some View {
        Image(pattern.assetName)
            .resizable(resizingMode: .tile)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
