import CoreGraphics
import SwiftUI

/// Drawer opening geometry from `15_animation_frames/*/drawer_open_08.svg`:
///   closed front: (353, 925, 494 × 181)
///   open front:   (341, 1013, 518 × 146)  – pulled 88 down, 12 wider each
///                 side and shorter, as if seen from above.
///   opening:      the closed slot filled with ink (the drawer's inside).
/// The same deltas apply to every drawer.
enum DrawerGeometry {
    static let pullDistance: CGFloat = 88
    static let widen: CGFloat = 12
    static let openHeight: CGFloat = 146
    static let cornerRadius: CGFloat = 18

    static func frontRect(closed r: CGRect, progress p: CGFloat) -> CGRect {
        let p = clamp(p)
        let w = r.width + 2 * widen * p
        let h = r.height + (openHeight - r.height) * p
        return CGRect(x: r.midX - w / 2, y: r.minY + pullDistance * p, width: w, height: h)
    }

    /// Tappable area: closed slot plus the pulled-out front.
    static func hitRect(closed r: CGRect, progress p: CGFloat) -> CGRect {
        r.union(frontRect(closed: r, progress: p))
    }

    private static func clamp(_ p: CGFloat) -> CGFloat { min(max(p, 0), 1) }
}

/// Animatable drawer front (rounded rectangle) in canvas coordinates × scale.
struct DrawerFrontShape: Shape {
    var closedRect: CGRect
    var progress: CGFloat
    var canvasScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = DrawerGeometry.frontRect(closed: closedRect, progress: progress)
        let k = canvasScale
        return Path(roundedRect: CGRect(x: f.minX * k, y: f.minY * k, width: f.width * k, height: f.height * k),
                    cornerRadius: DrawerGeometry.cornerRadius * k, style: .continuous)
    }
}
