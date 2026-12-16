import SwiftUI

/// Renders the layered television in the shared 800 × 900 canvas, fitted into
/// the available space without distortion. Layer order (back → front):
/// antenna, cabinet, mail indicators, drawers, shell (+ pattern), bezel,
/// screen glass, live screen content (masked), controls, decorations, overlay.
struct TVStageView: View {
    @Bindable var model: TelevisionModel
    var appearance: TVAppearance
    var reduceMotion: Bool
    var unreadNotes: Bool = false
    var unopenedGifts: Bool = false
    /// The live screen, laid out in screen units (370 × 287).
    var screen: AnyView? = nil

    var body: some View {
        GeometryReader { geo in
            let k = TVCanvasSpec.fitScale(in: geo.size)
            let canvas = CGSize(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k)
            let bounds = TVCanvasSpec.screenBounds
            ZStack(alignment: .topLeading) {
                TVBodyBackView(appearance: appearance, canvasScale: k, openDrawer: model.openDrawer,
                               unreadNotes: unreadNotes && model.openDrawer != .topLeft,
                               unopenedGifts: unopenedGifts && model.openDrawer != .topRight,
                               animateIndicators: !reduceMotion)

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

                TVBodyFrontView(appearance: appearance, canvasScale: k, isPowerOn: model.isPowerOn, knobDegrees: model.knobDegrees)

                DecorationLayer(decorations: appearance.decorations, canvasScale: k)
                TVLayerImage(layer: .decorationOverlay, canvasScale: k)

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

/// One drawer: depth trapezoids + the drawer-front PNG layer, transformed as a
/// whole (uniform scale about its top edge, then pulled down).
struct DrawerView: View {
    let drawer: DrawerID
    var progress: CGFloat
    var canvasScale: CGFloat
    var tint: TVColor = .white

    var body: some View {
        let k = canvasScale
        let r = drawer.closedRect
        let ink = Color(white: TVCanvasSpec.inkGray)
        let stroke = StrokeStyle(lineWidth: TVCanvasSpec.strokeWidth * k, lineCap: .round, lineJoin: .round)
        let outer = DrawerDepthShape(closedRect: r, part: .outer, progress: progress, canvasScale: k)
        let inner = DrawerDepthShape(closedRect: r, part: .inner, progress: progress, canvasScale: k)
        ZStack(alignment: .topLeading) {
            outer.fill(Color(white: 0x55 / 255.0))
            outer.stroke(ink, style: stroke)
            inner.fill(Color(white: 0xAA / 255.0))
            inner.stroke(ink, style: stroke)
            Image(drawer.layer.rawValue)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .colorMultiply(tint.color)
                .scaleEffect(DrawerGeometry.frontScale(progress: progress), anchor: DrawerGeometry.scaleAnchor(closed: r))
                .offset(y: DrawerGeometry.pullDistance * progress * k)
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
            ForEach(DrawerID.allCases) { drawer in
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

            controlButton(center: TVCanvasSpec.knobCenter, radius: TVCanvasSpec.knobRadius + 6,
                          label: "Channel knob", value: "Position \(model.knobTurns + 1) of 8", id: "knob") {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7)) { model.turnKnob() }
            }
            controlButton(center: TVCanvasSpec.powerCenter, radius: TVCanvasSpec.powerRadius + 8,
                          label: "Power", value: model.isPowerOn ? "On" : "Off", id: "power") {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { model.togglePower() }
            }
        }
    }

    private func label(for drawer: DrawerID) -> String {
        var parts = [drawer.accessibilityName]
        if drawer == .topLeft && unreadNotes { parts.append("unread note") }
        if drawer == .topRight && unopenedGifts { parts.append("gift waiting") }
        return parts.joined(separator: ", ")
    }

    private func controlButton(center: CGPoint, radius: CGFloat, label: String, value: String, id: String, action: @escaping () -> Void) -> some View {
        let k = canvasScale
        return Button(action: action) {
            Circle().fill(Color.clear).contentShape(Circle())
        }
        .buttonStyle(PressDimStyle())
        .frame(width: radius * 2 * k, height: radius * 2 * k)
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
            .background(Circle().fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)).padding(6))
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
                RadialGradient(colors: [Color(white: 0.99), Color(white: 0.86)], center: .center, startRadius: 0, endRadius: 230)
            } else {
                Color(white: 0x22 / 255.0)
            }
        }
        .accessibilityHidden(true)
    }
}

extension DrawerID {
    /// What each drawer keeps.
    var purpose: String {
        switch self {
        case .topLeft: return "Letters"
        case .topRight: return "Gifts"
        case .bottomLeft: return "Stickers"
        case .bottomRight: return "Memories"
        }
    }
}
