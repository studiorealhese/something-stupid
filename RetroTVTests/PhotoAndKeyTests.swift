import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import RetroTV

final class PhotoAndKeyTests: XCTestCase {
    /// A 4032×3024 "camera" JPEG with GPS + EXIF + orientation metadata.
    private func cameraPhoto(noise: Bool) -> Data {
        let w = 4032, h = 3024
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors = [CGColor(red: 1, green: 0.4, blue: 0.7, alpha: 1), CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 1)] as CFArray
        ctx.drawLinearGradient(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil)!,
                               start: .zero, end: CGPoint(x: w, y: h), options: [])
        if noise {
            var rng = SystemRandomNumberGenerator()
            for _ in 0..<60_000 {
                ctx.setFillColor(CGColor(gray: .random(in: 0...1, using: &rng), alpha: 1))
                ctx.fill(CGRect(x: .random(in: 0..<w, using: &rng), y: .random(in: 0..<h, using: &rng), width: 6, height: 6))
            }
        }
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.7, kCGImagePropertyGPSLongitude: 74.0,
                                            kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitudeRef: "W"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:17 08:00:00"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "iPhone"],
        ]
        CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    private func properties(_ data: Data) -> [CFString: Any] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    func testCompressesShrinksAndStripsMetadata() throws {
        let original = cameraPhoto(noise: false)
        XCTAssertNotNil(properties(original)[kCGImagePropertyGPSDictionary], "fixture has GPS")
        let result = try XCTUnwrap(DropPhotoCompressor.compress(original))
        XCTAssertLessThanOrEqual(result.jpeg.count, DropPhotoCompressor.targetBytes)
        XCTAssertEqual(max(result.pixelWidth, result.pixelHeight), DropPhotoCompressor.maxPixel, "a normal photo keeps full sharpness")
        let props = properties(result.jpeg)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary], "location must never be uploaded")
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal], "capture date stripped")
        XCTAssertNil((props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel], "camera model stripped")
        // Orientation 6 (rotated) is applied to the pixels: portrait out.
        XCTAssertGreaterThan(result.pixelHeight, result.pixelWidth)
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? Int) ?? 1, 1)
    }

    func testNoisyPhotoStaysUnderStorageLimit() throws {
        let result = try XCTUnwrap(DropPhotoCompressor.compress(cameraPhoto(noise: true)))
        XCTAssertLessThanOrEqual(result.jpeg.count, DropPhotoCompressor.maxBytes)
    }

    func testRejectsNonImages() {
        XCTAssertNil(DropPhotoCompressor.compress(Data("not a photo".utf8)))
    }

    // MARK: Supabase keys

    private func jwt(role: String) -> String {
        func b64(_ s: String) -> String {
            Data(s.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        }
        return "\(b64("{\"alg\":\"HS256\"}")).\(b64("{\"iss\":\"supabase\",\"role\":\"\(role)\"}")).sig"
    }

    func testKeyKinds() {
        XCTAssertEqual(SupabaseKey.kind("sb_publishable_abc123"), .publishable)
        XCTAssertEqual(SupabaseKey.kind("sb_secret_abc123"), .secret)
        XCTAssertEqual(SupabaseKey.kind(jwt(role: "anon")), .legacyAnon)
        XCTAssertEqual(SupabaseKey.kind(jwt(role: "service_role")), .secret)
        XCTAssertEqual(SupabaseKey.kind("nonsense"), .unknown)
        XCTAssertTrue(SupabaseKey.isSafeClientKey("sb_publishable_abc123"))
        XCTAssertTrue(SupabaseKey.isSafeClientKey(jwt(role: "anon")))
        XCTAssertFalse(SupabaseKey.isSafeClientKey("sb_secret_abc123"), "a secret key must never be used by the app")
        XCTAssertFalse(SupabaseKey.isSafeClientKey(jwt(role: "service_role")))
    }
}
