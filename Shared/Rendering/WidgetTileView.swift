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
    /// Override for how much a wide console grows to fill its tile (1 = whole
    /// console visible, nothing cut). nil: the device's own `fillZoom`.
    var wideZoom: CGFloat? = nil

    private var zoom: CGFloat { skin.family == .wide ? (wideZoom ?? skin.fillZoom) : skin.fillZoom }

    var body: some View {
        // The widget is always given a device of its own shape (square in
        // small and large, wide in medium and extra large).
        Group {
            if hasWallpaper {
                // Seamless: the device floats on the wallpaper piece.
                device
            } else {
                // Full bleed: the shell runs to the tile's edges and the
                // tile itself is the shell colour, like a custom-made widget.
                device.scaleEffect(zoom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// The tile colour when there is no Blend wallpaper: the device's shell.
    static func tileBackground(for skin: DeviceSkin) -> Color { skin.bodyColor.color }

    private var device: some View { device(look) }

    private func device(_ look: DeviceLook) -> some View {
        SkinDeviceView(skin: skin, stickers: look.stickers, fullBleed: !hasWallpaper) { index, size in
            DeviceScreenView(content: content, look: look, index: index, size: size,
                             artwork: artwork, photo: photo, lyricsStyle: lyricsStyle)
        }
    }

}

extension DeviceFamily {
    /// Square art in the small and large widgets, wide art in medium and extra large.
    func fitsNatively(_ widget: WidgetSize) -> Bool {
        self == .square ? !widget.isWide : widget.isWide
    }
}
