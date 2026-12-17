import Foundation
import Observation

/// On-device bookkeeping for Drops. The Drops themselves live on the server
/// (or in the demo backend); this only remembers what this iPhone has seen.
/// • discovered: a Drop the user found with "Check Drop" (it may stay
///   unopened after "Not now"; it then shows in Saved, never deleted).
/// • gifted stickers: granted exactly once per Drop, on first open.
@MainActor
@Observable
final class DropKeeper {
    struct GiftedSticker: Codable, Hashable, Identifiable {
        var stickerID: String
        var fromName: String
        var dropID: String
        var receivedAt: Date
        var id: String { "\(dropID)-\(stickerID)" }
    }

    private(set) var discovered: Set<String>
    private(set) var giftedStickers: [GiftedSticker]
    @ObservationIgnored private var grantedDrops: Set<String>
    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let discovered = "drops.discovered"
        static let granted = "drops.grantedStickers"
        static let gifted = "drops.giftedStickers"
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        discovered = Set(defaults.stringArray(forKey: Keys.discovered) ?? [])
        grantedDrops = Set(defaults.stringArray(forKey: Keys.granted) ?? [])
        if let data = defaults.data(forKey: Keys.gifted), let list = try? JSONDecoder().decode([GiftedSticker].self, from: data) {
            giftedStickers = list
        } else {
            giftedStickers = []
        }
    }

    func discover(_ dropID: String) {
        guard discovered.insert(dropID).inserted else { return }
        defaults.set(Array(discovered), forKey: Keys.discovered)
    }

    func isDiscovered(_ dropID: String) -> Bool { discovered.contains(dropID) }

    /// Adds the Drop's stickers to my collection the first time only.
    /// Returns the stickers granted now (empty on re-open).
    @discardableResult
    func grantStickers(from drop: Mixtape) -> [String] {
        guard !drop.design.giftStickers.isEmpty, grantedDrops.insert(drop.id).inserted else { return [] }
        defaults.set(Array(grantedDrops), forKey: Keys.granted)
        let new = drop.design.giftStickers.map {
            GiftedSticker(stickerID: $0, fromName: drop.sender.displayName, dropID: drop.id, receivedAt: .now)
        }
        giftedStickers.append(contentsOf: new)
        if let data = try? JSONEncoder().encode(giftedStickers) { defaults.set(data, forKey: Keys.gifted) }
        return drop.design.giftStickers
    }

    /// Received Drops this person has found, newest first. Undiscovered,
    /// unopened Drops stay hidden: no counts, no previews.
    func saved(from social: SocialModel) -> [Mixtape] {
        social.receivedMixtapes.filter { $0.isOpened || discovered.contains($0.id) }.sorted { $0.createdAt > $1.createdAt }
    }

    /// The next Drop "Check Drop" should reveal: a new one first, then one
    /// left for later with "Not now".
    func next(from social: SocialModel) -> Mixtape? {
        let unopened = social.receivedMixtapes.filter { !$0.isOpened }.sorted { $0.createdAt < $1.createdAt }
        return unopened.first { !discovered.contains($0.id) } ?? unopened.first
    }
}
