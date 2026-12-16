import SwiftUI
import WidgetKit

@main
struct RetroTVWidgetBundle: WidgetBundle {
    var body: some Widget {
        RetroTVWidget()
    }
}

struct RetroTVWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DeepLink.widgetKind, provider: RetroTVProvider()) { entry in
            RetroTVWidgetView(entry: entry)
        }
        .configurationDisplayName("RetroTV")
        .description("A little TV that sits on your wallpaper. Set it up in the RetroTV app.")
        .supportedFamilies([.systemSmall, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct RetroTVEntry: TimelineEntry {
    let date: Date
    let size: TVWidgetSize
    let config: WidgetPlacementConfig?
    let background: CGImage?
}

struct RetroTVProvider: TimelineProvider {
    func placeholder(in context: Context) -> RetroTVEntry {
        RetroTVEntry(date: .now, size: Self.size(for: context.family), config: nil, background: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (RetroTVEntry) -> Void) {
        // The gallery shows the neutral version; Home Screen snapshots use the saved crop.
        completion(context.isPreview ? placeholder(in: context) : makeEntry(for: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RetroTVEntry>) -> Void) {
        // Static content: no periodic refresh, no animation. The app calls
        // WidgetCenter.reloadTimelines after every save.
        completion(Timeline(entries: [makeEntry(for: context)], policy: .never))
    }

    private func makeEntry(for context: Context) -> RetroTVEntry {
        let size = Self.size(for: context.family)
        let store = SharedWidgetStore.live()
        let config = store.config(for: size)
        // Never upscale; cap so decoding stays well inside the widget memory budget.
        let maxSide = Int(max(context.displaySize.width, context.displaySize.height) * 3.0)
        let background = config != nil ? store.background(for: size, maxPixelSize: max(maxSide, 600)) : nil
        return RetroTVEntry(date: .now, size: size, config: background == nil ? nil : config, background: background)
    }

    static func size(for family: WidgetFamily) -> TVWidgetSize {
        family == .systemLarge ? .large : .small
    }
}

struct RetroTVWidgetView: View {
    let entry: RetroTVEntry
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Group {
            if let config = entry.config {
                WidgetFaceView(config: config)
            } else {
                WidgetFaceView(size: entry.size)
            }
        }
        .containerBackground(for: .widget) {
            // Removed by iOS in tinted / clear / StandBy styles: the TV then
            // floats on the real wallpaper, recoloured by the system.
            WidgetWallpaperView(image: renderingMode == .fullColor ? entry.background : nil)
        }
        .widgetURL(DeepLink.television.url)
    }
}

#Preview(as: .systemSmall) {
    RetroTVWidget()
} timeline: {
    RetroTVEntry(date: .now, size: .small, config: nil, background: nil)
}

#Preview(as: .systemLarge) {
    RetroTVWidget()
} timeline: {
    RetroTVEntry(date: .now, size: .large, config: nil, background: nil)
}
