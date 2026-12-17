import SwiftUI

/// The device art (glossy TV or a Dreamy console) in the 1200 × 1200 canvas,
/// tinted if a finish is chosen. Shared by the stage and the widget snapshot.
struct DeviceArtView: View {
    var geometry: DeviceGeometry
    var tint: TVColor = .white
    var canvasScale: CGFloat
    var isDrawerOpen: Bool = false

    var body: some View {
        let k = canvasScale
        let art = geometry.artRect
        ZStack(alignment: .topLeading) {
            if let drawer = geometry.nativeDrawerRect {
                NativeDrawerView(isOpen: isDrawerOpen, tint: tint)
                    .frame(width: drawer.width * k, height: drawer.height * k)
                    .position(x: drawer.midX * k, y: drawer.midY * k)
            }
            ZStack {
                artImage(geometry.assetName)
                    .opacity(isDrawerOpen && geometry.device.openAssetName != nil ? 0 : 1)
                if let open = geometry.device.openAssetName, geometry.variant == .stage {
                    artImage(open).opacity(isDrawerOpen ? 1 : 0)
                }
            }
            .frame(width: art.width * k, height: art.height * k)
            .position(x: art.midX * k, y: art.midY * k)
        }
        .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func artImage(_ name: String) -> some View {
        let image = Image(name).resizable().interpolation(.high).antialiased(true)
        if tint == .white {
            image
        } else if let mask = geometry.device.tintMaskName {
            // Colour only the light shell; screen, chrome and outlines keep their shading.
            image.overlay {
                tint.color
                    .mask { Image(mask).resizable().interpolation(.high) }
                    .blendMode(.multiply)
            }
            .compositingGroup()
        } else {
            image.colorMultiply(tint.color)
        }
    }
}

/// A small glossy drawer the consoles sit on (they have none in their art).
struct NativeDrawerView: View {
    var isOpen: Bool
    var tint: TVColor = .white

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let radius = h * 0.28
            ZStack {
                if isOpen {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color(white: 0.12))
                        .frame(height: h * 0.55)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 1), Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
                    .colorMultiply(tint.color)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(LinearGradient(colors: [.white, Color(white: 0.62)], startPoint: .top, endPoint: .bottom), lineWidth: max(h * 0.03, 1)))
                    .shadow(color: .black.opacity(0.18), radius: h * 0.08, y: h * 0.05)
                    .overlay {
                        Capsule()
                            .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.55), Color(white: 0.9)],
                                                 startPoint: .top, endPoint: .bottom))
                            .overlay(Capsule().stroke(Color(white: 0.45), lineWidth: max(h * 0.015, 0.5)))
                            .frame(width: w * 0.2, height: h * 0.16)
                    }
                    .frame(height: h * (isOpen ? 0.9 : 0.82))
                    .offset(y: isOpen ? h * 0.12 : 0)
            }
            .frame(width: w, height: h)
        }
    }
}

/// The stage for raster devices: art, live screen (clipped to the glass),
/// glass glare, stickers and the tappable drawer and dial.
struct DeviceStageView: View {
    @Bindable var model: TelevisionModel
    var appearance: TVAppearance
    var reduceMotion: Bool
    var screen: AnyView? = nil

    var body: some View {
        let g = DeviceGeometry.stage(appearance.device)
        GeometryReader { geo in
            let k = TVCanvasSpec.fitScale(in: geo.size)
            let canvas = CGSize(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k)
            let bounds = g.screenRect
            ZStack(alignment: .topLeading) {
                DeviceArtView(geometry: g, tint: appearance.bodyColor, canvasScale: k, isDrawerOpen: model.openDrawer != nil)

                Group {
                    if let screen {
                        screen
                    } else {
                        ScreenContentView(isOn: model.isPowerOn, canvasScale: 1, reduceMotion: reduceMotion)
                    }
                }
                .frame(width: bounds.width, height: bounds.height)
                .scaleEffect(k)
                .frame(width: bounds.width * k, height: bounds.height * k)
                .overlay(GlassGlare())
                .clipShape(DeviceScreenShape(geometry: g, scale: k))
                .position(x: bounds.midX * k, y: bounds.midY * k)
                .allowsHitTesting(false)

                DecorationLayer(decorations: appearance.decorations, canvasScale: k)

                DeviceControls(model: model, geometry: g, canvasScale: k, reduceMotion: reduceMotion)
                    .frame(width: canvas.width, height: canvas.height)
            }
            .frame(width: canvas.width, height: canvas.height)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(TVCanvasSpec.canvasSize, contentMode: .fit)
    }
}

/// Soft reflection over live content so it reads as behind curved glass.
struct GlassGlare: View {
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.0)],
                               startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.6))
                Ellipse()
                    .fill(Color.white.opacity(0.07))
                    .frame(width: geo.size.width * 0.5, height: geo.size.height * 0.22)
                    .offset(x: geo.size.width * 0.08, y: geo.size.height * 0.05)
                    .blur(radius: geo.size.width * 0.02)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Accessible hit targets: the drawer (letters, gifts and CDs) and the dial.
private struct DeviceControls: View {
    @Bindable var model: TelevisionModel
    var geometry: DeviceGeometry
    var canvasScale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let k = canvasScale
        ZStack(alignment: .topLeading) {
            if let rect = geometry.drawerRect ?? geometry.nativeDrawerRect {
                let open = model.isOpen(.center)
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { model.toggle(.center) }
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: max(rect.width * k, 44), height: max(rect.height * k * 1.3, 44))
                .position(x: rect.midX * k, y: rect.midY * k)
                .accessibilityLabel("Drawer")
                .accessibilityValue(open ? "Open" : "Closed")
                .accessibilityHint(open ? "Closes the drawer" : "Opens the drawer to see what's inside")
                .accessibilityIdentifier("drawer.0")
            }
            if let knob = geometry.knobRect {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7)) { model.turnKnob() }
                } label: {
                    Circle().fill(Color.clear).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .frame(width: max(knob.width * k, 44), height: max(knob.height * k, 44))
                .position(x: knob.midX * k, y: knob.midY * k)
                .accessibilityLabel("Channel dial")
                .accessibilityValue("Next channel")
                .accessibilityIdentifier("control.knob")
            }
        }
    }
}
