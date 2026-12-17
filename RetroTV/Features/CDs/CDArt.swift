import SwiftUI

/// The burned disc: finish, optional tint, holographic or glitter effect,
/// the title in handwriting and up to three stickers. Square; the centre is a
/// real hole.
struct CDDiscView: View {
    var design: MixtapeDesign
    var title: String
    var showsStickers = true

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Image(design.finish.assetName)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .colorMultiply(tint.color)
                if design.finish == .holographic {
                    AngularGradient(colors: [.pink, .yellow, .mint, .cyan, .purple, .pink], center: .center)
                        .opacity(0.45)
                        .blendMode(.overlay)
                }
                if design.finish == .glitter {
                    GlitterField(seed: title.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) })
                }
                if design.finish == .clear {
                    Circle().stroke(Color(white: 0.55), lineWidth: d * 0.006).padding(d * 0.05)
                }
                // Inner ring and hub.
                Circle()
                    .stroke(Color(white: design.finish.isDark ? 0.4 : 0.62), lineWidth: max(d * 0.004, 0.5))
                    .frame(width: d * 0.36, height: d * 0.36)
                if !title.isEmpty {
                    titleText(d)
                }
                if showsStickers {
                    stickers(d)
                }
            }
            .frame(width: d, height: d)
            .mask(DiscShape().fill(style: FillStyle(eoFill: true)))
            .shadow(color: .black.opacity(0.18), radius: d * 0.02, y: d * 0.012)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(title.isEmpty ? "CD" : "CD: \(title)")
    }

    private var tint: TVColor { design.cdKind == nil ? .white : design.shellColor }

    private var ink: Color {
        if design.cdKind != nil, design.labelColor != .white { return design.labelColor.color }
        return design.finish.isDark ? Color(white: 0.95) : Color(white: 0.08)
    }

    private func titleText(_ d: CGFloat) -> some View {
        Text(title)
            .font(design.handwritten
                  ? .custom("BradleyHandITCTT-Bold", size: d * 0.075)
                  : .system(size: d * 0.055, weight: .heavy, design: .default))
            .foregroundStyle(ink)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
            .frame(width: d * 0.62)
            .rotationEffect(.degrees(design.handwritten ? -9 : 0))
            .offset(y: d * 0.27)
    }

    private func stickers(_ d: CGFloat) -> some View {
        let spots: [(x: CGFloat, y: CGFloat, angle: Double)] = [(0.27, 0.27, -14), (0.76, 0.31, 12), (0.24, 0.66, 8)]
        return ZStack {
            ForEach(Array(design.stickerIDs.prefix(MixtapeDesign.maxStickers).enumerated()), id: \.offset) { i, id in
                if let def = StickerDefinition.find(id) {
                    Image(def.assetName).resizable().interpolation(.high).scaledToFit()
                        .frame(width: d * 0.16, height: d * 0.16)
                        .rotationEffect(.degrees(spots[i].angle))
                        .position(x: spots[i].x * d, y: spots[i].y * d)
                }
            }
        }
        .frame(width: d, height: d)
    }
}

/// A disc with a hole: outer circle minus the spindle hole (even-odd fill).
struct DiscShape: Shape {
    var holeRatio: CGFloat = 0.11

    func path(in rect: CGRect) -> Path {
        let d = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
        let h = d * holeRatio
        p.addEllipse(in: CGRect(x: c.x - h / 2, y: c.y - h / 2, width: h, height: h))
        return p
    }
}

/// Fixed little sparkles for the glitter finish.
struct GlitterField: View {
    var seed: Int

    var body: some View {
        Canvas { context, size in
            var rng = SeededGenerator(seed: UInt64(bitPattern: Int64(seed)))
            for _ in 0..<160 {
                let x = CGFloat.random(in: 0...size.width, using: &rng)
                let y = CGFloat.random(in: 0...size.height, using: &rng)
                let r = CGFloat.random(in: 0.6...2.2, using: &rng) * size.width / 300
                let a = Double.random(in: 0.35...0.95, using: &rng)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(a)))
            }
        }
        .blendMode(.screen)
        .allowsHitTesting(false)
    }
}

/// Deterministic random numbers (SplitMix64) so glitter never jumps around.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Closed jewel case (Dreamy render) with the burned disc seen through the lid.
struct JewelCaseView: View {
    var design: MixtapeDesign
    var title: String

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height)
            ZStack {
                Image("cd_case_closed").resizable().interpolation(.high).scaledToFit()
                CDDiscView(design: design, title: title)
                    .frame(width: w * 0.757, height: w * 0.757)
                    .position(x: w * 0.51, y: w * 0.488)
                caseTint
                    .mask { Image("cd_case_closed").resizable().interpolation(.high).scaledToFit() }
                    .allowsHitTesting(false)
                // The lid's shine on top of the disc.
                LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.3),
                                       .init(color: .white.opacity(0.22), location: 0.42),
                                       .init(color: .white.opacity(0), location: 0.5),
                                       .init(color: .white.opacity(0.12), location: 0.7),
                                       .init(color: .white.opacity(0), location: 0.76)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: w * 0.86, height: w * 0.86)
                    .position(x: w * 0.51, y: w * 0.49)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: w)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(title.isEmpty ? "CD in a jewel case" : "CD in a jewel case: \(title)")
    }

    @ViewBuilder
    private var caseTint: some View {
        switch design.caseStyle {
        case .clear: Color.clear
        case .smoke: Color.black.opacity(0.22)
        case .frost: Color.white.opacity(0.32)
        case .black: Color.black.opacity(0.42)
        }
    }
}

/// The open case (Dreamy render: folded letter left, disc right). The disc is
/// ours; once it is taken out the tray shows.
struct OpenJewelCaseView: View {
    var design: MixtapeDesign
    var title: String
    var discTaken: Bool
    var onLetter: (() -> Void)? = nil

    static let aspect: CGFloat = 1774.0 / 887.0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = w / Self.aspect
            ZStack(alignment: .topLeading) {
                Image("cd_case_open").resizable().interpolation(.high).frame(width: w, height: h)
                // Empty tray over the printed disc.
                ZStack {
                    Circle().fill(Color(white: 0.9))
                    Circle().stroke(Color(white: 0.75), lineWidth: max(w * 0.002, 0.5)).padding(w * 0.02)
                    Circle().fill(Color(white: 0.8)).frame(width: w * 0.07, height: w * 0.07)
                    Circle().fill(Color(white: 0.2)).frame(width: w * 0.025, height: w * 0.025)
                }
                .frame(width: w * 0.4, height: w * 0.4)
                .position(x: w * 0.733, y: h * 0.502)
                if !discTaken {
                    CDDiscView(design: design, title: title)
                        .frame(width: w * 0.395, height: w * 0.395)
                        .position(x: w * 0.733, y: h * 0.502)
                        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
                }
                if let onLetter {
                    Button(action: onLetter) { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .frame(width: w * 0.34, height: h * 0.6)
                        .position(x: w * 0.27, y: h * 0.5)
                        .accessibilityLabel("Letter")
                        .accessibilityHint("Opens the letter tucked in the case")
                        .accessibilityIdentifier("cd.letterInCase")
                }
            }
            .frame(width: w, height: h)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
    }
}
