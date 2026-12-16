import SwiftUI
import WidgetKit

/// The exact view the widget renders. The app's setup preview uses the same
/// view, so what you calibrate is what the widget draws.
struct WidgetFaceView: View {
    let size: TVWidgetSize
    var tvScale: Double
    var tvOffsetX: Double
    var tvOffsetY: Double

    init(size: TVWidgetSize, tvScale: Double? = nil, tvOffsetX: Double = 0, tvOffsetY: Double = 0) {
        self.size = size
        self.tvScale = tvScale ?? Double(size.defaultTVScale)
        self.tvOffsetX = tvOffsetX
        self.tvOffsetY = tvOffsetY
    }

    init(config: WidgetPlacementConfig) {
        self.init(size: config.size, tvScale: config.tvScale, tvOffsetX: config.tvOffsetX, tvOffsetY: config.tvOffsetY)
    }

    var body: some View {
        GeometryReader { geo in
            let frame = Self.tvFrame(in: geo.size, size: size, tvScale: tvScale, offsetX: tvOffsetX, offsetY: tvOffsetY)
            tvImage
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
        .accessibilityElement()
        .accessibilityLabel(size == .small ? "Vintage television" : "Vintage television on a cabinet")
    }

    @ViewBuilder
    private var tvImage: some View {
        let base = Image(size.tvAssetName)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
        if #available(iOS 18.0, *) {
            // In tinted / clear Home Screen modes iOS recolours widget images.
            // Desaturated keeps the TV's grayscale shading instead of a flat tint.
            base
                .widgetAccentedRenderingMode(.desaturated)
                .aspectRatio(contentMode: .fit)
        } else {
            base.aspectRatio(contentMode: .fit)
        }
    }

    /// Where the TV artwork sits inside a widget of `container` size. Pure math,
    /// shared by the widget, the preview and the unit tests.
    static func tvFrame(in container: CGSize, size: TVWidgetSize, tvScale: Double, offsetX: Double, offsetY: Double) -> CGRect {
        let h = container.height * CGFloat(tvScale)
        let w = h * size.tvAssetAspect
        let cx = container.width / 2 + CGFloat(offsetX) * container.width
        let cy = container.height / 2 + CGFloat(offsetY) * container.height
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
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

struct NeutralBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        (scheme == .dark ? Color(white: 0.15) : Color(white: 0.945))
    }
}
