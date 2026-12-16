import CoreGraphics
import CoreImage
import Foundation

/// Where (and how bright) the wallpaper photo appears on the Home Screen.
struct WallpaperMatch: Equatable {
    /// The wallpaper image's rectangle on screen, in screenshot pixels.
    var rect: CGRect
    /// Robust mismatch in standard-deviation units. About 0.1 is a clean match;
    /// a different photo scores well above `WallpaperMatcher.acceptableError`.
    var error: Double
    /// Per-channel brightness factors (r, g, b), e.g. the Dark Mode wallpaper dimming.
    var gain: [Double]
    /// Gaussian blur (sigma, in screenshot pixels) iOS applies to the Home Screen wallpaper. 0 = sharp.
    var blur: Double = 0

    var isConfident: Bool { error <= WallpaperMatcher.acceptableError }
}

/// Rebuilds an icon-free Home Screen from the original wallpaper photo.
///
/// iOS shows the wallpaper scaled to fill the screen, sometimes zoomed a little
/// more (Perspective Zoom, or the user's own crop) and shifted. Given a Home Screen
/// screenshot, `match` searches for that scale and offset by comparing the two
/// images. The comparison uses a low percentile of per-pixel differences, so app
/// icons, labels and widgets covering part of the screenshot don't disturb it.
enum WallpaperMatcher {
    static let acceptableError = 0.35
    /// Share of the best-matching pixels used for the score. Icons and widgets can cover the rest (up to 70 %).
    static let inlierShare = 0.3
    /// Largest extra zoom on top of aspect-fill that is searched.
    static let maxExtraZoom = 1.36
    /// Home Screen blur strengths tried, as a fraction of the screen width (sigma).
    /// Covers "same as Lock Screen" wallpapers that iOS shows blurred.
    static let blurFractions: [Double] = [0, 0.01, 0.025, 0.05, 0.085]

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    static func downscaled(_ image: CGImage, width: Int, height: Int, space: CGColorSpace) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// Gaussian blur with edges extended, so the borders don't darken.
    static func gaussianBlur(_ image: CGImage, sigma: Double, space: CGColorSpace) -> CGImage? {
        guard sigma >= 0.5 else { return image }
        let input = CIImage(cgImage: image)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent)
        return ciContext.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: space)
    }

    static func aspectFillRect(image: CGSize, screen: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return .zero }
        let s = max(screen.width / image.width, screen.height / image.height)
        let size = CGSize(width: image.width * s, height: image.height * s)
        return CGRect(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    // MARK: Matching

    private struct Candidate {
        var zoom: Double
        var dx: Double
        var dy: Double
    }

    static func match(screenshot: CGImage, wallpaper: CGImage) -> WallpaperMatch? {
        let screen = CGSize(width: screenshot.width, height: screenshot.height)
        let wallSize = CGSize(width: wallpaper.width, height: wallpaper.height)
        guard screen.width >= 8, screen.height >= 8, wallSize.width >= 8, wallSize.height >= 8 else { return nil }
        let space = screenshot.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!

        let fill = aspectFillRect(image: wallSize, screen: screen)

        // Wallpaper sampled at a modest resolution: plenty for alignment.
        let wallScale = min(1, 720 / max(wallSize.width, wallSize.height))
        let bufW = max(8, Int(wallSize.width * wallScale)), bufH = max(8, Int(wallSize.height * wallScale))
        guard let small = downscaled(wallpaper, width: bufW, height: bufH, space: space) else { return nil }
        /// The wallpaper buffer as it looks with a given Home Screen blur (sigma in screen pixels).
        func wallBuffer(blur: Double) -> RGBBuffer? {
            let sigmaInBuffer = blur * Double(bufW) / fill.width
            guard let image = gaussianBlur(small, sigma: sigmaInBuffer, space: space) else { return nil }
            return RGBBuffer(image: image, width: bufW, height: bufH, space: space)
        }

        func rect(for c: Candidate) -> CGRect {
            let w = fill.width * c.zoom, h = fill.height * c.zoom
            return CGRect(x: (screen.width - w) / 2 + c.dx, y: (screen.height - h) / 2 + c.dy, width: w, height: h)
        }
        func maxShift(_ zoom: Double) -> (x: Double, y: Double) {
            (max(0, (fill.width * zoom - screen.width) / 2), max(0, (fill.height * zoom - screen.height) / 2))
        }
        func clamp(_ c: Candidate) -> Candidate {
            let zoom = min(max(c.zoom, 1), maxExtraZoom)
            let m = maxShift(zoom)
            return Candidate(zoom: zoom, dx: min(max(c.dx, -m.x), m.x), dy: min(max(c.dy, -m.y), m.y))
        }

        // Level 1: coarse search over the whole range, for each blur strength.
        guard let shot1 = ScreenSamples(image: screenshot, width: 60, space: space) else { return nil }
        var best = Candidate(zoom: 1, dx: 0, dy: 0)
        var bestScore = Double.infinity
        var bestBlur = 0.0
        var bestWall: RGBBuffer?
        for fraction in blurFractions {
            let blur = fraction * screen.width
            guard let candidateWall = wallBuffer(blur: blur) else { continue }
            var zoom = 1.0
            while zoom <= maxExtraZoom + 1e-9 {
                let m = maxShift(zoom)
                for i in 0..<9 {
                    for j in 0..<9 {
                        let c = Candidate(zoom: zoom,
                                          dx: m.x == 0 ? 0 : -m.x + 2 * m.x * Double(i) / 8,
                                          dy: m.y == 0 ? 0 : -m.y + 2 * m.y * Double(j) / 8)
                        let s = shot1.score(wall: candidateWall, rect: rect(for: c), screen: screen).error
                        if s < bestScore {
                            bestScore = s; best = c; bestBlur = blur; bestWall = candidateWall
                        }
                        if m.y == 0 { break }
                    }
                    if m.x == 0 { break }
                }
                zoom += 0.03
            }
        }
        guard let wall = bestWall else { return nil }

        // Levels 2 and 3: refine around the best candidate at higher resolution.
        var zoomStep = 0.01
        var shiftStep = max(maxShift(maxExtraZoom).x, maxShift(maxExtraZoom).y) / 8 + 4
        var finalScore: ScreenSamples.Score?
        var finalShot: ScreenSamples?
        for width in [120, 240] {
            guard let shot = ScreenSamples(image: screenshot, width: width, space: space) else { return nil }
            var levelBest = best
            var levelScore = shot.score(wall: wall, rect: rect(for: best), screen: screen)
            for zi in -3...3 {
                for xi in -3...3 {
                    for yi in -3...3 {
                        let c = clamp(Candidate(zoom: best.zoom + Double(zi) * zoomStep,
                                                dx: best.dx + Double(xi) * shiftStep / 3,
                                                dy: best.dy + Double(yi) * shiftStep / 3))
                        let s = shot.score(wall: wall, rect: rect(for: c), screen: screen)
                        if s.error < levelScore.error { levelScore = s; levelBest = c }
                    }
                }
            }
            best = levelBest
            finalScore = levelScore
            finalShot = shot
            zoomStep /= 3
            shiftStep /= 3
        }

        guard let score = finalScore, let shot = finalShot else { return nil }
        let gain = shot.gain(wall: wall, rect: rect(for: best))
        return WallpaperMatch(rect: rect(for: best), error: score.error, gain: gain, blur: bestBlur)
    }

    // MARK: Rendering

    /// Draws the wallpaper where iOS shows it, with the measured brightness, at screenshot size.
    static func renderHomeScreen(wallpaper: CGImage, match: WallpaperMatch, size: PixelSize,
                                 colorSpace: CGColorSpace?) -> CGImage? {
        let space = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let w = size.width, h = size.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let r = match.rect
        ctx.draw(wallpaper, in: CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height))
        if match.blur >= 0.5 {
            // Blur in screen space, exactly like the Home Screen does, then draw it back.
            guard let sharp = ctx.makeImage(), let blurred = gaussianBlur(sharp, sigma: match.blur, space: space) else { return nil }
            ctx.draw(blurred, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        if match.gain.count == 3, match.gain.contains(where: { abs($0 - 1) > 0.005 }), let data = ctx.data {
            let bytesPerRow = ctx.bytesPerRow
            let p = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * h)
            let g = match.gain.map { Float($0) }
            for y in 0..<h {
                let row = p + y * bytesPerRow
                for x in 0..<w {
                    let px = row + x * 4
                    for c in 0..<3 {
                        px[c] = UInt8(min(255, max(0, (Float(px[c]) * g[c]).rounded())))
                    }
                }
            }
        }
        return ctx.makeImage()
    }
}

// MARK: - Pixel buffers

/// RGB pixels, 0...1, row 0 at the top.
struct RGBBuffer {
    let width: Int
    let height: Int
    private(set) var rgb: [Float]
    private(set) var gray: [Float]

    init?(image: CGImage, width: Int, height: Int, space: CGColorSpace) {
        guard width > 0, height > 0 else { return nil }
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        let ok = raw.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        self.width = width
        self.height = height
        var rgb = [Float](repeating: 0, count: width * height * 3)
        var gray = [Float](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            let r = Float(raw[i * 4]) / 255, g = Float(raw[i * 4 + 1]) / 255, b = Float(raw[i * 4 + 2]) / 255
            rgb[i * 3] = r; rgb[i * 3 + 1] = g; rgb[i * 3 + 2] = b
            gray[i] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        self.rgb = rgb
        self.gray = gray
    }
}

/// A downscaled screenshot, minus the status bar and the dock, ready for comparison.
///
/// Brightness is matched with the *most common* ratio between screenshot and
/// wallpaper. Pixels that show wallpaper all share one ratio (the Home Screen
/// dimming), while icons scatter, so the peak stays right even when icons and
/// widgets cover most of the screen. Means or standard deviations would not:
/// bright icons drag them away.
struct ScreenSamples {
    let buffer: RGBBuffer
    let rows: Range<Int>
    /// Screen-pixel coordinates of each sample column / row centre.
    let xs: [Double]
    let ys: [Double]

    init?(image: CGImage, width: Int, space: CGColorSpace) {
        let height = max(8, Int((Double(width) * Double(image.height) / Double(max(image.width, 1))).rounded()))
        guard let buffer = RGBBuffer(image: image, width: width, height: height, space: space) else { return nil }
        let sx = Double(image.width) / Double(width), sy = Double(image.height) / Double(height)
        self.buffer = buffer
        // Skip the status bar (top) and the dock / search pill, which are blurred overlays (bottom).
        self.rows = Int(Double(height) * 0.09)..<Int(Double(height) * 0.80)
        self.xs = (0..<width).map { (Double($0) + 0.5) * sx }
        self.ys = (0..<height).map { (Double($0) + 0.5) * sy }
    }

    struct Score {
        var error: Double
        var gain: Float
    }

    /// Index of the wallpaper sample under a screenshot sample, or nil if outside.
    private func wallIndex(x: Int, y: Int, wall: RGBBuffer, rect: CGRect) -> Int? {
        let u = (xs[x] - rect.minX) / rect.width * Double(wall.width)
        let v = (ys[y] - rect.minY) / rect.height * Double(wall.height)
        guard u >= 0, v >= 0 else { return nil }
        let iu = Int(u), iv = Int(v)
        guard iu < wall.width, iv < wall.height else { return nil }
        return iv * wall.width + iu
    }

    /// Most common screenshot / wallpaper ratio (0.05 ... 2), from value pairs.
    static func modalRatio(_ pairs: [(shot: Float, wall: Float)]) -> Float {
        let bins = 160
        var histogram = [Int](repeating: 0, count: bins)
        for p in pairs where p.wall > 0.06 {
            let r = p.shot / p.wall
            guard r > 0.05, r < 2 else { continue }
            histogram[min(bins - 1, Int(r / 2 * Float(bins)))] += 1
        }
        var bestBin = -1, bestCount = 0
        for b in 0..<bins {
            let count = histogram[b] + (b > 0 ? histogram[b - 1] : 0) + (b < bins - 1 ? histogram[b + 1] : 0)
            if count > bestCount { bestCount = count; bestBin = b }
        }
        guard bestBin >= 0 else { return 1 }
        return (Float(bestBin) + 0.5) / Float(bins) * 2
    }

    func score(wall: RGBBuffer, rect: CGRect, screen: CGSize) -> Score {
        let w = buffer.width
        var pairs = [(shot: Float, wall: Float)]()
        pairs.reserveCapacity(rows.count * w)
        var outside = 0
        var sum: Float = 0, sumSq: Float = 0
        for y in rows {
            for x in 0..<w {
                guard let wi = wallIndex(x: x, y: y, wall: wall, rect: rect) else { outside += 1; continue }
                let wv = wall.gray[wi]
                pairs.append((buffer.gray[y * w + x], wv))
                sum += wv; sumSq += wv * wv
            }
        }
        let total = pairs.count + outside
        guard !pairs.isEmpty else { return Score(error: 4, gain: 1) }
        let n = Float(pairs.count)
        let wMean = sum / n
        // Differences are measured relative to the wallpaper's own contrast.
        let wStd = max(0.03, (sumSq / n - wMean * wMean).squareRoot())
        let gain = Self.modalRatio(pairs)

        // Histogram of differences in [0, 4) → robust low percentile.
        let bins = 200
        var histogram = [Int](repeating: 0, count: bins)
        histogram[bins - 1] += outside // outside the wallpaper: worst score
        for p in pairs {
            let d = abs(p.shot - gain * p.wall) / wStd
            histogram[min(bins - 1, Int(d / 4 * Float(bins)))] += 1
        }
        let target = max(1, Int(Double(total) * WallpaperMatcher.inlierShare))
        var seen = 0
        for (bin, count) in histogram.enumerated() {
            seen += count
            if seen >= target { return Score(error: (Double(bin) + 0.5) / Double(bins) * 4, gain: gain) }
        }
        return Score(error: 4, gain: gain)
    }

    /// Per-channel brightness factor (screenshot / wallpaper), e.g. Dark Mode dimming.
    func gain(wall: RGBBuffer, rect: CGRect) -> [Double] {
        let w = buffer.width
        var channels = [[(shot: Float, wall: Float)]](repeating: [], count: 3)
        for y in rows {
            for x in 0..<w {
                guard let wi = wallIndex(x: x, y: y, wall: wall, rect: rect) else { continue }
                let si = y * w + x
                for c in 0..<3 {
                    channels[c].append((buffer.rgb[si * 3 + c], wall.rgb[wi * 3 + c]))
                }
            }
        }
        return channels.map { pairs in
            Double(min(1.5, max(0.3, Self.modalRatio(pairs))))
        }
    }
}
