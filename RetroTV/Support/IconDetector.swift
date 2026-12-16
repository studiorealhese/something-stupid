import CoreGraphics
import Foundation
import Vision

/// A piece of text found in the screenshot, in screenshot pixels (origin top-left).
struct DetectedLabel: Hashable {
    var text: String
    var pixelRect: CGRect
}

/// Finds app icons in a Home Screen screenshot by reading their labels.
///
/// Every app icon on the Home Screen has a text label underneath, so on-device
/// text recognition is a cheap, reliable way to tell whether the patch of
/// wallpaper the widget will use has icons in it. Runs fully on device.
enum IconDetector {
    /// Reads all text in the screenshot. Slow-ish (≈0.2–0.5 s), so call it off the main thread.
    static func detectLabels(in image: CGImage) -> [DetectedLabel] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return DetectedLabel(text: text, pixelRect: pixelRect(fromVision: observation.boundingBox, imageSize: size))
        }
    }

    /// Vision boxes are normalised with the origin at the bottom-left.
    static func pixelRect(fromVision box: CGRect, imageSize: CGSize) -> CGRect {
        CGRect(x: box.minX * imageSize.width,
               y: (1 - box.maxY) * imageSize.height,
               width: box.width * imageSize.width,
               height: box.height * imageSize.height)
    }

    /// Labels whose centre lies inside `crop`. Text that only grazes the edge is ignored.
    static func labels(inside crop: CGRect, from labels: [DetectedLabel]) -> [DetectedLabel] {
        guard crop.width > 0, crop.height > 0 else { return [] }
        return labels.filter { crop.contains(CGPoint(x: $0.pixelRect.midX, y: $0.pixelRect.midY)) }
    }

    /// "Spotify", "Spotify and WhatsApp", "Spotify, WhatsApp and 2 more".
    static func summary(of labels: [DetectedLabel]) -> String {
        let names = labels.map(\.text)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }
}
