import SwiftUI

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
