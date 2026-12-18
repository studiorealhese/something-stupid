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
    }
}

/// The user's device on the Home Screen. The device art fills the widget
/// (square devices in the small widget, wide devices in the medium one) and
/// is never stretched. The widget shows the last song the app saw; WidgetKit
/// decides when it refreshes, so it never claims to be live.
struct RetroTVWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DeepLink.widgetKind, provider: DeviceWidgetProvider()) { entry in
            DeviceWidgetView(entry: entry)
        }
        .configurationDisplayName("Something Stupid")
        .description("Your device, showing what you're listening to.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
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
        completion(context.isPreview ? .placeholder : (entries(from: .now, family: Self.blendFamily(context.family)).first ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeviceWidgetEntry>) -> Void) {
        let store = SharedWidgetStore.live()
        let state = store.loadWidgetState()
        WidgetDiagnostics.recordBuild(.init(builtAt: .now, family: context.family == .systemMedium ? "medium" : "small",
                                            stateUpdatedAt: state?.updatedAt, ping: state?.diagnosticPing), in: store)
        let list = entries(from: .now, family: Self.blendFamily(context.family), store: store, state: state)
        // Ask again after the last change we scheduled, at most hourly.
        let next = min(max((list.last?.date ?? .now).addingTimeInterval(60), Date.now.addingTimeInterval(10 * 60)),
                       Date.now.addingTimeInterval(60 * 60))
        completion(Timeline(entries: list.isEmpty ? [.placeholder] : list, policy: .after(next)))
    }

    static func blendFamily(_ family: WidgetFamily) -> BlendFamily { family == .systemMedium ? .medium : .small }

    func entries(from start: Date, family: BlendFamily = .small, store: SharedWidgetStore = .live(),
                 state: WidgetState? = nil) -> [DeviceWidgetEntry] {
        guard let state = state ?? store.loadWidgetState() else { return [.placeholder] }
        let skin = state.skin ?? state.device.map { DeviceSkinID(migrating: $0) } ?? .crtSilver
        let look = state.look ?? DeviceLook.starter(for: skin)
        let content = state.content ?? .idle
        let artwork = store.mediaImage(content.artworkFileName, maxPixelSize: 360)
        let photo = store.mediaImage(look.photoFileName, maxPixelSize: 600)
        let ping = state.diagnosticPing.flatMap { start.timeIntervalSince($0) < 300 ? $0 : nil }
        let wallpaper = store.blendImage(family)

        func entry(_ date: Date, _ content: ScreenContent) -> DeviceWidgetEntry {
            DeviceWidgetEntry(date: date, skin: skin, look: look, content: content, artwork: artwork, photo: photo, ping: ping,
                              wallpaper: wallpaper, lyricsStyle: state.lyricsStyle)
        }

        var result = [entry(start, Self.content(content, at: start, endsAt: state.playbackEndsAt))]
        // Lyrics style: one entry per scheduled line (WidgetKit swaps them; it
        // may run a little late, iOS decides).
        if look.style == .lyrics, content.kind == .song, !state.lyricSchedule.isEmpty {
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
                guard result.count < 24 else { break }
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let skin = entry.skin.skin
        Group {
            if family == .systemMedium && skin.family == .square {
                // A square device beside the song in big type.
                HStack(spacing: 12) {
                    device(skin)
                    sideText
                }
                .padding(.trailing, 14)
            } else if entry.wallpaper == nil && skin.family.fitsNatively(family) {
                // Full bleed: the shell runs to the tile's edges and the
                // tile itself is the shell colour, like a custom-made widget.
                device(skin)
                    .scaleEffect(skin.fillZoom)
            } else {
                device(skin)
                    .padding(skin.family == .wide && family == .systemSmall ? 6 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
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
                skin.bodyColor.color
            }
        }
        .widgetURL(DeepLink.television.url)
    }

    private func device(_ skin: DeviceSkin) -> some View {
        SkinDeviceView(skin: skin, stickers: entry.look.stickers) { index, size in
            DeviceScreenView(content: entry.content, look: entry.look, index: index, size: size,
                             artwork: entry.artwork, photo: entry.photo, lyricsStyle: entry.lyricsStyle)
        }
    }

    private var sideText: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch entry.content.kind {
            case .song:
                Text(entry.content.title).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(2)
                Text(entry.content.subtitle).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).opacity(0.6)
                if let name = entry.content.sharedWith {
                    Text("♪ same song · \(name)").font(.system(size: 11, weight: .bold, design: .rounded)).padding(.top, 2)
                }
            case .connect:
                Text("Connect Spotify").font(.system(size: 16, weight: .heavy, design: .rounded))
                Text("Open the app").font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.6)
            case .idle, .message:
                Text(entry.content.title).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(2)
                if !entry.content.subtitle.isEmpty {
                    Text(entry.content.subtitle).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(2).opacity(0.6)
                }
            }
        }
        .minimumScaleFactor(0.7)
        .foregroundStyle(entry.wallpaper == nil ? (entry.skin.skin.bodyColor.isDark ? Color.white : Color.black) : .white)
        .padding(entry.wallpaper == nil ? 0 : 10)
        .background {
            if entry.wallpaper != nil {
                RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.38))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

private extension DeviceFamily {
    /// Square art in the small widget, wide art in the medium one.
    func fitsNatively(_ widget: WidgetFamily) -> Bool {
        (self == .square && widget == .systemSmall) || (self == .wide && widget == .systemMedium)
    }
}
