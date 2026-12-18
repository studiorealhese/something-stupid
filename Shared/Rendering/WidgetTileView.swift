import SwiftUI

/// The Home Screen widget sizes (Extra large exists on iPad only).
enum WidgetSize: String, CaseIterable, Hashable {
    case small, medium, large, extraLarge

    /// Wide tiles: a wide device fits them natively.
    var isWide: Bool { self == .medium || self == .extraLarge }
    /// The Blend wallpaper piece for this size (Blend is set up for small and medium).
    var blend: BlendFamily? {
        switch self {
        case .small: return .small
        case .medium: return .medium
        case .large, .extraLarge: return nil
        }
    }
}

/// What the Home Screen widget draws inside its tile. It lives in Shared so
/// the widget extension and the screenshot tests render the very same view.
/// The tile's background (device shell colour, or the Blend wallpaper) is set
/// by the widget with `containerBackground`; see `tileBackground`.
struct WidgetTileView: View {
    let family: WidgetSize
    let skin: DeviceSkin
    let look: DeviceLook
    let content: ScreenContent
    var artwork: CGImage?
    var photo: CGImage?
    var lyricsStyle: LyricsStyle?
    /// Seamless mode: the Blend wallpaper sits behind, so the device floats.
    var hasWallpaper = false

    var body: some View {
        Group {
            if family == .large && skin.family == .wide {
                largeWide
            } else if family.isWide && skin.family == .square {
                // A square device beside the song in big type.
                HStack(spacing: 12) {
                    device
                    sideText
                }
                .padding(.trailing, 14)
            } else if !hasWallpaper && skin.family.fitsNatively(family) {
                // Full bleed: the shell runs to the tile's edges and the
                // tile itself is the shell colour, like a custom-made widget.
                device
                    .scaleEffect(skin.fillZoom)
            } else {
                device
                    .padding(skin.family == .wide && !family.isWide ? 6 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// The tile colour when there is no Blend wallpaper: the device's shell.
    static func tileBackground(for skin: DeviceSkin) -> Color { skin.bodyColor.color }

    private var device: some View { device(look) }

    private func device(_ look: DeviceLook) -> some View {
        SkinDeviceView(skin: skin, stickers: look.stickers) { index, size in
            DeviceScreenView(content: content, look: look, index: index, size: size,
                             artwork: artwork, photo: photo, lyricsStyle: lyricsStyle)
        }
    }

    /// Large tile, wide device: the console across the top showing the cover,
    /// and a big screen underneath in the chosen style (lyrics, song, photo…).
    private var largeWide: some View {
        var top = look
        top.style = look.style == .artwork ? .song : .artwork
        return GeometryReader { geo in
            let deviceHeight = geo.size.width / skin.family.aspect
            VStack(spacing: 0) {
                device(top)
                    .frame(width: geo.size.width, height: deviceHeight)
                let panel = CGSize(width: geo.size.width - 28, height: max(40, geo.size.height - deviceHeight - 22))
                DeviceScreenView(content: content, look: look, index: 0, size: panel,
                                 artwork: artwork, photo: photo, lyricsStyle: lyricsStyle)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.black.opacity(0.35), lineWidth: 3))
                    .padding(.top, 6)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    private var sideText: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch content.kind {
            case .song:
                Text(content.title).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(2)
                Text(content.subtitle).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).opacity(0.6)
                if let name = content.sharedWith {
                    Text("♪ same song · \(name)").font(.system(size: 11, weight: .bold, design: .rounded)).padding(.top, 2)
                }
            case .connect:
                Text("Connect Spotify").font(.system(size: 16, weight: .heavy, design: .rounded))
                Text("Open the app").font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.6)
            case .idle, .message:
                Text(content.title).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(2)
                if !content.subtitle.isEmpty {
                    Text(content.subtitle).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(2).opacity(0.6)
                }
            }
        }
        .minimumScaleFactor(0.7)
        .foregroundStyle(hasWallpaper ? .white : (skin.bodyColor.isDark ? Color.white : Color.black))
        .padding(hasWallpaper ? 10 : 0)
        .background {
            if hasWallpaper {
                RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.38))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension DeviceFamily {
    /// Square art in the small and large widgets, wide art in medium and extra large.
    func fitsNatively(_ widget: WidgetSize) -> Bool {
        self == .square ? !widget.isWide : widget.isWide
    }
}
