import AVFoundation
import SwiftUI
import UIKit

/// One full-canvas artwork layer, optionally tinted. Colours multiply the
/// grayscale art, so black outlines stay black and white fills take the colour.
struct TVLayerImage: View {
    var layer: TVCanvasSpec.Layer
    var canvasScale: CGFloat
    var tint: TVColor = .white

    var body: some View {
        Image(layer.rawValue)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .colorMultiply(tint.color)
            .frame(width: TVCanvasSpec.canvasSize.width * canvasScale, height: TVCanvasSpec.canvasSize.height * canvasScale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A pattern printed onto a layer's own shape (multiply blend keeps outlines).
struct TVPatternOverlay: View {
    var layer: TVCanvasSpec.Layer
    var pattern: TVPatternID
    var canvasScale: CGFloat

    var body: some View {
        let size = CGSize(width: TVCanvasSpec.canvasSize.width * canvasScale, height: TVCanvasSpec.canvasSize.height * canvasScale)
        PatternFill(pattern: pattern)
            .frame(width: size.width, height: size.height)
            .mask(Image(layer.rawValue).resizable().frame(width: size.width, height: size.height))
            .blendMode(.multiply)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Everything behind the screen content: antenna, cabinet, drawers, shell, bezel, glass.
struct TVBodyBackView: View {
    var appearance: TVAppearance
    var canvasScale: CGFloat
    var openDrawer: DrawerID? = nil
    var unreadNotes: Bool = false
    var unopenedGifts: Bool = false
    var animateIndicators: Bool = false

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            TVLayerImage(layer: .antenna, canvasScale: k)
            TVLayerImage(layer: .cabinet, canvasScale: k, tint: appearance.cabinetColor)
            if unreadNotes {
                DrawerPeek(drawer: .topLeft, assetName: "envelope_closed", canvasScale: k, animate: animateIndicators)
            }
            if unopenedGifts {
                DrawerPeek(drawer: .topRight, assetName: "gift_box", canvasScale: k, animate: animateIndicators)
            }
            ForEach(DrawerID.allCases) { drawer in
                DrawerView(drawer: drawer, progress: openDrawer == drawer ? 1 : 0, canvasScale: k, tint: appearance.cabinetColor)
                    .zIndex(openDrawer == drawer ? 1 : 0)
            }
            TVLayerImage(layer: .shell, canvasScale: k, tint: appearance.bodyColor)
            if let pattern = appearance.bodyPattern {
                TVPatternOverlay(layer: .shell, pattern: pattern, canvasScale: k)
            }
            TVLayerImage(layer: .bezel, canvasScale: k, tint: appearance.bodyColor)
            TVLayerImage(layer: .screen, canvasScale: k)
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
    }
}

/// Controls drawn above the screen content.
struct TVBodyFrontView: View {
    var appearance: TVAppearance
    var canvasScale: CGFloat
    var isPowerOn: Bool
    var knobDegrees: Double

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            TVLayerImage(layer: .controls, canvasScale: k, tint: appearance.bodyColor)
            KnobReplica(canvasScale: k, angle: .degrees(knobDegrees))
                .colorMultiply(appearance.bodyColor.color)
                .position(x: TVCanvasSpec.knobCenter.x * k, y: TVCanvasSpec.knobCenter.y * k)
                .allowsHitTesting(false)
            PowerButtonReplica(canvasScale: k, isOn: isPowerOn)
                .colorMultiply(appearance.bodyColor.color)
                .position(x: TVCanvasSpec.powerCenter.x * k, y: TVCanvasSpec.powerCenter.y * k)
                .allowsHitTesting(false)
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// A letter or gift peeking out of a closed drawer.
private struct DrawerPeek: View {
    var drawer: DrawerID
    var assetName: String
    var canvasScale: CGFloat
    var animate: Bool
    @State private var up = false

    var body: some View {
        let k = canvasScale
        let r = drawer.closedRect
        Image(assetName)
            .resizable()
            .interpolation(.high)
            .frame(width: 74 * k, height: 74 * k)
            .rotationEffect(.degrees(drawer == .topLeft ? -8 : 7))
            .position(x: (drawer == .topLeft ? r.minX + 70 : r.maxX - 70) * k, y: (r.minY + 6 - (up ? 6 : 0)) * k)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                guard animate else { return }
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// Stickers and accessories, in ascending `zIndex`.
struct DecorationLayer: View {
    var decorations: [TVDecoration]
    var canvasScale: CGFloat

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            ForEach(decorations.sorted { $0.zIndex < $1.zIndex }) { item in
                DecorationImage(decoration: item)
                    .frame(width: item.size.width * k, height: item.size.height * k)
                    .scaleEffect(item.scale)
                    .rotationEffect(.degrees(item.rotationDegrees))
                    .position(x: item.center.x * k, y: item.center.y * k)
            }
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct DecorationImage: View {
    var decoration: TVDecoration

    var body: some View {
        if let file = decoration.customImageFileName {
            if let image = MediaImageCache.shared.image(file, maxPixel: 600) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        } else if !decoration.assetName.isEmpty {
            Image(decoration.assetName).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Color.clear
        }
    }
}

/// Decoded media images, shared by the screen, decorations and editors.
final class MediaImageCache {
    static let shared = MediaImageCache()
    private let cache = NSCache<NSString, CGImage>()
    private let store = SharedWidgetStore.live()

    init() { cache.countLimit = 40 }

    func image(_ fileName: String?, maxPixel: Int) -> CGImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        let key = "\(fileName)@\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = store.mediaImage(fileName, maxPixelSize: maxPixel) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func url(_ fileName: String) -> URL { store.mediaURL(fileName) }
}

// MARK: - Screen media (app)

/// The screen background in the app: photo slideshow, looping muted video or pattern.
struct ScreenMediaBackground: View {
    var config: ScreenBackground
    var date: Date
    var reduceMotion: Bool

    var body: some View {
        switch config.kind {
        case .plain:
            Color.clear
        case .pattern:
            PatternFill(pattern: config.pattern)
        case .photos:
            if !config.photos.isEmpty {
                let index = Int(date.timeIntervalSince1970 / config.slideshowInterval) % config.photos.count
                let item = config.photos[index]
                ZStack {
                    if let image = MediaImageCache.shared.image(item.renderedFileName, maxPixel: 900) {
                        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    }
                }
                .id(item.id)
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: item.id)
            }
        case .video:
            if let video = config.video {
                CroppedVideo(item: video)
            }
        }
    }
}

/// Plays `item` muted and looping, showing only its crop.
struct CroppedVideo: View {
    var item: MediaItem

    var body: some View {
        let screen = TVCanvasSpec.screenBounds.size
        let crop = item.crop
        let dw = screen.width / CGFloat(max(crop.width, 0.0001))
        let dh = screen.height / CGFloat(max(crop.height, 0.0001))
        ZStack(alignment: .topLeading) {
            if let poster = MediaImageCache.shared.image(item.posterFileName, maxPixel: 900) {
                Image(decorative: poster, scale: 1).resizable()
                    .frame(width: dw, height: dh)
                    .offset(x: -CGFloat(crop.x) * dw, y: -CGFloat(crop.y) * dh)
            }
            LoopingVideoView(url: MediaImageCache.shared.url(item.fileName))
                .frame(width: dw, height: dh)
                .offset(x: -CGFloat(crop.x) * dw, y: -CGFloat(crop.y) * dh)
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        .clipped()
    }
}

struct LoopingVideoView: UIViewRepresentable {
    var url: URL

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.play(url)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.currentURL != url { view.play(url) }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.stop()
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private(set) var currentURL: URL?

        func play(_ url: URL) {
            stop()
            currentURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: item)
            (layer as? AVPlayerLayer)?.player = player
            (layer as? AVPlayerLayer)?.videoGravity = .resize
            self.player = player
            player.play()
        }

        func stop() {
            player?.pause()
            looper = nil
            player = nil
            (layer as? AVPlayerLayer)?.player = nil
        }
    }
}

// MARK: - Snapshot for the widget

/// The TV exactly as customised, without screen content, at canvas scale 1.
/// `WidgetSync` renders it to PNGs the widget can afford to decode.
struct TVSnapshotView: View {
    enum Part { case body, decorations }
    var part: Part
    var appearance: TVAppearance
    var isPowerOn: Bool

    var body: some View {
        switch part {
        case .body:
            ZStack(alignment: .topLeading) {
                TVBodyBackView(appearance: appearance, canvasScale: 1)
                TVBodyFrontView(appearance: appearance, canvasScale: 1, isPowerOn: isPowerOn, knobDegrees: 0)
            }
            .frame(width: TVCanvasSpec.canvasSize.width, height: TVCanvasSpec.canvasSize.height, alignment: .topLeading)
        case .decorations:
            DecorationLayer(decorations: appearance.decorations, canvasScale: 1)
        }
    }
}
