import SwiftUI

/// Black-and-white Y2K chrome. The devices, stickers and Drops bring the
/// colour; the app itself stays pure white / black with hard outlines.
enum Y2K {
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : .black })
    static let soft = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.42, alpha: 1) })
    static let line: CGFloat = 1.5
    static let radius: CGFloat = 18

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .rounded) }
    static func label(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .heavy, design: .monospaced) }
    static func body(_ size: CGFloat = 16) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
}

/// Outlined capsule; filled when `filled`.
struct Y2KButtonStyle: ButtonStyle {
    var filled = true
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? Y2K.label(13) : Y2K.body(17).weight(.heavy))
            .textCase(compact ? .uppercase : nil)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 38 : 54)
            .padding(.horizontal, compact ? 16 : 20)
            .foregroundStyle(filled ? Y2K.paper : Y2K.ink)
            .background(Capsule().fill(filled ? Y2K.ink : Y2K.paper))
            .overlay(Capsule().stroke(Y2K.ink, lineWidth: Y2K.line))
            .opacity(isEnabled ? 1 : 0.35)
            .offset(y: configuration.isPressed ? 2 : 0)
            .background(Capsule().fill(Y2K.ink).offset(y: compact ? 0 : 3).opacity(filled || compact ? 0 : 1))
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == Y2KButtonStyle {
    static var y2k: Y2KButtonStyle { Y2KButtonStyle() }
    static var y2kOutline: Y2KButtonStyle { Y2KButtonStyle(filled: false) }
    static var y2kChip: Y2KButtonStyle { Y2KButtonStyle(filled: false, compact: true) }
}

/// Big black title with a small mono kicker, e.g. "DROPS".
struct Y2KTitle: View {
    var title: String
    var kicker: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let kicker {
                Text(kicker.uppercased()).font(Y2K.label(11)).foregroundStyle(Y2K.soft).tracking(1.5)
            }
            Text(title).font(Y2K.display(34)).foregroundStyle(Y2K.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Outlined panel used for lists (no tinted cards).
struct Y2KPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Y2K.radius, style: .continuous).fill(Y2K.paper))
            .overlay(RoundedRectangle(cornerRadius: Y2K.radius, style: .continuous).stroke(Y2K.ink, lineWidth: Y2K.line))
    }
}

/// Selectable chip (style, palette, font…).
struct Y2KChoice<Label: View>: View {
    var selected: Bool
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(Y2K.label(12))
                .textCase(.uppercase)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .foregroundStyle(selected ? Y2K.paper : Y2K.ink)
                .background(Capsule().fill(selected ? Y2K.ink : Y2K.paper))
                .overlay(Capsule().stroke(Y2K.ink, lineWidth: Y2K.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Brand wordmark; switches black/white with the appearance.
struct BrandWordmark: View {
    @Environment(\.colorScheme) private var scheme
    var height: CGFloat = 22

    var body: some View {
        Image(scheme == .dark ? "logo_wordmark_white" : "logo_wordmark_black")
            .resizable().scaledToFit().frame(height: height)
            .accessibilityLabel("Something Stupid")
    }
}

/// Pure black/white everywhere in the redesigned screens.
struct Y2KScreen: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Y2K.paper.ignoresSafeArea())
            .foregroundStyle(Y2K.ink)
            .tint(Y2K.ink)
    }
}

extension View {
    func y2kScreen() -> some View { modifier(Y2KScreen()) }
}
