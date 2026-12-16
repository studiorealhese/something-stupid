import SwiftUI

/// Renders the layered television in the shared 800 × 900 canvas, fitted into
/// the available space without distortion. Layer order (back → front):
/// antenna, cabinet, drawers, shell, bezel, screen, screen content (masked),
/// controls, control replicas, decorations, decoration overlay.
struct TVStageView: View {
    @Bindable var model: TelevisionModel
    var reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            let k = TVCanvasSpec.fitScale(in: geo.size)
            let canvas = CGSize(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k)
            ZStack(alignment: .topLeading) {
                layer(.antenna, canvas)
                layer(.cabinet, canvas)

                ForEach(DrawerID.allCases) { drawer in
                    DrawerView(drawer: drawer, progress: model.isOpen(drawer) ? 1 : 0, canvasScale: k)
                        .zIndex(model.isOpen(drawer) ? 1 : 0)
                }

                layer(.shell, canvas)
                layer(.bezel, canvas)
                layer(.screen, canvas)
                ScreenContentView(isOn: model.isPowerOn, canvasScale: k, reduceMotion: reduceMotion)
                    .frame(width: canvas.width, height: canvas.height)
                    .clipShape(ScreenMaskShape(canvasScale: k))
                    .allowsHitTesting(false)
                layer(.controls, canvas)

                KnobReplica(canvasScale: k, angle: .degrees(model.knobDegrees))
                    .position(x: TVCanvasSpec.knobCenter.x * k, y: TVCanvasSpec.knobCenter.y * k)
                    .allowsHitTesting(false)
                PowerButtonReplica(canvasScale: k, isOn: model.isPowerOn)
                    .position(x: TVCanvasSpec.powerCenter.x * k, y: TVCanvasSpec.powerCenter.y * k)
                    .allowsHitTesting(false)

                DecorationLayer(decorations: model.appearance.decorations, canvasScale: k)
                    .frame(width: canvas.width, height: canvas.height)
                layer(.decorationOverlay, canvas)

                InteractionLayer(model: model, canvasScale: k, reduceMotion: reduceMotion)
                    .frame(width: canvas.width, height: canvas.height)
            }
            .frame(width: canvas.width, height: canvas.height)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(TVCanvasSpec.canvasSize, contentMode: .fit)
    }

    private func layer(_ layer: TVCanvasSpec.Layer, _ canvas: CGSize) -> some View {
        Image(layer.rawValue)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .frame(width: canvas.width, height: canvas.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One drawer: depth trapezoids + the drawer-front PNG layer, transformed as a
/// whole (uniform scale about its top edge, then pulled down).
struct DrawerView: View {
    let drawer: DrawerID
    var progress: CGFloat
    var canvasScale: CGFloat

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

    private var drawerAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.3) }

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
                .accessibilityLabel(drawer.accessibilityName)
                .accessibilityValue(open ? "Open" : "Closed")
                .accessibilityHint(open ? "Closes the drawer" : "Opens the drawer")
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
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { model.togglePower() }
            }
        }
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

/// Screen content, always clipped to the screen mask. v0.1 keeps the screen
/// blank: "on" is only a faint grayscale CRT glow with scanlines, no content.
struct ScreenContentView: View {
    var isOn: Bool
    var canvasScale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let k = canvasScale
        let b = TVCanvasSpec.screenBounds
        ZStack {
            if isOn {
                ZStack {
                    RadialGradient(colors: [Color(white: 0.99), Color(white: 0.86)],
                                   center: .center, startRadius: 0, endRadius: b.width * 0.62 * k)
                    Canvas { ctx, size in
                        var y: CGFloat = 0
                        let step = max(3 * k, 1.5)
                        while y < size.height {
                            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: max(k, 0.5))),
                                     with: .color(.black.opacity(0.05)))
                            y += step
                        }
                    }
                }
                .frame(width: b.width * k, height: b.height * k)
                .position(x: b.midX * k, y: b.midY * k)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .scale(scale: 0.02, anchor: .center).combined(with: .opacity),
                    removal: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Renders future stickers / notes / accessories. Empty in v0.1.
struct DecorationLayer: View {
    var decorations: [TVDecoration]
    var canvasScale: CGFloat

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            ForEach(decorations.sorted { $0.zIndex < $1.zIndex }) { item in
                let view = Image(item.assetName)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: item.size.width * k, height: item.size.height * k)
                    .scaleEffect(item.scale)
                    .rotationEffect(.degrees(item.rotationDegrees))
                    .position(x: item.center.x * k, y: item.center.y * k)
                if item.clipsToScreen {
                    view.mask(ScreenMaskShape(canvasScale: k))
                } else {
                    view
                }
            }
        }
        .allowsHitTesting(false)
    }
}
