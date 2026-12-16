import CoreGraphics
import SwiftUI

/// Drawer opening geometry derived from `11_drawer_open_template.svg`
/// (top-left drawer) and generalised to every drawer:
///   closed front: (70, 705, 328 × 63)
///   open front:   (42, 755, 388 × 63)   – pulled 50 down, ~18 % wider
///   depth:        dark trapezoid from the opening to the front's top edge,
///                 lighter inner floor 28 deep, inset 21 at the bottom.
/// The front is scaled *uniformly* (no distortion of the PNG layer).
enum DrawerGeometry {
    static let pullDistance: CGFloat = 50
    static let openScale: CGFloat = 388.0 / 328.0
    static let innerDepth: CGFloat = 28
    static let innerInset: CGFloat = 21

    static func frontScale(progress p: CGFloat) -> CGFloat {
        1 + (openScale - 1) * clamp(p)
    }

    /// Front rectangle in canvas coordinates. The PNG is scaled about the
    /// closed front's top-centre and translated down.
    static func frontRect(closed r: CGRect, progress p: CGFloat) -> CGRect {
        let s = frontScale(progress: p)
        let w = r.width * s, h = r.height * s
        return CGRect(x: r.midX - w / 2, y: r.minY + pullDistance * clamp(p), width: w, height: h)
    }

    /// Anchor (unit point of the 800 × 900 canvas) used for `scaleEffect`.
    static func scaleAnchor(closed r: CGRect) -> UnitPoint {
        UnitPoint(x: r.midX / TVCanvasSpec.canvasSize.width, y: r.minY / TVCanvasSpec.canvasSize.height)
    }

    /// Outer (dark) trapezoid: opening edge → front top edge.
    static func outerDepth(closed r: CGRect, progress p: CGFloat) -> [CGPoint] {
        let f = frontRect(closed: r, progress: p)
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                CGPoint(x: f.maxX, y: f.minY), CGPoint(x: f.minX, y: f.minY)]
    }

    /// Inner (lighter) trapezoid: the empty drawer floor seen from above.
    static func innerDepth(closed r: CGRect, progress p: CGFloat) -> [CGPoint] {
        let p = clamp(p)
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                CGPoint(x: r.maxX - innerInset * p, y: r.minY + innerDepth * p),
                CGPoint(x: r.minX + innerInset * p, y: r.minY + innerDepth * p)]
    }

    /// Tappable area: closed slot plus the pulled-out front.
    static func hitRect(closed r: CGRect, progress p: CGFloat) -> CGRect {
        r.union(frontRect(closed: r, progress: p))
    }

    private static func clamp(_ p: CGFloat) -> CGFloat { min(max(p, 0), 1) }
}

/// Animatable trapezoid drawn in canvas coordinates × `canvasScale`.
struct DrawerDepthShape: Shape {
    enum Part { case outer, inner }

    var closedRect: CGRect
    var part: Part
    var progress: CGFloat
    var canvasScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard progress > 0.001 else { return path }
        let pts = part == .outer
            ? DrawerGeometry.outerDepth(closed: closedRect, progress: progress)
            : DrawerGeometry.innerDepth(closed: closedRect, progress: progress)
        path.addLines(pts.map { CGPoint(x: $0.x * canvasScale, y: $0.y * canvasScale) })
        path.closeSubpath()
        return path
    }
}
