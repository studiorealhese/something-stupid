import SwiftUI

/// Screen clip from `12_screen_mask.svg`, scaled from canvas coordinates.
/// All future screen artwork must be clipped with this shape.
struct ScreenMaskShape: Shape {
    var canvasScale: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = canvasScale
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        var path = Path()
        // M188 245 Q172 245 173 272 L185 505 Q186 532 214 532 L505 532
        // Q529 532 530 505 L542 273 Q543 245 517 245 Z
        path.move(to: p(188, 245))
        path.addQuadCurve(to: p(173, 272), control: p(172, 245))
        path.addLine(to: p(185, 505))
        path.addQuadCurve(to: p(214, 532), control: p(186, 532))
        path.addLine(to: p(505, 532))
        path.addQuadCurve(to: p(530, 505), control: p(529, 532))
        path.addLine(to: p(542, 273))
        path.addQuadCurve(to: p(517, 245), control: p(543, 245))
        path.closeSubpath()
        return path
    }
}

/// Vector replica of the channel knob in `06_controls.svg`, drawn exactly over
/// the raster knob so it can rotate. Covers the raster knob completely.
struct KnobReplica: View {
    var canvasScale: CGFloat
    var angle: Angle

    var body: some View {
        let k = canvasScale
        let r = TVCanvasSpec.knobRadius * k
        let ink = Color(white: TVCanvasSpec.inkGray)
        ZStack {
            Circle().fill(Color(white: 0xDD / 255.0))
            Circle().stroke(ink, lineWidth: TVCanvasSpec.strokeWidth * k)
            // M605 419 L637 387 → a diagonal bar through the centre, stroke 8.
            Path { path in
                path.move(to: CGPoint(x: r - 16 * k, y: r + 16 * k))
                path.addLine(to: CGPoint(x: r + 16 * k, y: r - 16 * k))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 8 * k, lineCap: .round))
            .rotationEffect(angle)
        }
        .frame(width: r * 2, height: r * 2)
    }
}

/// Vector replica of the power button in `06_controls.svg`.
struct PowerButtonReplica: View {
    var canvasScale: CGFloat
    var isOn: Bool

    var body: some View {
        let k = canvasScale
        let r = TVCanvasSpec.powerRadius * k
        let ink = Color(white: TVCanvasSpec.inkGray)
        ZStack {
            Circle().fill(isOn ? Color(white: 0.86) : .white)
            Circle().stroke(ink, lineWidth: TVCanvasSpec.strokeWidth * k)
            Path { path in
                // Local coords: button centre is (r, r) == canvas (621, 479).
                func c(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r + (x - 621) * k, y: r + (y - 479) * k) }
                path.move(to: c(621, 466))
                path.addLine(to: c(621, 479))
                // A11 11 from (613,470) to (629,470), large arc around the bottom.
                let arcCentre = c(621, 470 + (121.0 - 64.0).squareRoot())
                let start = Angle.radians(atan2(-(121.0 - 64.0).squareRoot(), -8))
                path.move(to: c(613, 470))
                path.addRelativeArc(center: arcCentre, radius: 11 * k, startAngle: start, delta: .degrees(-(360 - 2 * 46.66)))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 3 * k, lineCap: .round, lineJoin: .round))
        }
        .frame(width: r * 2, height: r * 2)
    }
}
