import SwiftUI

/// Renders the current lyric line (and optionally the next) in one of the seven
/// presets. Sizes are in screen units (the screen is 370 × 287).
struct LyricsLinesView: View {
    var line: String
    var next: String?
    var style: LyricsStyle
    /// True when the screen behind is light (so automatic text is dark).
    var lightBackground: Bool
    /// 0…1 through the current line: drives word highlight and typewriter reveal.
    var lineProgress: Double
    var animates: Bool

    var body: some View {
        ZStack {
            if style.backgroundDim > 0 {
                Color.black.opacity(style.backgroundDim)
            }
            VStack(alignment: horizontalAlignment, spacing: 8) {
                if style.position != .top { Spacer(minLength: 0) }
                currentLine
                    .id(line)
                    .transition(lineTransition)
                if style.showNextLine, let next, !next.isEmpty {
                    Text(next)
                        .font(font(size: style.size.points * 0.68, emphasis: false))
                        .foregroundStyle(textColor.opacity(0.6))
                        .lineLimit(2)
                        .id("next-" + next)
                        .transition(.opacity)
                }
                if style.position != .bottom { Spacer(minLength: 0) }
            }
            .multilineTextAlignment(textAlignment)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .minimumScaleFactor(0.5)
        }
        .animation(animates ? .easeInOut(duration: 0.35) : nil, value: line)
    }

    // MARK: Pieces

    @ViewBuilder
    private var currentLine: some View {
        switch style.preset {
        case .vintageCaptions:
            Text(line)
                .font(font(size: style.size.points, emphasis: true))
                .foregroundStyle(Color.white)
                .lineLimit(3)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.85))
        case .wordHighlight:
            Text(highlighted)
                .font(font(size: style.size.points, emphasis: true))
                .lineLimit(3)
        case .typewriter where style.transition == .typewriter:
            Text(revealed)
                .font(font(size: style.size.points, emphasis: false))
                .foregroundStyle(textColor)
                .lineLimit(3)
        default:
            Text(line)
                .font(font(size: style.size.points, emphasis: true))
                .foregroundStyle(textColor)
                .shadow(color: style.preset == .softCinematic ? .black.opacity(0.6) : .clear, radius: 6, y: 2)
                .lineLimit(3)
        }
    }

    /// The current word gets a solid highlight box in `highlightColor`.
    private var highlighted: AttributedString {
        let words = line.split(separator: " ", omittingEmptySubsequences: true)
        guard !words.isEmpty else { return AttributedString(line) }
        let index = min(Int(max(lineProgress, 0) * Double(words.count)), words.count - 1)
        var result = AttributedString()
        let highlight = style.highlightColor.color
        let onHighlight: Color = style.highlightColor.isDark ? .white : .black
        for (i, word) in words.enumerated() {
            var part = AttributedString(String(word))
            if i == index {
                part.foregroundColor = onHighlight
                part.backgroundColor = highlight
            } else {
                part.foregroundColor = textColor
            }
            result += part
            if i < words.count - 1 {
                var space = AttributedString(" ")
                space.foregroundColor = textColor
                result += space
            }
        }
        return result
    }

    private var revealed: String {
        let count = line.count
        let shown = Int((min(max(lineProgress * 2.2, 0), 1) * Double(count)).rounded(.up))
        return String(line.prefix(max(shown, 1)))
    }

    // MARK: Style

    private var textColor: Color {
        switch style.colorMode {
        case .automatic:
            let darkBehind = !lightBackground || style.backgroundDim >= 0.35
            return darkBehind ? .white : Color(white: TVCanvasSpec.inkGray)
        case .light: return .white
        case .dark: return Color(white: TVCanvasSpec.inkGray)
        case .custom: return style.customColor.color
        }
    }

    private func font(size: CGFloat, emphasis: Bool) -> Font {
        switch style.preset {
        case .classicKaraoke, .wordHighlight:
            return .system(size: size, weight: emphasis ? .bold : .regular, design: .rounded)
        case .handwritten:
            // System cursive font shipped with iOS; a licensed brand font must
            // be chosen before release (see DESIGN_SYSTEM.md).
            return .custom("BradleyHandITCTT-Bold", size: size * 1.05)
        case .vintageCaptions:
            return .system(size: size, weight: .bold, design: .monospaced)
        case .minimalCentered:
            return .system(size: size, weight: .light, design: .default)
        case .typewriter:
            return .custom("AmericanTypewriter", size: size)
        case .softCinematic:
            return .system(size: size, weight: .regular, design: .serif)
        }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch style.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private var textAlignment: TextAlignment {
        switch style.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private var frameAlignment: Alignment {
        switch style.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private var lineTransition: AnyTransition {
        guard animates else { return .identity }
        switch style.transition {
        case .fade, .typewriter: return .opacity
        case .slide: return .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity)
        case .none: return .identity
        }
    }
}
