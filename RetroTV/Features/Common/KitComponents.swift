import SwiftUI

/// Grayscale palette from DESIGN_SYSTEM.md (black #171717, paper #FAFAFA,
/// silver #DDDDDD, muted #666666), with dark-mode counterparts.
enum Theme {
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.98, alpha: 1) })
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.93, alpha: 1) : UIColor(white: 0.09, alpha: 1) })
    static let softInk = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.65, alpha: 1) : UIColor(white: 0.40, alpha: 1) })
    static let card = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(white: 1.0, alpha: 1) })
    static let silver = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.3, alpha: 1) : UIColor(white: 0.867, alpha: 1) })
    static let rounded = Font.Design.rounded
}

/// Black capsule, full width ("Continue", "Send note").
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Theme.paper)
            .background(Capsule().fill(Theme.ink.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.3)))
            .contentShape(Capsule())
    }
}

/// Outlined capsule, full width ("Not now", "Decline").
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Theme.ink)
            .background(Capsule().fill(Theme.card.opacity(configuration.isPressed ? 0.6 : 1)))
            .overlay(Capsule().stroke(Theme.ink, lineWidth: 1.5))
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var kitPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var kitSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// Small selectable capsule ("Photos / Video / Patterns", "Body / Screen").
struct KitPill: View {
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
                .background(Capsule().fill(isSelected ? Theme.ink : Theme.card))
                .overlay(Capsule().stroke(Theme.ink, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A row of pills bound to a selection.
struct KitPillPicker<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var title: (Value) -> String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    KitPill(title: title(option), isSelected: option == selection) { selection = option }
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

/// Title + subtitle + chevron, as in the kit's settings and channel lists.
struct KitRow: View {
    var title: String
    var subtitle: String?
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Theme.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                }
            }
            Spacer(minLength: 8)
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.softInk)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Bold rounded title with a muted subtitle, the header of every kit screen.
struct KitHeader: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.softInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A kit icon (13_icons) at 22 pt, falling back to an SF Symbol.
struct KitIcon: View {
    var name: String
    var size: CGFloat = 22

    var body: some View {
        Image("icon_\(name)")
            .resizable()
            .renderingMode(.template)
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

/// Close button for sheets.
struct SheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss
    var identifier = "sheet.close"

    var body: some View {
        Button { dismiss() } label: {
            KitIcon(name: "close", size: 18)
                .frame(width: 44, height: 44)
        }
        .foregroundStyle(Theme.ink)
        .accessibilityLabel("Close")
        .accessibilityIdentifier(identifier)
    }
}

/// Inline error / info message.
struct KitNotice: View {
    enum Tone { case info, warning, error }
    var text: String
    var tone: Tone = .info

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: tone == .info ? "info.circle" : "exclamationmark.triangle")
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(.footnote, design: .rounded))
        .foregroundStyle(tone == .error ? Color.red : (tone == .warning ? Color.orange : Theme.softInk))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.silver, lineWidth: 1))
    }
}

/// A sticker from the catalogue or a custom image.
struct StickerImage: View {
    var item: InventoryItem

    var body: some View {
        if let file = item.customImageFileName, let image = MediaImageCache.shared.image(file, maxPixel: 300) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else if let def = item.definition {
            Image(def.assetName).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "questionmark.square.dashed").resizable().aspectRatio(contentMode: .fit).foregroundStyle(Theme.softInk)
        }
    }
}

extension View {
    /// Standard sheet chrome: paper background, rounded design, ink tint.
    func kitSheet() -> some View {
        self
            .background(Theme.paper.ignoresSafeArea())
            .fontDesign(.rounded)
            .tint(Theme.ink)
    }
}
