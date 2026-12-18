import SwiftUI

/// Draws one device: screen content clipped by the device's screen masks,
/// the frame overlay on top, then stickers above the shell. Always keeps the
/// art's own aspect ratio (never stretched). Used by the app and the widget.
struct SkinDeviceView<Screen: View>: View {
    let skin: DeviceSkin
    var stickers: [PlacedSticker] = []
    /// The shell fills the whole canvas (widgets) instead of floating.
    var fullBleed = false
    /// Content for screen `index` (0 = main) at the given size in points.
    @ViewBuilder var screen: (_ index: Int, _ size: CGSize) -> Screen

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                screens(in: size)
                ArtImage.image(fullBleed ? skin.tileAsset : skin.frameAsset)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .accessibilityHidden(true)
                StickerLayer(stickers: stickers, canvas: size)
            }
            .frame(width: size.width, height: size.height)
        }
        .aspectRatio(skin.family.aspect, contentMode: .fit)
    }

    private func screens(in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(skin.screens.enumerated()), id: \.offset) { index, rect in
                let frame = CGRect(x: rect.minX * size.width, y: rect.minY * size.height,
                                   width: rect.width * size.width, height: rect.height * size.height)
                // A little overscan: the frame's bezel hides the edges.
                screen(index, frame.size)
                    .frame(width: frame.width + 4, height: frame.height + 4)
                    .clipped()
                    .overlay(ScreenGlass(kind: skin.kind, size: frame.size))
                    .position(x: frame.midX, y: frame.midY)
            }
            // Glass sits *inside* the bezel: a soft shadow along the real
            // edge of each screen opening (from the mask), so the screen
            // reads as recessed rather than a flat sticker.
            innerShadow(in: size)
        }
        .frame(width: size.width, height: size.height)
        .mask {
            ZStack {
                ArtImage.image(skin.maskAsset).resizable().luminanceToAlpha()
                if let second = skin.secondaryMaskAsset {
                    ArtImage.image(second).resizable().luminanceToAlpha()
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func innerShadow(in size: CGSize) -> some View {
        let radius = max(1.5, min(size.width, size.height) * 0.012)
        return Rectangle()
            .fill(Color.black.opacity(0.55))
            .overlay {
                ZStack {
                    ArtImage.image(skin.maskAsset).resizable().luminanceToAlpha()
                    if let second = skin.secondaryMaskAsset {
                        ArtImage.image(second).resizable().luminanceToAlpha()
                    }
                }
                .blendMode(.destinationOut)
            }
            .compositingGroup()
            .blur(radius: radius)
            .offset(y: radius * 0.6)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
    }
}

/// A screen's glass: darker toward the edges (deeper on tube TVs) and a soft
/// diagonal reflection across the top, like the glossy shells around it.
struct ScreenGlass: View {
    let kind: DeviceSkin.Kind
    let size: CGSize

    var body: some View {
        let long = max(size.width, size.height)
        ZStack {
            RadialGradient(colors: [.clear, .black.opacity(kind == .tv ? 0.38 : 0.2)], center: .center,
                           startRadius: long * (kind == .tv ? 0.28 : 0.38), endRadius: long * 0.72)
            LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0),
                                   .init(color: .white.opacity(0.07), location: 0.34),
                                   .init(color: .clear, location: 0.36)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .blendMode(.screen)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Stickers in z order, positioned on normalized coordinates.
struct StickerLayer: View {
    let stickers: [PlacedSticker]
    let canvas: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(stickers.sorted { $0.z < $1.z }) { sticker in
                CatalogStickerImage(stickerID: sticker.stickerID)
                    .frame(width: sticker.size * canvas.width, height: sticker.size * canvas.width)
                    .rotationEffect(.degrees(sticker.rotation))
                    .position(x: sticker.x * canvas.width, y: sticker.y * canvas.height)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CatalogStickerImage: View {
    let stickerID: String

    var body: some View {
        ArtImage.image(StickerCatalog.assetName(stickerID))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
    }
}

/// The screen of a device: palette, backdrop and the current content in the
/// chosen style. Text sizes scale with the screen so it stays readable from
/// the small widget up to the full-screen preview.
struct DeviceScreenView: View {
    let content: ScreenContent
    let look: DeviceLook
    /// 0 = main screen; 1 = the little second display on dual consoles.
    var index: Int = 0
    var size: CGSize
    var artwork: CGImage?
    var photo: CGImage?
    /// The original lyric styles (11 presets, size, position, alignment,
    /// colours, transition). nil: simple built-in lyric line.
    var lyricsStyle: LyricsStyle?

    private var ink: Color { look.palette.ink }
    private var base: CGFloat { min(size.width, size.height * 1.6) }

    var body: some View {
        ZStack {
            backdrop
            if index == 0 {
                main
                    .padding(.horizontal, size.width * 0.07)
                    .padding(.vertical, size.height * 0.08)
            } else {
                secondary
            }
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(ink)
    }

    // MARK: Backdrop

    @ViewBuilder
    private var backdrop: some View {
        ZStack {
            look.palette.background
            if let asset = look.backdrop.patternAsset {
                Image(asset).resizable(resizingMode: .tile).opacity(look.palette.isDark ? 0.18 : 0.28)
            }
            if look.backdrop == .scanlines {
                Scanlines(color: ink.opacity(0.09))
            }
            if (look.backdrop == .photo || look.style == .photo), index == 0, let photo {
                Image(decorative: photo, scale: 1).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            }
        }
    }

    // MARK: Main screen

    @ViewBuilder
    private var main: some View {
        switch content.kind {
        case .connect:
            VStack(spacing: base * 0.04) {
                Image(systemName: "music.note").font(.system(size: base * 0.16, weight: .bold))
                Text(content.title).font(look.font.font(size: base * 0.1)).multilineTextAlignment(.center)
            }
            .minimumScaleFactor(0.5)
        case .idle:
            VStack(spacing: base * 0.03) {
                Text(look.style == .terminal ? "> idle_" : "zz").font(look.font.font(size: base * 0.14))
                Text(content.title).font(look.font.font(size: base * 0.08, weight: .semibold)).opacity(0.75)
            }
            .minimumScaleFactor(0.5)
        case .message:
            messageView
        case .song:
            songView
        }
    }

    private var messageView: some View {
        VStack(alignment: .leading, spacing: base * 0.03) {
            if !content.subtitle.isEmpty {
                Text(content.subtitle).font(look.font.font(size: base * 0.07, weight: .semibold)).opacity(0.75).lineLimit(1)
            }
            Text(content.title).font(look.font.font(size: base * 0.1)).lineLimit(5).minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(onPhotoInk)
    }

    @ViewBuilder
    private var songView: some View {
        ZStack(alignment: .topTrailing) {
            Group {
            switch look.style {
            case .song: titleStack(alignment: .center, titleScale: 0.13)
            case .artwork: artworkLayout
            case .pixel: pixelLayout
            case .photo: titleStack(alignment: .bottomLeading, titleScale: 0.11).foregroundStyle(onPhotoInk)
            case .minimal: titleStack(alignment: .bottomLeading, titleScale: 0.08)
            case .terminal: terminalLayout
            case .lyrics: lyricsLayout
            }
            }
            // The "same song" badge is wide; keep the title below it, not under it.
            .padding(.top, content.sharedWith == nil ? 0 : base * 0.17)
            badges
        }
    }

    private var onPhotoInk: Color {
        (look.style == .photo || look.backdrop == .photo) && photo != nil ? .white : ink
    }

    private func titleStack(alignment: Alignment, titleScale: CGFloat) -> some View {
        let horizontal: HorizontalAlignment = alignment == .center ? .center : .leading
        return VStack(alignment: horizontal, spacing: base * 0.025) {
            Text(content.title)
                .font(look.font.font(size: base * titleScale))
                .lineLimit(2)
                .minimumScaleFactor(0.5)
            Text(content.subtitle)
                .font(look.font.font(size: base * titleScale * 0.66, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .opacity(0.75)
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    @ViewBuilder
    private var artworkLayout: some View {
        if let artwork {
            let wide = size.width > size.height * 1.25
            let layout = wide ? AnyLayout(HStackLayout(spacing: base * 0.05)) : AnyLayout(VStackLayout(spacing: base * 0.03))
            layout {
                Image(decorative: artwork, scale: 1).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: base * 0.03, style: .continuous))
                    .frame(maxWidth: wide ? size.height * 0.8 : size.width * 0.6, maxHeight: wide ? size.height * 0.8 : size.height * 0.62)
                VStack(alignment: wide ? .leading : .center, spacing: base * 0.015) {
                    Text(content.title).font(look.font.font(size: base * (wide ? 0.1 : 0.075))).lineLimit(2).minimumScaleFactor(0.5)
                    Text(content.subtitle).font(look.font.font(size: base * (wide ? 0.07 : 0.055), weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.6).opacity(0.75)
                }
                .multilineTextAlignment(wide ? .leading : .center)
                .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            titleStack(alignment: .center, titleScale: 0.13)
        }
    }

    private var pixelLayout: some View {
        VStack(alignment: .leading, spacing: base * 0.03) {
            Text(content.isPlaying ? "▶ NOW PLAYING" : "❚❚ PAUSED")
                .font(.system(size: base * 0.06, weight: .heavy, design: .monospaced)).opacity(0.7)
            Text(content.title.uppercased())
                .font(.system(size: base * 0.12, weight: .heavy, design: .monospaced))
                .lineLimit(2).minimumScaleFactor(0.45)
            Text(content.subtitle.uppercased())
                .font(.system(size: base * 0.07, weight: .bold, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.5).opacity(0.75)
            Spacer(minLength: 0)
            PixelMeter(on: content.isPlaying).frame(height: base * 0.05)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var terminalLayout: some View {
        VStack(alignment: .leading, spacing: base * 0.02) {
            Text("> now_playing").opacity(0.7)
            Text(content.title).font(.system(size: base * 0.1, weight: .bold, design: .monospaced)).lineLimit(2).minimumScaleFactor(0.5)
            Text("  \(content.subtitle)").lineLimit(1).minimumScaleFactor(0.6).opacity(0.8)
            Text(content.isPlaying ? "_" : "[paused]").opacity(0.7)
        }
        .font(.system(size: base * 0.07, weight: .semibold, design: .monospaced))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var badges: some View {
        VStack(alignment: .trailing, spacing: base * 0.02) {
            if content.isSimulated {
                Text("DEMO").font(.system(size: base * 0.045, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, base * 0.02).padding(.vertical, base * 0.006)
                    .overlay(Capsule().stroke(lineWidth: 1))
            }
            if let name = content.sharedWith {
                Text("♪ same song · \(name)")
                    .font(.system(size: base * 0.05, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, base * 0.025).padding(.vertical, base * 0.008)
                    .background(Capsule().fill(ink.opacity(0.14)))
            }
        }
        // Clear of rounded screen corners (CRTs curve a lot at the top right).
        .padding(.top, base * 0.03)
        .padding(.trailing, base * 0.07)
        .foregroundStyle(onPhotoInk)
    }

    // MARK: Second screen (dual consoles)

    private var secondary: some View {
        let symbol: String = {
            if content.sharedWith != nil { return "♡" }
            switch content.kind {
            case .song: return content.isPlaying ? "♪" : "❚❚"
            case .message: return "✉︎"
            case .connect: return "?"
            case .idle: return "zz"
            }
        }()
        return Text(symbol)
            .font(.system(size: min(size.width, size.height) * 0.5, weight: .heavy, design: .monospaced))
            .minimumScaleFactor(0.4)
    }
}

/// Eight pixel blocks; lit while playing.
struct PixelMeter: View {
    var on: Bool

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: geo.size.height * 0.4) {
                ForEach(0..<8, id: \.self) { i in
                    Rectangle().opacity(on ? (i < 6 ? 0.9 : 0.3) : 0.25)
                }
            }
        }
    }
}

struct Scanlines: View {
    var color: Color

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(color))
                y += 3
            }
        }
    }
}

// MARK: - Lyrics

extension DeviceScreenView {
    @ViewBuilder
    var lyricsLayout: some View {
        let size = base * look.lyricSize.scale
        if let line = content.lyricLine, let lyricsStyle {
            // The original renderer, laid out on its 370 × 287 screen and scaled
            // to this device's screen.
            // The canvas takes this screen's shape (at least 370 × 287), so
            // backdrops such as Neon's dim fill the whole screen, never a box.
            let scale = min(self.size.width / 370, self.size.height / 287)
            let canvas = CGSize(width: self.size.width / scale, height: self.size.height / scale)
            LyricsLinesView(line: line, next: content.nextLyricLine, style: lyricsStyle,
                            lightBackground: !look.palette.isDark, lineProgress: content.lineProgress,
                            animates: true, language: content.lyricLanguage)
                .frame(width: canvas.width, height: canvas.height)
                .scaleEffect(scale)
                .frame(width: self.size.width, height: self.size.height)
        } else if let line = content.lyricLine {
            VStack(alignment: .leading, spacing: base * 0.04) {
                LyricLineView(line: line, progress: content.lineProgress, motion: look.lyricMotion,
                              font: look.font.font(size: size), ink: ink, songLanguage: content.lyricLanguage)
                if let next = content.nextLyricLine, !next.isEmpty {
                    LyricLineView(line: next, progress: 1, motion: .none,
                                  font: look.font.font(size: size * 0.62, weight: .semibold), ink: ink,
                                  songLanguage: content.lyricLanguage, maxLines: 2)
                        .opacity(0.45)
                }
                Spacer(minLength: 0)
                Text("\(content.title) · \(content.subtitle)")
                    .font(look.font.font(size: base * 0.05, weight: .semibold))
                    .lineLimit(1).opacity(0.6)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(spacing: base * 0.03) {
                Text(content.title).font(look.font.font(size: base * 0.11)).lineLimit(2).minimumScaleFactor(0.5)
                Text(content.subtitle).font(look.font.font(size: base * 0.07, weight: .semibold)).lineLimit(1).opacity(0.75)
                if let note = content.lyricsNote {
                    Text(note).font(.system(size: base * 0.045, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).opacity(0.55)
                        .padding(.top, base * 0.02)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One lyric line in any script, with its arrival style.
///
/// - Direction comes from the line itself (first strong character), so an
///   Arabic or Hebrew line is right-aligned and a mixed line keeps the
///   direction of its first word. Bidi reordering inside the line is done by
///   the text system.
/// - The line is typeset in its own language (Japanese vs Chinese glyphs).
/// - Karaoke and typewriter colour parts of ONE shaped string instead of
///   cutting or masking it: Arabic letters stay joined, wrapping never jumps,
///   CJK/Thai break where they should, and right-to-left lines fill from the
///   right. Splits fall on whole characters (emoji, Hangul, conjuncts).
/// - Fonts without a script's glyphs fall back to the system font for it.
struct LyricLineView: View {
    let line: String
    let progress: Double
    let motion: LyricMotion
    let font: Font
    let ink: Color
    var songLanguage: String?
    var maxLines = 3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let direction = LyricText.direction(of: line)
        ZStack(alignment: .topLeading) {
            styled
                .id(line)
                .transition(transition)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, direction == .rightToLeft ? .rightToLeft : .leftToRight)
        .animation(reduceMotion || motion == .none ? nil : .easeInOut(duration: 0.35), value: line)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(line))
    }

    private var styled: some View {
        var text = Text(Self.attributed(line, progress: progress, motion: reduceMotion && motion == .typewriter ? .none : motion,
                                        ink: ink))
            .font(font)
        if let language = LyricText.language(of: line, song: songLanguage) {
            text = text.typesettingLanguage(Locale.Language(identifier: language))
        }
        return text
            .lineLimit(maxLines)
            .minimumScaleFactor(0.45)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The whole line as one string; only colours differ between the sung part
    /// and the rest.
    static func attributed(_ line: String, progress: Double, motion: LyricMotion, ink: Color) -> AttributedString {
        switch motion {
        case .karaoke, .typewriter:
            let (sung, rest) = LyricText.split(line, progress: motion == .typewriter ? min(progress * 1.6, 1) : progress)
            var done = AttributedString(String(sung))
            done.foregroundColor = ink
            var tail = AttributedString(String(rest))
            tail.foregroundColor = motion == .karaoke ? ink.opacity(0.35) : .clear
            return done + tail
        case .fade, .slide, .none:
            var all = AttributedString(line)
            all.foregroundColor = ink
            return all
        }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        switch motion {
        case .slide: return .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity))
        case .none: return .identity
        default: return .opacity
        }
    }
}
