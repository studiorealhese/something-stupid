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
        /// The redesign's device (nil: saved before it existed, migrate).
        var skin: DeviceSkinID?
        /// The last square and the last wide device chosen: square widgets
        /// (small, large) show the square one, wide widgets the wide one.
        var squareSkin: DeviceSkinID?
        var wideSkin: DeviceSkinID?
        /// One look per device, keyed by `DeviceSkinID.rawValue`.
        var looks: [String: DeviceLook] = [:]
        /// Manual lyrics offset, ms (positive = later), -5000…5000.
        var lyricsOffsetMs = 0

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
            skin = try? c.decodeIfPresent(DeviceSkinID.self, forKey: .skin)
            squareSkin = try? c.decodeIfPresent(DeviceSkinID.self, forKey: .squareSkin)
            wideSkin = try? c.decodeIfPresent(DeviceSkinID.self, forKey: .wideSkin)
            looks = (try? c.decodeIfPresent([String: DeviceLook].self, forKey: .looks)) ?? [:]
            lyricsOffsetMs = LyricsOffset.clamp((try? c.decodeIfPresent(Int.self, forKey: .lyricsOffsetMs)) ?? 0)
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
    /// The device on Home and in the widget.
    var skin: DeviceSkinID {
        didSet {
            // Remember it for the widgets of its shape (no extra save: one below).
            if skin.skin.family == .square { squareSkinStorage = skin } else { wideSkinStorage = skin }
            changed(snapshot: false)
        }
    }
    /// Square widgets (small, large) show this device; wide widgets (medium,
    /// extra large) show `wideSkin`. A device only ever appears in widgets of
    /// its own shape.
    var squareSkin: DeviceSkinID { squareSkinStorage }
    var wideSkin: DeviceSkinID { wideSkinStorage }
    private var squareSkinStorage: DeviceSkinID
    private var wideSkinStorage: DeviceSkinID
    /// Per-device looks; a device without one uses its starter look.
    var looks: [String: DeviceLook] { didSet { changed(snapshot: false) } }
    /// Manual lyrics offset (positive = later), clamped to ±5 s.
    var lyricsOffsetMs: Int { didSet { changed(snapshot: false) } }

    /// Sets the offset, clamped to ±5 s and rounded to 0.1 s.
    func setLyricsOffset(_ ms: Int) {
        let value = LyricsOffset.clamp(Int((Double(ms) / Double(LyricsOffset.step)).rounded()) * LyricsOffset.step)
        if value != lyricsOffsetMs { lyricsOffsetMs = value }
    }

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
        let chosen = doc.skin ?? DeviceSkinID(migrating: doc.appearance.device)
        skin = chosen
        squareSkinStorage = doc.squareSkin ?? (chosen.skin.family == .square ? chosen : .crtSilver)
        wideSkinStorage = doc.wideSkin ?? (chosen.skin.family == .wide ? chosen : .dualRedNavy)
        looks = doc.looks
        lyricsOffsetMs = doc.lyricsOffsetMs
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
        doc.skin = skin
        doc.squareSkin = squareSkinStorage
        doc.wideSkin = wideSkinStorage
        doc.looks = looks
        doc.lyricsOffsetMs = lyricsOffsetMs
        store.save(doc, key: "customization")
        onChange?(snapshot)
    }

    // MARK: Decorations

    func addSticker(_ item: InventoryItem) -> TVDecoration {
        let top = (appearance.decorations.map(\.zIndex).max() ?? 0) + 1
        let decoration = TVDecoration(kind: .sticker, assetName: item.definition?.assetName ?? "",
                                      center: CGPoint(x: 600 + Double.random(in: -260...260), y: 260 + Double.random(in: -30...40)),
                                      size: CGSize(width: 150, height: 150), rotationDegrees: Double.random(in: -12...12),
                                      scale: 1, zIndex: top, itemID: item.id, customImageFileName: item.customImageFileName)
        appearance.decorations.append(decoration)
        return decoration
    }

    /// Places a room accessory (lamp, plant…) at its usual spot. Accessories
    /// are free and not part of the sticker inventory.
    @discardableResult
    func addAccessory(_ accessory: AccessoryDefinition) -> TVDecoration {
        if let existing = appearance.decorations.first(where: { $0.kind == .accessory && $0.assetName == accessory.assetName }) {
            return existing
        }
        let top = (appearance.decorations.map(\.zIndex).max() ?? 0) + 1
        let decoration = TVDecoration(kind: .accessory, assetName: accessory.assetName, center: accessory.defaultCenter,
                                      size: CGSize(width: accessory.defaultSize, height: accessory.defaultSize),
                                      zIndex: top)
        appearance.decorations.append(decoration)
        return decoration
    }

    func hasAccessory(_ accessory: AccessoryDefinition) -> Bool {
        appearance.decorations.contains { $0.kind == .accessory && $0.assetName == accessory.assetName }
    }

    func removeAccessory(_ accessory: AccessoryDefinition) {
        appearance.decorations.removeAll { $0.kind == .accessory && $0.assetName == accessory.assetName }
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

/// Room decor from `07_customization/accessories`. Free for everyone.
struct AccessoryDefinition: Identifiable, Hashable {
    var id: String
    var name: String
    /// Usual spot on the 1200 × 1200 canvas (on the cabinet or beside the TV).
    var defaultCenter: CGPoint
    var defaultSize: CGFloat

    var assetName: String { "accessory_\(id)" }

    static let catalog: [AccessoryDefinition] = [
        .init(id: "lava_lamp", name: "Lava lamp", defaultCenter: CGPoint(x: 150, y: 735), defaultSize: 250),
        .init(id: "plant", name: "Plant", defaultCenter: CGPoint(x: 1065, y: 740), defaultSize: 240),
        .init(id: "sleeping_cat", name: "Sleepy cat", defaultCenter: CGPoint(x: 1010, y: 800), defaultSize: 210),
        .init(id: "books", name: "Books", defaultCenter: CGPoint(x: 165, y: 810), defaultSize: 170),
        .init(id: "polaroid", name: "Polaroid", defaultCenter: CGPoint(x: 1050, y: 200), defaultSize: 200),
        .init(id: "star_figure", name: "Star friend", defaultCenter: CGPoint(x: 140, y: 230), defaultSize: 190),
        .init(id: "ribbon", name: "Ribbon", defaultCenter: CGPoint(x: 600, y: 175), defaultSize: 170),
    ]
}

// MARK: - Redesign: devices and looks

extension CustomizationModel {
    func look(for id: DeviceSkinID) -> DeviceLook {
        looks[id.rawValue] ?? DeviceLook.starter(for: id)
    }

    /// The look of the current device. Setting it saves and refreshes the widget.
    var currentLook: DeviceLook {
        get { look(for: skin) }
        set { looks[skin.rawValue] = newValue }
    }

    var currentSkin: DeviceSkin { skin.skin }

    /// Adds a sticker in a free-ish spot on the shell (not over the screen).
    @discardableResult
    func addPlacedSticker(_ stickerID: String) -> PlacedSticker? {
        var look = currentLook
        guard look.stickers.count < DeviceLook.maxStickers else { return nil }
        let spots: [(Double, Double)] = [(0.12, 0.12), (0.88, 0.14), (0.14, 0.88), (0.86, 0.86), (0.5, 0.92), (0.92, 0.5), (0.08, 0.5)]
        let spot = spots[look.stickers.count % spots.count]
        let top = (look.stickers.map(\.z).max() ?? 0) + 1
        let sticker = PlacedSticker(stickerID: stickerID, x: spot.0, y: spot.1,
                                    size: currentSkin.family == .wide ? 0.13 : 0.22, rotation: Double.random(in: -12...12), z: top)
        look.stickers.append(sticker)
        currentLook = look
        return sticker
    }

    func updatePlacedSticker(_ sticker: PlacedSticker) {
        var look = currentLook
        guard let i = look.stickers.firstIndex(where: { $0.id == sticker.id }) else { return }
        var s = sticker
        s.x = min(max(s.x, 0), 1)
        s.y = min(max(s.y, 0), 1)
        s.size = min(max(s.size, PlacedSticker.minSize), PlacedSticker.maxSize)
        look.stickers[i] = s
        currentLook = look
    }

    func removePlacedSticker(_ id: UUID) {
        var look = currentLook
        look.stickers.removeAll { $0.id == id }
        currentLook = look
    }

    /// Moves a sticker one step forward (+1) or back (-1) in the stack.
    func restackPlacedSticker(_ id: UUID, by step: Int) {
        var look = currentLook
        var ordered = look.stickers.sorted { $0.z < $1.z }
        guard let i = ordered.firstIndex(where: { $0.id == id }) else { return }
        let j = min(max(i + step, 0), ordered.count - 1)
        guard i != j else { return }
        let moved = ordered.remove(at: i)
        ordered.insert(moved, at: j)
        for k in ordered.indices { ordered[k].z = Double(k) }
        look.stickers = ordered
        currentLook = look
    }
}
