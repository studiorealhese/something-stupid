import SwiftUI
import WidgetKit

@main
struct RetroTVWidgetBundle: WidgetBundle {
    init() {
        // Widgets get ~30 MB of memory; full-size device art (1024 px) can
        // exceed it and iOS then shows a blank grey tile. 720 px is sharper
        // than a widget tile needs and about half the memory per image.
        ArtImage.maxPixels = 720
    }

    var body: some Widget {
        RetroTVWidget()
        RetroTVLockWidget()
    }
}

/// The user's device on the Home Screen. The device art fills the widget
/// (square devices in small and large, wide devices in medium and extra large) and
/// is never stretched. The widget shows the last song the app saw; WidgetKit
/// decides when it refreshes, so it never claims to be live.
struct RetroTVWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DeepLink.widgetKind, provider: DeviceWidgetProvider()) { entry in
            DeviceWidgetView(entry: entry)
        }
        .configurationDisplayName("Something Stupid")
        .description("Your device, showing what you're listening to.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

/// Lock Screen: the lyric line playing now (or the song), in iOS's one-tint
/// Lock Screen style. Same data as the Home Screen widget, no pictures.
struct RetroTVLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DeepLink.lockWidgetKind, provider: DeviceWidgetProvider()) { entry in
            LockWidgetView(entry: entry)
        }
        .configurationDisplayName("Something Stupid · Lock Screen")
        .description("The lyric line or song playing now.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockWidgetView: View {
    let entry: DeviceWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        LockScreenWidgetView(kind: kind, content: entry.content)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(DeepLink.television.url)
    }

    private var kind: LockScreenWidgetView.Kind {
        switch family {
        case .accessoryCircular: return .circular
        case .accessoryInline: return .inline
        default: return .rectangular
        }
    }
}

// MARK: - Timeline

struct DeviceWidgetEntry: TimelineEntry {
    let date: Date
    let skin: DeviceSkinID
    let look: DeviceLook
    let content: ScreenContent
    let artwork: CGImage?
    let photo: CGImage?
    let ping: Date?
    /// The wallpaper piece behind this widget (seamless mode), if set up.
    var wallpaper: CGImage? = nil
    /// The original lyric styles chosen in the app.
    var lyricsStyle: LyricsStyle? = nil

    static let placeholder = DeviceWidgetEntry(date: .now, skin: .crtSilver, look: DeviceLook.starter(for: .crtSilver),
                                               content: ScreenContent(kind: .song, title: "Something Stupid", subtitle: "your music here"),
                                               artwork: nil, photo: nil, ping: nil)
}

struct DeviceWidgetProvider: TimelineProvider {
    /// A song reading older than this is shown as "last played", not as now.
    static let staleAfter: TimeInterval = 20 * 60

    func placeholder(in context: Context) -> DeviceWidgetEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (DeviceWidgetEntry) -> Void) {
        completion(context.isPreview ? .placeholder : (entries(from: .now, family: context.family).first ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeviceWidgetEntry>) -> Void) {
        let store = SharedWidgetStore.live()
        let state = store.loadWidgetState()
        WidgetDiagnostics.recordBuild(.init(builtAt: .now, family: Self.name(context.family),
                                            stateUpdatedAt: state?.updatedAt, ping: state?.diagnosticPing), in: store)
        let list = entries(from: .now, family: context.family, store: store, state: state)
        // Ask again after the last change we scheduled, at most hourly.
        var next = min(max((list.last?.date ?? .now).addingTimeInterval(60), Date.now.addingTimeInterval(10 * 60)),
                       Date.now.addingTimeInterval(60 * 60))
        // A long song has more lines than one timeline holds: come back for
        // the rest as soon as these run out, instead of freezing on a line.
        if let more = Self.nextLyricBatch(after: list, schedule: state?.lyricSchedule ?? []) { next = min(next, more) }
        completion(Timeline(entries: list.isEmpty ? [.placeholder] : list, policy: .after(next)))
    }

    /// Entries per timeline (each is rendered ahead, so memory limits it).
    static let maxLyricEntries = 24

    /// When the first scheduled line that didn't fit this timeline is due.
    static func nextLyricBatch(after list: [DeviceWidgetEntry], schedule: [WidgetLyricEntry]) -> Date? {
        let shown = Set(list.map(\.date))
        guard let lastShown = schedule.last(where: { shown.contains($0.date) })?.date else { return nil }
        return schedule.first { $0.date > lastShown }?.date
    }

    static func size(_ family: WidgetFamily) -> WidgetSize {
        switch family {
        case .systemMedium: return .medium
        case .systemLarge: return .large
        case .systemExtraLarge: return .extraLarge
        default: return .small
        }
    }

    /// A device only shows in widgets of its own shape: the last square device
    /// in small and large, the last wide one in medium and extra large.
    static func device(for size: WidgetSize, state: WidgetState, chosen: DeviceSkinID) -> (DeviceSkinID, DeviceLook) {
        let wantsWide = size.isWide
        let picked = wantsWide ? state.wideSkin : state.squareSkin
        let fallback: DeviceSkinID = (chosen.skin.family == .wide) == wantsWide ? chosen : (wantsWide ? .dualRedNavy : .crtSilver)
        let skin = picked ?? fallback
        let look = (wantsWide ? state.wideLook : state.squareLook)
            ?? (skin == chosen ? state.look : nil)
            ?? DeviceLook.starter(for: skin)
        return (skin, look)
    }

    static func isLockScreen(_ family: WidgetFamily) -> Bool {
        family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    }

    static func name(_ family: WidgetFamily) -> String {
        switch family {
        case .accessoryCircular: return "lock-circular"
        case .accessoryRectangular: return "lock-rectangular"
        case .accessoryInline: return "lock-inline"
        default: return size(family).rawValue
        }
    }

    func entries(from start: Date, family: WidgetFamily = .systemSmall, store: SharedWidgetStore = .live(),
                 state: WidgetState? = nil) -> [DeviceWidgetEntry] {
        guard let state = state ?? store.loadWidgetState() else { return [.placeholder] }
        let chosen = state.skin ?? state.device.map { DeviceSkinID(migrating: $0) } ?? .crtSilver
        let (skin, look) = Self.device(for: Self.size(family), state: state, chosen: chosen)
        let content = state.content ?? .idle
        // Lock Screen widgets are text only: load no pictures (less memory).
        let lock = Self.isLockScreen(family)
        let artwork = lock ? nil : store.mediaImage(content.artworkFileName, maxPixelSize: 360)
        let photo = lock ? nil : store.mediaImage(look.photoFileName, maxPixelSize: 600)
        let ping = state.diagnosticPing.flatMap { start.timeIntervalSince($0) < 300 ? $0 : nil }
        let wallpaper = lock ? nil : Self.size(family).blend.flatMap { store.blendImage($0) }

        func entry(_ date: Date, _ content: ScreenContent) -> DeviceWidgetEntry {
            DeviceWidgetEntry(date: date, skin: skin, look: look, content: content, artwork: artwork, photo: photo, ping: ping,
                              wallpaper: wallpaper, lyricsStyle: state.lyricsStyle)
        }

        var result = [entry(start, Self.content(content, at: start, endsAt: state.playbackEndsAt))]
        // Lyrics style: one entry per scheduled line (WidgetKit swaps them; it
        // may run a little late, iOS decides).
        if look.style == .lyrics || lock, content.kind == .song, !state.lyricSchedule.isEmpty {
            func lyric(_ base: ScreenContent, at date: Date) -> ScreenContent {
                var c = base
                if let current = state.lyricSchedule.last(where: { $0.date <= date }) {
                    c.lyricLine = current.line
                    c.nextLyricLine = current.next
                    c.lineProgress = 0
                }
                return c
            }
            result[0] = entry(start, Self.content(lyric(content, at: start), at: start, endsAt: state.playbackEndsAt))
            for item in state.lyricSchedule where item.date > start {
                guard result.count < Self.maxLyricEntries else { break }
                result.append(entry(item.date, Self.content(lyric(content, at: item.date), at: item.date, endsAt: state.playbackEndsAt)))
            }
        }
        // One more entry when the song should be over, so the widget doesn't
        // keep claiming it.
        if content.kind == .song, let end = state.playbackEndsAt, end > start {
            result.append(entry(end, Self.content(content, at: end, endsAt: end)))
        }
        let staleAt = content.capturedAt.addingTimeInterval(Self.staleAfter)
        if content.kind == .song, staleAt > start, staleAt < (result.last?.date ?? start).addingTimeInterval(3600) {
            result.append(entry(staleAt, Self.content(content, at: staleAt, endsAt: state.playbackEndsAt)))
        }
        return result.sorted { $0.date < $1.date }
    }

    /// Neutral wording once a reading may be out of date.
    static func content(_ content: ScreenContent, at date: Date, endsAt: Date?) -> ScreenContent {
        guard content.kind == .song else { return content }
        let ended = endsAt.map { date >= $0 } ?? false
        let stale = date.timeIntervalSince(content.capturedAt) > staleAfter
        guard ended || stale else { return content }
        var last = content
        last.kind = .idle
        last.title = "Last played"
        last.subtitle = content.title
        last.isPlaying = false
        last.sharedWith = nil
        return last
    }
}

// MARK: - View

struct DeviceWidgetView: View {
    let entry: DeviceWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let skin = entry.skin.skin
        WidgetTileView(family: DeviceWidgetProvider.size(family), skin: skin, look: entry.look,
                       content: entry.content, artwork: entry.artwork, photo: entry.photo,
                       lyricsStyle: entry.lyricsStyle, hasWallpaper: entry.wallpaper != nil)
            .overlay(alignment: .bottomTrailing) {
                if let ping = entry.ping {
                    Text(ping, style: .time)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(3).background(.black).foregroundStyle(.white)
                }
            }
            .containerBackground(for: .widget) {
                if let wallpaper = entry.wallpaper {
                    // Seamless: the exact wallpaper behind this widget, so the device
                    // looks like it sits on the Home Screen. iOS drops it in tinted /
                    // clear styles (the device then floats on the system background).
                    Image(decorative: wallpaper, scale: 1).resizable().scaledToFill()
                } else {
                    // No white box: the tile is the device's own shell colour.
                    WidgetTileView.tileBackground(for: skin)
                }
            }
            .widgetURL(DeepLink.television.url)
    }
}

#Preview(as: .systemSmall) {
    RetroTVWidget()
} timeline: {
    DeviceWidgetEntry.placeholder
}

#Preview(as: .systemMedium) {
    RetroTVWidget()
} timeline: {
    DeviceWidgetEntry.placeholder
}

