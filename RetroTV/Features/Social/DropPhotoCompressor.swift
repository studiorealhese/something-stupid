import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prepares a picked photo for a Drop: upright (EXIF orientation applied),
/// at most `maxPixel` on the long edge, re-encoded as JPEG with **no
/// metadata** (no GPS, camera or date), and under `targetBytes` by stepping
/// quality down, then size. Works for HEIC, JPEG and PNG input.
enum DropPhotoCompressor {
    static let maxPixel = 1600
    static let targetBytes = 600_000
    /// Hard ceiling (the storage bucket allows 2 MB).
    static let maxBytes = 1_900_000

    struct Result {
        let jpeg: Data
        let pixelWidth: Int
        let pixelHeight: Int
    }

    static func compress(_ data: Data, maxPixel: Int = maxPixel, targetBytes: Int = targetBytes) -> Result? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var edge = maxPixel
        var best: Result?
        for _ in 0..<4 {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: edge,
            ] as CFDictionary) else { return best }
            // Quality never drops below 0.72 (no visible blocking); if a photo is
            // still too big, shrink it a little instead. 1200 px and up stays
            // sharp full-screen on an iPhone and inside every device screen.
            for quality in [0.85, 0.78, 0.72] {
                guard let jpeg = encode(image, quality: quality) else { continue }
                let result = Result(jpeg: jpeg, pixelWidth: image.width, pixelHeight: image.height)
                if best == nil || jpeg.count < best!.jpeg.count { best = result }
                if jpeg.count <= targetBytes { return result }
            }
            edge = Int(Double(edge) * 0.87)
        }
        // Couldn't reach the target (very noisy photo): accept the smallest
        // version as long as storage will take it.
        if let best, best.jpeg.count <= maxBytes { return best }
        return nil
    }

    /// JPEG from pixels only: no source properties are copied, so EXIF/GPS
    /// never leave the phone.
    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImageDestinationOptimizeColorForSharing: true,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
