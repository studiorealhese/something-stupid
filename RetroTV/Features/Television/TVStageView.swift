import SwiftUI

/// Renders the layered television in the shared 1200 × 1200 canvas, fitted into
/// the available space without distortion. Layer order (back → front):
/// antenna, cabinet, drawers, legs, shell (+ pattern), bezel, screen glass,
/// live screen content (masked), controls, decorations.
struct TVStageView: View {
    @Bindable var model: TelevisionModel
    var appearance: TVAppearance
    var reduceMotion: Bool
    var unreadNotes: Bool = false
    var unopenedGifts: Bool = false
    /// The live screen, laid out in screen units (`TVCanvasSpec.screenBounds` size).
    var screen: AnyView? = nil

    var body: some View {
        if appearance.device.isRaster {
            DeviceStageView(model: model, appearance: appearance, reduceMotion: reduceMotion, screen: screen)
        } else {
            layeredStage
        }
    }

    private var layeredStage: some View {
        GeometryReader { geo in
            let k = TVCanvasSpec.fitScale(in: geo.size)
            let canvas = CGSize(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k)
            let bounds = TVCanvasSpec.screenBounds
            ZStack(alignment: .topLeading) {
                TVBodyBackView(appearance: appearance, canvasScale: k, openDrawer: model.openDrawer,
                               unreadNotes: unreadNotes, unopenedGifts: unopenedGifts)

                Group {
                    if let screen {
                        screen
                    } else {
                        ScreenContentView(isOn: model.isPowerOn, canvasScale: 1, reduceMotion: reduceMotion)
                            .frame(width: bounds.width, height: bounds.height)
                    }
                }
                .frame(width: bounds.width, height: bounds.height)
                .scaleEffect(k)
                .frame(width: bounds.width * k, height: bounds.height * k)
                .clipShape(ScreenMaskShape.local(scale: k))
                .position(x: bounds.midX * k, y: bounds.midY * k)
                .allowsHitTesting(false)

                TVBodyFrontView(appearance: appearance, canvasScale: k, isPowerOn: model.isPowerOn)

                DecorationLayer(decorations: appearance.decorations, canvasScale: k)

                InteractionLayer(model: model, canvasScale: k, reduceMotion: reduceMotion,
                                 unreadNotes: unreadNotes, unopenedGifts: unopenedGifts)
                    .frame(width: canvas.width, height: canvas.height)
            }
            .frame(width: canvas.width, height: canvas.height)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(TVCanvasSpec.canvasSize, contentMode: .fit)
    }
}

/// One drawer: the dark opening, whatever is inside, and the front, which
/// slides down and widens as it opens (`DrawerGeometry`).
struct DrawerView: View {
    let drawer: DrawerID
    var progress: CGFloat
    var canvasScale: CGFloat
    var tint: TVColor = .white
    /// Asset names shown inside the open drawer.
    var contents: [String] = []

    var body: some View {
        let k = canvasScale
        let r = drawer.closedRect
        let f = DrawerGeometry.frontRect(closed: r, progress: progress)
        let ink = Color(white: TVCanvasSpec.inkGray)
        let radius = DrawerGeometry.cornerRadius * k
        let line = TVCanvasSpec.strokeWidth * k
        ZStack(alignment: .topLeading) {
            if progress > 0 {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(ink)
                    .frame(width: r.width * k, height: r.height * k)
                    .position(x: r.midX * k, y: r.midY * k)
                    .transition(.opacity)
                let item = min(r.height * 0.62, r.width / CGFloat(max(contents.count, 1)) * 0.8)
                HStack(spacing: 18 * k) {
                    ForEach(contents, id: \.self) { name in
                        Image(name).resizable().interpolation(.high).scaledToFit()
                            .frame(width: item * k, height: item * k)
                    }
                }
                .frame(width: r.width * k)
                .position(x: r.midX * k, y: (f.minY - item * 0.3) * k)
            }
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(tint.color)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(ink, lineWidth: line))
                .frame(width: f.width * k, height: f.height * k)
                .position(x: f.midX * k, y: f.midY * k)
            Group {
                if drawer == .center {
                    DrawerHeart()
                        .fill(Color.white)
                        .overlay(DrawerHeart().stroke(ink, style: StrokeStyle(lineWidth: 6 * k, lineCap: .round, lineJoin: .round)))
                        .frame(width: 66 * k, height: 58 * k)
                } else {
                    Capsule().fill(ink).frame(width: 95 * k, height: line)
                }
            }
            .colorMultiply(tint.color)
            .position(x: f.midX * k, y: (f.minY + f.height * 0.43) * k)
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The heart on the middle drawer (`09_drawer_center.svg`), fitted to its frame.
struct DrawerHeart: Shape {
    func path(in rect: CGRect) -> Path {
        // Source path spans x −52…52, y −16…74 around (0, 0).
        let sx = rect.width / 104, sy = rect.height / 90
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + (x + 52) * sx, y: rect.minY + (y + 16) * sy) }
        var path = Path()
        path.move(to: p(0, 9))
        path.addCurve(to: p(-38, 40), control1: p(-36, -25), control2: p(-65, 11))
        path.addLine(to: p(0, 74))
        path.addLine(to: p(38, 40))
        path.addCurve(to: p(0, 9), control1: p(65, 11), control2: p(36, -25))
        path.closeSubpath()
        return path
    }
}

/// Transparent, accessible hit targets laid over the artwork.
private struct InteractionLayer: View {
    @Bindable var model: TelevisionModel
    var canvasScale: CGFloat
    var reduceMotion: Bool
    var unreadNotes: Bool
    var unopenedGifts: Bool

    private var drawerAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.26) }

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            // The open drawer sits on top (zIndex) so it receives taps first.
            ForEach(DrawerID.visualOrder) { drawer in
                let open = model.isOpen(drawer)
                let rect = DrawerGeometry.hitRect(closed: drawer.closedRect, progress: open ? 1 : 0)
                Button {
                    withAnimation(drawerAnimation) { model.toggle(drawer) }
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: rect.width * k, height: rect.height * k)
                .position(x: rect.midX * k, y: rect.midY * k)
                .accessibilityLabel(label(for: drawer))
                .accessibilityValue(open ? "Open" : "Closed")
                .accessibilityHint(open ? "Closes the drawer" : "Opens the \(drawer.purpose.lowercased()) drawer")
                .accessibilityIdentifier("drawer.\(drawer.rawValue)")
                .accessibilityAddTraits(open ? .isSelected : [])
                .zIndex(open ? 1 : 0)
            }

            controlButton(center: TVCanvasSpec.channelDotsCenter, size: TVCanvasSpec.channelDotsHitSize,
                          label: "Channel buttons", value: "Next channel", id: "knob") {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7)) { model.turnKnob() }
            }
            controlButton(center: TVCanvasSpec.powerBarsCenter, size: TVCanvasSpec.powerBarsHitSize,
                          label: "Power", value: model.isPowerOn ? "On" : "Off", id: "power") {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { model.togglePower() }
            }
        }
    }

    private func label(for drawer: DrawerID) -> String {
        var parts = [drawer.accessibilityName]
        if drawer == .center && unreadNotes { parts.append("unread note") }
        if drawer == .left && unopenedGifts { parts.append("gift waiting") }
        return parts.joined(separator: ", ")
    }

    private func controlButton(center: CGPoint, size: CGSize, label: String, value: String, id: String, action: @escaping () -> Void) -> some View {
        let k = canvasScale
        return Button(action: action) {
            Capsule().fill(Color.clear).contentShape(Capsule())
        }
        .buttonStyle(PressDimStyle())
        .frame(width: max(size.width * k, 44), height: max(size.height * k, 44))
        .position(x: center.x * k, y: center.y * k)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityIdentifier("control.\(id)")
    }
}

/// Press feedback for physical controls: a soft shadow-dot while held.
private struct PressDimStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)).padding(8))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Fallback screen when no live content is supplied: a faint CRT glow.
struct ScreenContentView: View {
    var isOn: Bool
    var canvasScale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        ZStack {
            if isOn {
                RadialGradient(colors: [Color(white: 0.99), Color(white: 0.86)], center: .center, startRadius: 0, endRadius: 330)
            } else {
                Color(white: TVCanvasSpec.inkGray)
            }
        }
        .accessibilityHidden(true)
    }
}

extension DrawerID {
    /// What each drawer keeps.
    var purpose: String {
        switch self {
        case .center: return "Letters"
        case .left: return "Gifts"
        case .right: return "Stickers"
        }
    }
}
