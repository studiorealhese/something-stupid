import SwiftUI
import WidgetKit

/// Images and state the widget draws on top of the TV artwork. Everything here
/// comes from the App Group: the app renders the customised TV body and the
/// stickers to PNGs, so the widget never decodes the full-size layers.
struct WidgetTVArtwork {
    /// Device the snapshots show (decides where the screen sits).
    var device: DeviceID = .studio
    var body: CGImage?
    var decor: CGImage?
    var screen: ScreenState = .noSignal
    var screenBackground = ScreenBackground()
    var screenColor: TVColor = TVColor(hex: 0xF2F2F2)
    var lyricsStyle: LyricsStyle = .default
    /// Pre-cropped photo / video poster for the screen.
    var screenImage: CGImage?
    var albumArt: CGImage?
    var unreadNotes: Int = 0
    var unopenedGifts: Int = 0
    /// Diagnostics stamp (Settings → Diagnostics → Ping the widget).
    var ping: Date?
}

/// The exact view the widget renders. The app's setup preview uses the same
/// view, so what you calibrate is what the widget draws.
struct WidgetFaceView: View {
    let size: TVWidgetSize
    var tvScale: Double
    var tvOffsetX: Double
    var tvOffsetY: Double
    var artwork: WidgetTVArtwork?

    init(size: TVWidgetSize, tvScale: Double? = nil, tvOffsetX: Double = 0, tvOffsetY: Double = 0, artwork: WidgetTVArtwork? = nil) {
        self.size = size
        self.tvScale = tvScale ?? Double(size.defaultTVScale)
        self.tvOffsetX = tvOffsetX
        self.tvOffsetY = tvOffsetY
        self.artwork = artwork
    }

    init(config: WidgetPlacementConfig, artwork: WidgetTVArtwork? = nil) {
        self.init(size: config.size, tvScale: config.tvScale, tvOffsetX: config.tvOffsetX, tvOffsetY: config.tvOffsetY, artwork: artwork)
    }

    private var geometry: DeviceGeometry { DeviceGeometry.widget(artwork?.device ?? .studio) }
    private var region: CGRect { geometry.widgetRegion(for: size) }

    var body: some View {
        GeometryReader { geo in
            let frame = Self.tvFrame(in: geo.size, size: size, tvScale: tvScale, offsetX: tvOffsetX, offsetY: tvOffsetY,
                                     aspect: region.width / max(region.height, 1))
            ZStack(alignment: .topLeading) {
                artworkImage(artwork?.body, fallback: size.tvAssetName)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                if let artwork {
                    screen(artwork, in: frame)
                    if let decor = artwork.decor {
                        tinted(Image(decorative: decor, scale: 1).resizable().interpolation(.high))
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                    if let ping = artwork.ping {
                        Text("ping \(ping.formatted(date: .omitted, time: .standard))")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 4)
                    }
                    // No badge: the closed drawer looks the same whether
                    // something is waiting or not (V3 surprise rule).
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private func scale(_ frame: CGRect) -> CGFloat {
        frame.width / region.width
    }

    @ViewBuilder
    private func screen(_ art: WidgetTVArtwork, in frame: CGRect) -> some View {
        let k = scale(frame)
        let g = geometry
        let bounds = g.screenRect
        let center = Self.point(CGPoint(x: bounds.midX, y: bounds.midY), in: frame, region: region)
        TVScreenView(state: art.screen, backgroundConfig: art.screenBackground, screenColor: art.screenColor,
                     lyricsStyle: art.lyricsStyle, artwork: art.albumArt, lineProgress: 0.35, geometry: g) {
            if art.screenBackground.kind == .pattern {
                PatternFill(pattern: art.screenBackground.pattern)
            } else if let image = art.screenImage {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            }
        }
        .scaleEffect(k)
        .frame(width: bounds.width * k, height: bounds.height * k)
        .clipShape(DeviceScreenShape(geometry: g, scale: k))
        .position(center)
    }

    @ViewBuilder
    private func artworkImage(_ image: CGImage?, fallback: String) -> some View {
        if let image {
            tinted(Image(decorative: image, scale: 1).resizable().interpolation(.high).antialiased(true))
        } else {
            tinted(Image(fallback).resizable().interpolation(.high).antialiased(true))
        }
    }

    @ViewBuilder
    private func tinted(_ image: Image) -> some View {
        if #available(iOS 18.0, *) {
            // In tinted / clear Home Screen modes iOS recolours widget images.
            // Desaturated keeps the TV's grayscale shading instead of a flat tint.
            image
                .widgetAccentedRenderingMode(.desaturated)
                .aspectRatio(contentMode: .fit)
        } else {
            image.aspectRatio(contentMode: .fit)
        }
    }

    private var accessibilityText: String {
        var text = size == .small ? "Vintage television" : "Vintage television on a cabinet"
        if let artwork {
            switch artwork.screen.kind {
            case .song, .together: text += ", playing \(artwork.screen.title) by \(artwork.screen.subtitle)"
            case .off: text += ", turned off"
            default: break
            }
        }
        return text
    }

    /// Where the TV artwork sits inside a widget of `container` size. Pure math,
    /// shared by the widget, the preview and the unit tests.
    static func tvFrame(in container: CGSize, size: TVWidgetSize, tvScale: Double, offsetX: Double, offsetY: Double,
                        aspect: CGFloat? = nil) -> CGRect {
        let h = container.height * CGFloat(tvScale)
        let w = h * (aspect ?? size.tvAssetAspect)
        let cx = container.width / 2 + CGFloat(offsetX) * container.width
        let cy = container.height / 2 + CGFloat(offsetY) * container.height
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }

    /// Converts a canvas point (1200 × 1200 space) into widget coordinates.
    static func point(_ canvasPoint: CGPoint, in frame: CGRect, size: TVWidgetSize) -> CGPoint {
        point(canvasPoint, in: frame, region: TVCanvasSpec.widgetRegion(for: size))
    }

    static func point(_ canvasPoint: CGPoint, in frame: CGRect, region: CGRect) -> CGPoint {
        let k = frame.width / region.width
        return CGPoint(x: frame.minX + (canvasPoint.x - region.minX) * k, y: frame.minY + (canvasPoint.y - region.minY) * k)
    }

    /// Mail badge position: tucked on the TV's top-right corner. The drawers
    /// stay plain while closed.
    static func badgeAnchor(for size: TVWidgetSize) -> CGPoint {
        CGPoint(x: 925, y: 255)
    }
}

/// A small envelope (or gift) peeking out, drawn with the kit's ink and stroke.
struct MailBadge: View {
    var gift: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let ink = Color(white: TVCanvasSpec.inkGray)
            let line = max(w * 0.05, 1)
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.08)
                    .fill(gift ? Color(white: 0.87) : .white)
                RoundedRectangle(cornerRadius: w * 0.08)
                    .stroke(ink, lineWidth: line)
                if gift {
                    Rectangle().fill(ink).frame(width: line * 1.4)
                    Rectangle().fill(ink).frame(height: line * 1.4)
                } else {
                    Path { p in
                        p.move(to: CGPoint(x: w * 0.06, y: h * 0.1))
                        p.addLine(to: CGPoint(x: w / 2, y: h * 0.58))
                        p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.1))
                    }
                    .stroke(ink, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The saved wallpaper crop, or a neutral fallback when nothing is configured.
struct WidgetWallpaperView: View {
    let image: CGImage?

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
        } else {
            NeutralBackground()
        }
    }
}

/// Classic widget background: a colour, a pattern or a photo.
struct ClassicBackgroundView: View {
    let background: ClassicBackground
    let photo: CGImage?

    var body: some View {
        switch background.kind {
        case .color:
            background.color.color
        case .pattern:
            PatternFill(pattern: background.pattern)
        case .photo:
            if let photo {
                Image(decorative: photo, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                background.color.color
            }
        }
    }
}

struct NeutralBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        (scheme == .dark ? Color(white: 0.15) : Color(white: 0.945))
    }
}
