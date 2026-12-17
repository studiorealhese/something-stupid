import AppIntents
import SwiftUI
import WidgetKit

@main
struct RetroTVWidgetBundle: WidgetBundle {
    var body: some Widget {
        RetroTVWidget()
    }
}

// MARK: - Configuration (long-press the widget → Edit Widget)

enum TVWidgetAppearance: String, AppEnum {
    case app, floating, classic

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static var caseDisplayRepresentations: [TVWidgetAppearance: DisplayRepresentation] = [
        .app: "Same as in the app",
        .floating: "Floating",
        .classic: "Classic",
    ]
}

struct TVWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Television"
    static var description = IntentDescription("Choose how the TV sits on your Home Screen.")

    @Parameter(title: "Appearance", default: .app)
    var appearance: TVWidgetAppearance

    init() {}
}

struct RetroTVWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: DeepLink.widgetKind, intent: TVWidgetIntent.self, provider: RetroTVProvider()) { entry in
            RetroTVWidgetView(entry: entry)
        }
        .configurationDisplayName("Something Stupid TV")
        .description("Your little TV: floating on the wallpaper or in a classic frame.")
        .supportedFamilies([.systemSmall, .systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Timeline

struct RetroTVEntry: TimelineEntry {
    let date: Date
    let size: TVWidgetSize
    let mode: WidgetMode
    let config: WidgetPlacementConfig?
    let wallpaper: CGImage?
    let classic: ClassicBackground
    let classicPhoto: CGImage?
    let artwork: WidgetTVArtwork?
}

struct RetroTVProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RetroTVEntry {
        RetroTVEntry(date: .now, size: Self.size(for: context.family), mode: .classic, config: nil, wallpaper: nil,
                     classic: ClassicBackground(), classicPhoto: nil, artwork: nil)
    }

    func snapshot(for configuration: TVWidgetIntent, in context: Context) async -> RetroTVEntry {
        if context.isPreview { return placeholder(in: context) }
        return WidgetTimelineBuilder(context: context, appearance: configuration.appearance).entries(from: .now, limit: 1).first
            ?? placeholder(in: context)
    }

    func timeline(for configuration: TVWidgetIntent, in context: Context) async -> Timeline<RetroTVEntry> {
        let builder = WidgetTimelineBuilder(context: context, appearance: configuration.appearance)
        WidgetDiagnostics.recordBuild(.init(builtAt: .now, family: builder.size.rawValue, stateUpdatedAt: builder.state?.updatedAt,
                                            ping: builder.state?.diagnosticPing), in: builder.store)
        let entries = builder.entries(from: .now, limit: 40)
        let next = builder.nextReload(after: entries.last?.date ?? .now)
        return Timeline(entries: entries.isEmpty ? [placeholder(in: context)] : entries, policy: .after(next))
    }

    static func size(for family: WidgetFamily) -> TVWidgetSize {
        family == .systemLarge ? .large : .small
    }
}

/// Turns the app's `WidgetState` into timeline entries: one per lyric line and
/// photo change. WidgetKit decides when entries actually render, so lyrics are
/// best-effort and the TV never claims to be live.
struct WidgetTimelineBuilder {
    let size: TVWidgetSize
    let mode: WidgetMode
    let state: WidgetState?
    let store: SharedWidgetStore
    let maxPixel: Int

    static let photoInterval: TimeInterval = 15 * 60

    init(context: TimelineProviderContext, appearance: TVWidgetAppearance) {
        size = RetroTVProvider.size(for: context.family)
        store = SharedWidgetStore.live()
        state = store.loadWidgetState()
        switch appearance {
        case .app: mode = state?.mode ?? .floating
        case .floating: mode = .floating
        case .classic: mode = .classic
        }
        maxPixel = max(Int(max(context.displaySize.width, context.displaySize.height) * 3), 600)
    }

    func entries(from start: Date, limit: Int) -> [RetroTVEntry] {
        let config = mode == .floating ? store.config(for: size) : nil
        let wallpaper = config != nil ? store.background(for: size, maxPixelSize: maxPixel) : nil
        let classic = state?.classicBackground ?? ClassicBackground()
        let classicPhoto = mode == .classic && classic.kind == .photo ? store.mediaImage(classic.photoFileName, maxPixelSize: maxPixel) : nil

        guard let state else {
            return [RetroTVEntry(date: start, size: size, mode: mode, config: config, wallpaper: wallpaper,
                                 classic: classic, classicPhoto: classicPhoto, artwork: nil)]
        }

        let body = store.snapshot(.body, size: size, maxPixelSize: maxPixel)
        let decor = store.snapshot(.decor, size: size, maxPixelSize: maxPixel)
        let album = store.mediaImage(state.screen.artworkFileName, maxPixelSize: 300)
        let photos = Array(screenImageNames(state).prefix(6))
        let photoImages = photos.map { store.mediaImage($0, maxPixelSize: 800) }

        var result: [RetroTVEntry] = []
        for date in entryDates(state: state, from: start, limit: limit) {
            var art = WidgetTVArtwork(device: state.device ?? .studio, body: body, decor: decor, screen: screenState(state, at: date),
                                      screenBackground: state.screenBackground, screenColor: state.appearanceScreenColor,
                                      lyricsStyle: state.lyricsStyle, screenImage: nil, albumArt: album,
                                      unreadNotes: state.unreadNotes, unopenedGifts: state.unopenedGifts,
                                      ping: state.diagnosticPing.flatMap { date.timeIntervalSince($0) < 300 ? $0 : nil })
            if !photoImages.isEmpty {
                let slot = Int(date.timeIntervalSince1970 / Self.photoInterval)
                art.screenImage = photoImages[slot % photoImages.count]
            }
            result.append(RetroTVEntry(date: date, size: size, mode: mode, config: config, wallpaper: wallpaper,
                                       classic: classic, classicPhoto: classicPhoto, artwork: art))
        }
        return result
    }

    func nextReload(after last: Date) -> Date {
        // Ask again after the last scheduled change, but at least hourly.
        min(max(last.addingTimeInterval(60), Date.now.addingTimeInterval(5 * 60)), Date.now.addingTimeInterval(60 * 60))
    }

    private func screenImageNames(_ state: WidgetState) -> [String] {
        switch state.screenBackground.kind {
        case .photos: return state.screenBackground.photos.compactMap { $0.renderedFileName }
        case .video: return [state.screenBackground.video?.renderedFileName].compactMap { $0 }
        case .plain, .pattern: return []
        }
    }

    private func entryDates(state: WidgetState, from start: Date, limit: Int) -> [Date] {
        var dates: Set<Date> = [start]
        if state.screen.displayMode == .lyrics {
            for line in state.lyricSchedule where line.date > start { dates.insert(line.date) }
        }
        if let end = state.playbackEndsAt, end > start { dates.insert(end) }
        if screenImageNames(state).count > 1 {
            var t = (start.timeIntervalSince1970 / Self.photoInterval).rounded(.up) * Self.photoInterval
            for _ in 0..<8 {
                dates.insert(Date(timeIntervalSince1970: t))
                t += Self.photoInterval
            }
        }
        return Array(dates.sorted().prefix(limit))
    }

    /// The screen at `date`: the scheduled lyric line, or idle once the song should have ended.
    func screenState(_ state: WidgetState, at date: Date) -> ScreenState {
        var screen = state.screen
        guard screen.kind == .song || screen.kind == .together else { return screen }
        if let end = state.playbackEndsAt, date >= end {
            var idle = ScreenState.noSignal
            idle.subtitle = "Open the app to tune in"
            idle.isSimulated = screen.isSimulated
            return idle
        }
        if screen.displayMode == .lyrics, let current = state.lyricSchedule.last(where: { $0.date <= date }) {
            screen.lyricLine = current.line
            screen.nextLyricLine = current.next
        }
        return screen
    }
}

// MARK: - View

struct RetroTVWidgetView: View {
    let entry: RetroTVEntry
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Group {
            switch entry.mode {
            case .floating:
                if let config = entry.config {
                    WidgetFaceView(config: config, artwork: entry.artwork)
                } else {
                    WidgetFaceView(size: entry.size, artwork: entry.artwork)
                }
            case .classic:
                WidgetFaceView(size: entry.size, tvScale: entry.size == .small ? 0.84 : 0.9, artwork: entry.artwork)
            }
        }
        .containerBackground(for: .widget) {
            // Removed by iOS in tinted / clear / StandBy styles: the TV then
            // floats on the real wallpaper, recoloured by the system.
            if renderingMode == .fullColor {
                switch entry.mode {
                case .floating: WidgetWallpaperView(image: entry.wallpaper)
                case .classic: ClassicBackgroundView(background: entry.classic, photo: entry.classicPhoto)
                }
            } else {
                Color.clear
            }
        }
        .widgetURL(DeepLink.television.url)
    }
}

#Preview(as: .systemSmall) {
    RetroTVWidget()
} timeline: {
    RetroTVEntry(date: .now, size: .small, mode: .classic, config: nil, wallpaper: nil,
                 classic: ClassicBackground(), classicPhoto: nil, artwork: WidgetTVArtwork())
}
