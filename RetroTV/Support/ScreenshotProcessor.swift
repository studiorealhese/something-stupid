import CoreGraphics
import UIKit

/// An imported screenshot, upright, kept only in memory.
struct LoadedScreenshot {
    let image: CGImage
    let pixelSize: PixelSize
    /// EXIF orientation of the source file (already applied to `image`).
    let sourceOrientation: UIImage.Orientation

    var wasRotated: Bool { sourceOrientation != .up }
}

enum ScreenshotError: LocalizedError, Equatable {
    case unreadable
    case cropOutOfBounds
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "That file couldn't be read as an image. Try choosing the screenshot again."
        case .cropOutOfBounds: return "The selected area is outside the screenshot."
        case .encodingFailed: return "The cropped wallpaper couldn't be saved."
        }
    }
}

enum ScreenshotProcessor {
    static func load(data: Data) throws -> LoadedScreenshot {
        guard !data.isEmpty, let ui = UIImage(data: data) else { throw ScreenshotError.unreadable }
        let cg = try upright(ui)
        return LoadedScreenshot(image: cg, pixelSize: PixelSize(width: cg.width, height: cg.height),
                                sourceOrientation: ui.imageOrientation)
    }

    /// Returns pixels in display orientation. Images that are already `.up` are
    /// returned untouched (no resampling, no colour conversion).
    static func upright(_ image: UIImage) throws -> CGImage {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let pixelSize = CGSize(width: (image.size.width * image.scale).rounded(),
                               height: (image.size.height * image.scale).rounded())
        guard pixelSize.width >= 1, pixelSize.height >= 1 else { throw ScreenshotError.unreadable }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        let redrawn = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: pixelSize)) }
        guard let cg = redrawn.cgImage else { throw ScreenshotError.unreadable }
        return cg
    }

    /// Crops source pixels 1:1 (no scaling). The rectangle is rounded to whole
    /// pixels and must lie inside the image.
    static func crop(_ image: CGImage, to pixelRect: CGRect) throws -> CGImage {
        let size = PixelSize(width: image.width, height: image.height)
        let r = pixelRect.integral
        guard r.width >= 1, r.height >= 1, size.bounds.contains(r) else { throw ScreenshotError.cropOutOfBounds }
        guard let cropped = image.cropping(to: r) else { throw ScreenshotError.cropOutOfBounds }
        return cropped
    }

    /// Crops using normalized coordinates with bounds checking.
    static func crop(_ image: CGImage, normalized: NormalizedRect) throws -> CGImage {
        guard normalized.isValid else { throw ScreenshotError.cropOutOfBounds }
        let size = PixelSize(width: image.width, height: image.height)
        return try crop(image, to: normalized.pixelRect(in: size))
    }

    /// Lossless PNG, keeping the source colour profile.
    static func pngData(_ image: CGImage) throws -> Data {
        guard let data = UIImage(cgImage: image, scale: 1, orientation: .up).pngData(), !data.isEmpty else {
            throw ScreenshotError.encodingFailed
        }
        return data
    }
}

/// Maps between screenshot pixels and an aspect-fit view.
struct FittedImageGeometry {
    let imageSize: CGSize
    let containerSize: CGSize

    var scale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 0 }
        return min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
    }

    var displayedSize: CGSize { CGSize(width: imageSize.width * scale, height: imageSize.height * scale) }

    var origin: CGPoint {
        CGPoint(x: (containerSize.width - displayedSize.width) / 2, y: (containerSize.height - displayedSize.height) / 2)
    }

    func viewRect(forPixelRect r: CGRect) -> CGRect {
        CGRect(x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale, height: r.height * scale)
    }

    func pixelDelta(forViewDelta d: CGSize) -> CGSize {
        guard scale > 0 else { return .zero }
        return CGSize(width: d.width / scale, height: d.height / scale)
    }
}

/// Current device geometry used to suggest a profile and spot Display Zoom.
enum DeviceScreen {
    @MainActor
    static var current: (native: CGSize, logical: CGSize)? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let screen = scene?.screen else { return nil }
        let native = screen.nativeBounds.size
        let logical = CGSize(width: screen.bounds.width * screen.scale, height: screen.bounds.height * screen.scale)
        return (native, logical)
    }
}
