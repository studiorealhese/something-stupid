import Foundation
import Observation

/// Everything the user chose to personalise: TV colours and stickers, the
/// screen background, lyric style, what the screen shows and widget looks.
/// Saved on the device; switching widget modes never touches the TV itself.
@MainActor
@Observable
final class CustomizationModel {
    struct Document: Codable {
        var appearance = TVAppearance()
        var screenBackground = ScreenBackground()
        var lyricsStyle = LyricsStyle()
        var displayMode: ScreenDisplayMode = .song
        var widgetMode: WidgetMode = .floating
        var classicBackground = ClassicBackground()
        /// "me" or a friend's user ID.
        var channelID: String = CustomizationModel.myChannel

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            appearance = (try? c.decode(TVAppearance.self, forKey: .appearance)) ?? TVAppearance()
            screenBackground = (try? c.decode(ScreenBackground.self, forKey: .screenBackground))?.sanitized() ?? ScreenBackground()
            lyricsStyle = (try? c.decode(LyricsStyle.self, forKey: .lyricsStyle)) ?? LyricsStyle()
            displayMode = (try? c.decode(ScreenDisplayMode.self, forKey: .displayMode)) ?? .song
            widgetMode = (try? c.decode(WidgetMode.self, forKey: .widgetMode)) ?? .floating
            classicBackground = (try? c.decode(ClassicBackground.self, forKey: .classicBackground)) ?? ClassicBackground()
            channelID = (try? c.decode(String.self, forKey: .channelID)) ?? CustomizationModel.myChannel
        }
    }

    nonisolated static let myChannel = "me"

    var appearance: TVAppearance { didSet { changed(snapshot: true) } }
    var screenBackground: ScreenBackground { didSet { changed(snapshot: false) } }
    var lyricsStyle: LyricsStyle { didSet { changed(snapshot: false) } }
    var displayMode: ScreenDisplayMode { didSet { changed(snapshot: false) } }
    var widgetMode: WidgetMode { didSet { changed(snapshot: false) } }
    var classicBackground: ClassicBackground { didSet { changed(snapshot: false) } }
    var channelID: String { didSet { changed(snapshot: false) } }

    /// `true` when the TV body / stickers changed and the widget snapshots must be re-rendered.
    @ObservationIgnored var onChange: ((_ needsSnapshot: Bool) -> Void)?
    @ObservationIgnored private let store: JSONFileStore
    @ObservationIgnored private var isLoading = true

    init(store: JSONFileStore = .live) {
        self.store = store
        let doc = store.load(Document.self, key: "customization") ?? Document()
        appearance = doc.appearance
        screenBackground = doc.screenBackground
        lyricsStyle = doc.lyricsStyle
        displayMode = doc.displayMode
        widgetMode = doc.widgetMode
        classicBackground = doc.classicBackground
        channelID = doc.channelID
        isLoading = false
    }

    private func changed(snapshot: Bool) {
        guard !isLoading else { return }
        var doc = Document()
        doc.appearance = appearance
        doc.screenBackground = screenBackground
        doc.lyricsStyle = lyricsStyle
        doc.displayMode = displayMode
        doc.widgetMode = widgetMode
        doc.classicBackground = classicBackground
        doc.channelID = channelID
        store.save(doc, key: "customization")
        onChange?(snapshot)
    }

    // MARK: Decorations

    func addSticker(_ item: InventoryItem) -> TVDecoration {
        let top = (appearance.decorations.map(\.zIndex).max() ?? 0) + 1
        let decoration = TVDecoration(kind: .sticker, assetName: item.definition?.assetName ?? "",
                                      center: CGPoint(x: 400 + Double.random(in: -60...60), y: 180 + Double.random(in: -30...30)),
                                      size: CGSize(width: 110, height: 110), rotationDegrees: Double.random(in: -12...12),
                                      scale: 1, zIndex: top, itemID: item.id, customImageFileName: item.customImageFileName)
        appearance.decorations.append(decoration)
        return decoration
    }

    func update(_ decoration: TVDecoration) {
        guard let index = appearance.decorations.firstIndex(where: { $0.id == decoration.id }) else { return }
        appearance.decorations[index] = decoration.sanitized()
    }

    func remove(_ decorationID: UUID) {
        appearance.decorations.removeAll { $0.id == decorationID }
    }

    func bringToFront(_ decorationID: UUID) {
        guard let index = appearance.decorations.firstIndex(where: { $0.id == decorationID }) else { return }
        appearance.decorations[index].zIndex = (appearance.decorations.map(\.zIndex).max() ?? 0) + 1
    }

    func sendToBack(_ decorationID: UUID) {
        guard let index = appearance.decorations.firstIndex(where: { $0.id == decorationID }) else { return }
        appearance.decorations[index].zIndex = (appearance.decorations.map(\.zIndex).min() ?? 0) - 1
    }

    /// Removes placements whose sticker the user no longer owns.
    func pruneDecorations(owned: Set<String>) {
        let kept = appearance.decorations.filter { $0.itemID == nil || owned.contains($0.itemID!) }
        if kept.count != appearance.decorations.count { appearance.decorations = kept }
    }

    /// All media file names still in use (everything else may be deleted).
    var referencedMedia: Set<String> {
        var names = Set<String>()
        for item in screenBackground.photos + [screenBackground.video].compactMap({ $0 }) {
            names.insert(item.fileName)
            if let p = item.posterFileName { names.insert(p) }
            if let r = item.renderedFileName { names.insert(r) }
        }
        if let photo = classicBackground.photoFileName { names.insert(photo) }
        for d in appearance.decorations { if let f = d.customImageFileName { names.insert(f) } }
        return names
    }
}
