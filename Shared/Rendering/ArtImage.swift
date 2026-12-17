import SwiftUI
import UIKit

/// Device frames, screen masks, stickers and patterns from the asset catalog.
///
/// The app draws them at full size. The widget extension has a hard memory
/// limit (about 30 MB); a 1024×1024 frame alone is ~4 MB once decoded, so the
/// widget sets `maxPixels` and gets copies sized for a Home Screen tile
/// (indistinguishable at widget size). Copies are cached by name.
enum ArtImage {
    /// Longest edge, in pixels, for asset art. nil = full size (the app).
    static var maxPixels: CGFloat?
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String) -> Image {
        guard let maxPixels else { return Image(name) }
        return small(name, maxPixels: maxPixels).map { Image(uiImage: $0) } ?? Image(name)
    }

    static func small(_ name: String, maxPixels: CGFloat) -> UIImage? {
        let key = "\(name)@\(Int(maxPixels))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let full = UIImage(named: name) else { return nil }
        let width = full.size.width * full.scale, height = full.size.height * full.scale
        let longest = max(width, height)
        guard longest > maxPixels, longest > 0 else { return full }
        let factor = maxPixels / longest
        let target = CGSize(width: (width * factor).rounded(), height: (height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            full.draw(in: CGRect(origin: .zero, size: target))
        }
        cache.setObject(resized, forKey: key)
        return resized
    }
}
