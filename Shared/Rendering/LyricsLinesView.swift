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
    /// Song language (BCP 47) for typesetting; each line refines it by script.
    var language: String? = nil
    @Environment(\.rollingLyrics) private var rolling

    var body: some View {
        ZStack {
            if style.backgroundDim > 0 {
                Color.black.opacity(style.backgroundDim)
            }
            if style.preset == .rolling, let rolling {
                rollingList(rolling)
            } else {
                stackedLines
            }
        }
        .animation(animates ? .easeInOut(duration: 0.35) : nil, value: line)
        // Right-to-left lines (Arabic, Hebrew…) run and align from the right;
        // "leading" alignment means the start of the line in either direction.
        .environment(\.layoutDirection, LyricText.direction(of: line) == .rightToLeft ? .rightToLeft : .leftToRight)
        .typesettingLanguage(Locale.Language(identifier: LyricText.language(of: line, song: language) ?? "und"),
                             isEnabled: LyricText.language(of: line, song: language) != nil)
    }

    private var stackedLines: some View {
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

    // MARK: Rolling (lyrics-app style)

    private func rollingList(_ r: RollingLyrics) -> some View {
        let range = (r.index - 1)...(r.index + 4)
        return VStack(alignment: horizontalAlignment, spacing: 12) {
            ForEach(Array(range), id: \.self) { i in
                let current = i == r.index
                Text(rollingText(r, i))
                    .font(.system(size: style.size.points * 0.92, weight: .heavy))
                    .foregroundStyle(textColor.opacity(current ? 1 : (i < r.index ? 0.28 : 0.45)))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .scaleEffect(current ? 1 : 0.94, anchor: scaleAnchor)
                    .frame(maxWidth: .infinity, alignment: frameAlignment)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(textAlignment)
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                     .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom) }
        .animation(animates ? .spring(response: 0.55, dampingFraction: 0.86) : nil, value: r.index)
    }

    private func rollingText(_ r: RollingLyrics, _ i: Int) -> String {
        guard i >= 0, i < r.lines.count else { return " " }
        let text = r.lines[i].trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? "♪" : text
    }

    private var scaleAnchor: UnitPoint {
        switch style.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    // MARK: Colour pop, neon, poster

    private var words: [String] { line.split(separator: " ", omittingEmptySubsequences: true).map(String.init) }

    /// Words shown so far: they arrive through the first ~70% of the line.
    private var revealedWords: Int {
        let count = words.count
        guard animates, count > 0 else { return count }
        return min(count, max(1, Int((lineProgress * 1.4 * Double(count)).rounded(.up))))
    }

    static let popPalette: [Color] = [
        Color(red: 1, green: 0.24, blue: 0.65), Color(red: 1, green: 0.83, blue: 0),
        Color(red: 0, green: 0.76, blue: 1), Color(red: 0.49, green: 1, blue: 0.31),
        Color(red: 1, green: 0.48, blue: 0), Color(red: 0.63, green: 0.36, blue: 1),
    ]

    private var lineSeed: Int { line.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } }

    private var colorPop: some View {
        let shown = revealedWords
        let seed = lineSeed
        return FlowLayout(spacing: style.size.points * 0.22, lineSpacing: style.size.points * 0.05, alignment: horizontalAlignment) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                let on = i < shown
                Text(word)
                    .font(.system(size: style.size.points * 1.15, weight: .black, design: .rounded))
                    .foregroundStyle(Self.popPalette[(i + seed) % Self.popPalette.count])
                    .shadow(color: .black.opacity(0.85), radius: 0, x: 2, y: 2)
                    .rotationEffect(.degrees(Double(((i * 7 + seed) % 11) - 5)))
                    .scaleEffect(on ? 1 : 0.3)
                    .opacity(on ? 1 : 0)
                    .animation(animates ? .spring(response: 0.32, dampingFraction: 0.5) : nil, value: on)
            }
        }
    }

    private var neonColor: Color {
        if style.colorMode == .custom { return style.customColor.color }
        return Self.popPalette[lineSeed % Self.popPalette.count]
    }

    private var neon: some View {
        Text(line)
            .font(.system(size: style.size.points, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white)
            .shadow(color: neonColor, radius: 2)
            .shadow(color: neonColor, radius: 8)
            .shadow(color: neonColor.opacity(0.8), radius: 18)
            .lineLimit(3)
    }

    private var poster: some View {
        let shown = revealedWords
        let visible = Array(words.prefix(shown).suffix(4).enumerated())
        let lastIndex = visible.count - 1
        return VStack(alignment: horizontalAlignment, spacing: -style.size.points * 0.12) {
            ForEach(visible, id: \.offset) { i, word in
                Text(word.uppercased())
                    .font(.system(size: style.size.points * (i == lastIndex ? 1.6 : 0.95), weight: .black).width(.condensed))
                    .foregroundStyle(textColor.opacity(i == lastIndex ? 1 : 0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
        }
        .animation(animates ? .spring(response: 0.35, dampingFraction: 0.7) : nil, value: shown)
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
        case .colorPop:
            colorPop
        case .neon:
            neon
        case .poster:
            poster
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
            return .custom("Noteworthy-Bold", size: size * 1.05)
        case .vintageCaptions:
            return .system(size: size, weight: .bold, design: .monospaced)
        case .minimalCentered:
            return .system(size: size, weight: .light, design: .default)
        case .typewriter:
            return .custom("AmericanTypewriter", size: size)
        case .softCinematic:
            return .system(size: size, weight: .regular, design: .serif)
        case .rolling, .poster:
            return .system(size: size, weight: .heavy, design: .default)
        case .colorPop:
            return .system(size: size, weight: .black, design: .rounded)
        case .neon:
            return .system(size: size, weight: .semibold, design: .rounded)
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

/// All synced lines and the one playing, for the rolling style (app only).
struct RollingLyrics: Equatable {
    var lines: [String]
    /// -1 before the first line.
    var index: Int
}

private struct RollingLyricsKey: EnvironmentKey {
    static let defaultValue: RollingLyrics? = nil
}

extension EnvironmentValues {
    var rollingLyrics: RollingLyrics? {
        get { self[RollingLyricsKey.self] }
        set { self[RollingLyricsKey.self] = newValue }
    }
}

/// Lays words out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4
    var alignment: HorizontalAlignment = .center

    private func rows(_ sizes: [CGSize], width: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var x: CGFloat = 0
        for (i, size) in sizes.enumerated() {
            if !rows[rows.count - 1].isEmpty, x + spacing + size.width > width {
                rows.append([])
                x = 0
            }
            x += (rows[rows.count - 1].isEmpty ? 0 : spacing) + size.width
            rows[rows.count - 1].append(i)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var height: CGFloat = 0
        var widest: CGFloat = 0
        for row in rows(sizes, width: width) {
            let w = row.reduce(0) { $0 + sizes[$1].width } + spacing * CGFloat(max(row.count - 1, 0))
            widest = max(widest, w)
            height += (row.map { sizes[$0].height }.max() ?? 0) + lineSpacing
        }
        return CGSize(width: proposal.width ?? widest, height: max(height - lineSpacing, 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for row in rows(sizes, width: bounds.width) {
            let w = row.reduce(0) { $0 + sizes[$1].width } + spacing * CGFloat(max(row.count - 1, 0))
            let h = row.map { sizes[$0].height }.max() ?? 0
            var x: CGFloat
            switch alignment {
            case .leading: x = bounds.minX
            case .trailing: x = bounds.maxX - w
            default: x = bounds.minX + (bounds.width - w) / 2
            }
            for i in row {
                subviews[i].place(at: CGPoint(x: x, y: y + (h - sizes[i].height) / 2), proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width + spacing
            }
            y += h + lineSpacing
        }
    }
}
