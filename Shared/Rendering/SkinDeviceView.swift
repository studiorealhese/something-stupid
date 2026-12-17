import SwiftUI

/// Draws one device: screen content clipped by the device's screen masks,
/// the frame overlay on top, then stickers above the shell. Always keeps the
/// art's own aspect ratio (never stretched). Used by the app and the widget.
struct SkinDeviceView<Screen: View>: View {
    let skin: DeviceSkin
    var stickers: [PlacedSticker] = []
    /// Content for screen `index` (0 = main) at the given size in points.
    @ViewBuilder var screen: (_ index: Int, _ size: CGSize) -> Screen

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                screens(in: size)
                Image(skin.frameAsset)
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
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .frame(width: size.width, height: size.height)
        .mask {
            ZStack {
                Image(skin.maskAsset).resizable().luminanceToAlpha()
                if let second = skin.secondaryMaskAsset {
                    Image(second).resizable().luminanceToAlpha()
                }
            }
            .frame(width: size.width, height: size.height)
        }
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
        Image(StickerCatalog.assetName(stickerID))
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
            switch look.style {
            case .song: titleStack(alignment: .center, titleScale: 0.13)
            case .artwork: artworkLayout
            case .pixel: pixelLayout
            case .photo: titleStack(alignment: .bottomLeading, titleScale: 0.11).foregroundStyle(onPhotoInk)
            case .minimal: titleStack(alignment: .bottomLeading, titleScale: 0.08)
            case .terminal: terminalLayout
            case .lyrics: lyricsLayout
            }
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
        if let line = content.lyricLine {
            VStack(alignment: .leading, spacing: base * 0.04) {
                LyricLineView(line: line, progress: content.lineProgress, motion: look.lyricMotion,
                              font: look.font.font(size: size), ink: ink)
                if let next = content.nextLyricLine, !next.isEmpty {
                    Text(next)
                        .font(look.font.font(size: size * 0.62, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.5)
                        .opacity(0.45)
                }
                Spacer(minLength: 0)
                Text("\(content.title) · \(content.subtitle)")
                    .font(look.font.font(size: base * 0.05, weight: .semibold))
                    .lineLimit(1).opacity(0.6)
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

/// One lyric line with its arrival style. Fade/slide animate when the line
/// changes (in the app; the widget swaps lines on its timeline). Karaoke
/// fills the line as it plays; typewriter reveals it letter by letter.
struct LyricLineView: View {
    let line: String
    let progress: Double
    let motion: LyricMotion
    let font: Font
    let ink: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .id(line)
                .transition(transition)
        }
        .animation(reduceMotion || motion == .none ? nil : .easeInOut(duration: 0.35), value: line)
    }

    @ViewBuilder
    private var content: some View {
            switch motion {
            case .karaoke:
                text(line).opacity(0.35)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            text(line).mask(alignment: .leading) {
                                Rectangle().frame(width: geo.size.width * min(max(progress, 0), 1))
                            }
                        }
                    }
            case .typewriter:
                let count = reduceMotion ? line.count : max(1, Int((Double(line.count) * min(progress * 1.6, 1)).rounded(.up)))
                ZStack(alignment: .topLeading) {
                    text(line).hidden()
                    text(String(line.prefix(count)))
                }
            case .fade, .slide, .none:
                text(line)
            }
    }

    private func text(_ s: String) -> some View {
        Text(s).font(font).foregroundStyle(ink).lineLimit(3).minimumScaleFactor(0.45)
            .frame(maxWidth: .infinity, alignment: .leading)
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
