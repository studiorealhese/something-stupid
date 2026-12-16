import AVFoundation
import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pan/zoom crop math shared by the crop editor, rendering and tests.
/// The editor shows the image filling a frame (aspect-fill × `zoom`) moved by
/// `offset` points; the crop is the part of the image under the frame.
enum CropMath {
    static let screenAspect: CGFloat = TVCanvasSpec.screenBounds.width / TVCanvasSpec.screenBounds.height

    static func baseScale(image: CGSize, frame: CGSize) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return 1 }
        return max(frame.width / image.width, frame.height / image.height)
    }

    static func clampedOffset(_ offset: CGSize, image: CGSize, frame: CGSize, zoom: CGFloat) -> CGSize {
        let s = baseScale(image: image, frame: frame) * max(zoom, 1)
        let mx = max((image.width * s - frame.width) / 2, 0)
        let my = max((image.height * s - frame.height) / 2, 0)
        return CGSize(width: min(max(offset.width, -mx), mx), height: min(max(offset.height, -my), my))
    }

    static func crop(image: CGSize, frame: CGSize, zoom: CGFloat, offset: CGSize) -> NormalizedRect {
        let z = max(zoom, 1)
        let s = baseScale(image: image, frame: frame) * z
        let dw = image.width * s, dh = image.height * s
        guard dw > 0, dh > 0 else { return NormalizedRect(x: 0, y: 0, width: 1, height: 1) }
        let o = clampedOffset(offset, image: image, frame: frame, zoom: z)
        let mx = (dw - frame.width) / 2, my = (dh - frame.height) / 2
        let rect = NormalizedRect(x: Double((mx - o.width) / dw), y: Double((my - o.height) / dh),
                                  width: Double(frame.width / dw), height: Double(frame.height / dh))
        return clamp(rect)
    }

    /// Inverse of `crop`: the zoom and offset that show `crop` in `frame`.
    static func transform(for crop: NormalizedRect, image: CGSize, frame: CGSize) -> (zoom: CGFloat, offset: CGSize) {
        let bs = baseScale(image: image, frame: frame)
        guard crop.width > 0, crop.height > 0, image.width > 0 else { return (1, .zero) }
        let dw = frame.width / CGFloat(crop.width)
        let zoom = max(dw / (image.width * bs), 1)
        let s = bs * zoom
        let dwz = image.width * s, dhz = image.height * s
        let mx = (dwz - frame.width) / 2, my = (dhz - frame.height) / 2
        let offset = CGSize(width: mx - CGFloat(crop.x) * dwz, height: my - CGFloat(crop.y) * dhz)
        return (zoom, clampedOffset(offset, image: image, frame: frame, zoom: zoom))
    }

    /// Largest centred crop of `aspect` (width / height).
    static func centered(image: CGSize, aspect: CGFloat) -> NormalizedRect {
        crop(image: image, frame: CGSize(width: aspect * 100, height: 100), zoom: 1, offset: .zero)
    }

    static func clamp(_ r: NormalizedRect) -> NormalizedRect {
        let w = min(max(r.width, 0.0001), 1), h = min(max(r.height, 0.0001), 1)
        return NormalizedRect(x: min(max(r.x, 0), 1 - w), y: min(max(r.y, 0), 1 - h), width: w, height: h)
    }

    /// Draws `crop` of `image` into a new image of `outputSize` pixels.
    static func render(_ image: CGImage, crop: NormalizedRect, outputSize: CGSize) -> CGImage? {
        let size = PixelSize(width: image.width, height: image.height)
        let rect = crop.pixelRect(in: size)
        guard let cropped = image.cropping(to: rect),
              let ctx = CGContext(data: nil, width: Int(outputSize.width), height: Int(outputSize.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(origin: .zero, size: outputSize))
        return ctx.makeImage()
    }
}

/// A picked movie, copied into our container before the picker's temporary file disappears.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

enum MediaError: Error, LocalizedError {
    case unreadableImage
    case unreadableVideo
    case tooLong
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "That photo couldn't be opened."
        case .unreadableVideo: return "That video couldn't be opened."
        case .tooLong: return "Please choose a video shorter than 60 seconds."
        case .writeFailed: return "There isn't enough space to save it."
        }
    }
}

/// Imports photos and videos into the App Group media folder (device only)
/// and keeps a pre-cropped still for the widget.
struct MediaLibrary {
    var store: SharedWidgetStore = .live()

    /// Pixel size of the widget-friendly still of the TV screen.
    static let screenRenderSize = CGSize(width: 740, height: 574)
    static let classicRenderSize = CGSize(width: 900, height: 900)
    static let maxVideoSeconds: Double = 60

    func importPhoto(data: Data) throws -> MediaItem {
        guard let image = Self.decode(data, maxPixel: 2400) else { throw MediaError.unreadableImage }
        let id = UUID().uuidString
        let name = "photo-\(id).jpg"
        guard let jpeg = SharedWidgetStore.jpegData(image, quality: 0.88) else { throw MediaError.unreadableImage }
        do { try store.writeMedia(jpeg, fileName: name) } catch { throw MediaError.writeFailed }
        var item = MediaItem(id: id, kind: .photo, fileName: name, posterFileName: nil, pixelWidth: image.width, pixelHeight: image.height)
        item.crop = CropMath.centered(image: CGSize(width: image.width, height: image.height), aspect: CropMath.screenAspect)
        return try renderScreenStill(item, from: image)
    }

    func importVideo(from url: URL) async throws -> MediaItem {
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        guard duration > 0 else { throw MediaError.unreadableVideo }
        guard duration <= Self.maxVideoSeconds + 0.5 else { throw MediaError.tooLong }
        let poster = try await Self.posterFrame(of: asset, at: min(0.5, duration / 2))
        let id = UUID().uuidString
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
        let name = "video-\(id).\(ext)"
        do {
            try FileManager.default.createDirectory(at: store.mediaDirectory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: store.mediaURL(name))
        } catch { throw MediaError.writeFailed }
        let posterName = "poster-\(id).jpg"
        if let jpeg = SharedWidgetStore.jpegData(poster, quality: 0.85) { try? store.writeMedia(jpeg, fileName: posterName) }
        var item = MediaItem(id: id, kind: .video, fileName: name, posterFileName: posterName, pixelWidth: poster.width, pixelHeight: poster.height)
        item.crop = CropMath.centered(image: CGSize(width: poster.width, height: poster.height), aspect: CropMath.screenAspect)
        return try renderScreenStill(item, from: poster)
    }

    /// Re-renders the widget still after the crop changed.
    func updateCrop(_ item: MediaItem, crop: NormalizedRect) throws -> MediaItem {
        var updated = item
        updated.crop = CropMath.clamp(crop)
        let sourceName = item.kind == .video ? (item.posterFileName ?? item.fileName) : item.fileName
        guard let image = store.mediaImage(sourceName, maxPixelSize: 2400) else { throw MediaError.unreadableImage }
        return try renderScreenStill(updated, from: image)
    }

    private func renderScreenStill(_ item: MediaItem, from image: CGImage) throws -> MediaItem {
        var item = item
        guard let still = CropMath.render(image, crop: item.crop, outputSize: Self.screenRenderSize),
              let jpeg = SharedWidgetStore.jpegData(still, quality: 0.82) else { throw MediaError.unreadableImage }
        let old = item.renderedFileName
        let name = "screen-\(item.id)-\(Int(Date().timeIntervalSince1970 * 1000) % 1_000_000).jpg"
        do { try store.writeMedia(jpeg, fileName: name) } catch { throw MediaError.writeFailed }
        if let old, old != name { store.removeMedia(old) }
        item.renderedFileName = name
        return item
    }

    /// Square photo for the classic widget background.
    func importClassicPhoto(data: Data) throws -> String {
        guard let image = Self.decode(data, maxPixel: 2400) else { throw MediaError.unreadableImage }
        let crop = CropMath.centered(image: CGSize(width: image.width, height: image.height), aspect: 1)
        guard let square = CropMath.render(image, crop: crop, outputSize: Self.classicRenderSize),
              let jpeg = SharedWidgetStore.jpegData(square, quality: 0.85) else { throw MediaError.unreadableImage }
        let name = "classic-\(UUID().uuidString).jpg"
        do { try store.writeMedia(jpeg, fileName: name) } catch { throw MediaError.writeFailed }
        return name
    }

    func delete(_ item: MediaItem) {
        store.removeMedia(item.fileName)
        store.removeMedia(item.posterFileName)
        store.removeMedia(item.renderedFileName)
    }

    static func decode(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    static func posterFrame(of asset: AVAsset, at seconds: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        do {
            return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        } catch {
            throw MediaError.unreadableVideo
        }
    }
}
