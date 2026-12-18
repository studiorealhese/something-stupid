import SwiftUI

/// The Lock Screen widgets. iOS draws them in one tint over the wallpaper,
/// so they are type and symbols only: the current lyric line when there is
/// one, otherwise the song. Lives in Shared so tests can render it.
struct LockScreenWidgetView: View {
    enum Kind: String, CaseIterable { case circular, rectangular, inline }

    let kind: Kind
    let content: ScreenContent

    private var isSong: Bool { content.kind == .song }

    var body: some View {
        switch kind {
        case .inline:
            Label(inlineText, systemImage: isSong ? "music.note" : "tv")
        case .circular:
            ZStack {
                Circle().fill(.white.opacity(0.16))
                VStack(spacing: 1) {
                    Image(systemName: isSong ? (content.isPlaying ? "music.note" : "pause.fill") : "tv")
                        .font(.system(size: 18, weight: .bold))
                    Text(isSong ? content.title : "SS")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 7)
                }
            }
        case .rectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(isSong ? (content.lyricLine == nil ? "NOW PLAYING" : content.title.uppercased()) : "SOMETHING STUPID",
                      systemImage: isSong ? "music.note" : "tv")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .opacity(0.75)
                if isSong, let line = content.lyricLine {
                    Text(line)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(content.title.isEmpty ? "Nothing playing" : content.title)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                    if !content.subtitle.isEmpty {
                        Text(content.subtitle)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .opacity(0.8)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var inlineText: String {
        guard isSong else { return content.title.isEmpty ? "Something Stupid" : content.title }
        if let line = content.lyricLine { return line }
        return content.subtitle.isEmpty ? content.title : "\(content.title) · \(content.subtitle)"
    }
}
