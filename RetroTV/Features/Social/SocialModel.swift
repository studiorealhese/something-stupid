import Foundation
import Observation
import UserNotifications

/// Friends, notes, stickers and gifts as the UI sees them.
@MainActor
@Observable
final class SocialModel {
    let backend: SocialBackend
    private(set) var me: Profile?
    private(set) var isRestoring = true
    private(set) var connections: [Connection] = []
    private(set) var friendListening: [String: PlaybackSnapshot] = [:]
    private(set) var notes: [Note] = []
    private(set) var gifts: [Gift] = []
    private(set) var mixtapes: [Mixtape] = []
    private(set) var inventory: [InventoryItem] = []
    private(set) var customStickers: [InventoryItem] = []
    private(set) var blocked: [Profile] = []
    private(set) var lastRefresh: Date?
    private(set) var isOffline = false
    /// An invitation opened from a link, waiting for the user's answer.
    var pendingInviteCode: String?
    /// Consent to publish my listening to connected friends (off until the user turns it on).
    var shareListening: Bool {
        didSet { defaults.set(shareListening, forKey: Keys.share) }
    }

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileStore: JSONFileStore
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// Seconds between refreshes of friends' listening: 20 normally, faster
    /// while a Same Frequency match is being checked or listening along.
    @ObservationIgnored var pollInterval: TimeInterval = 20
    /// Longest gap between my listening reports while playing. Shorter while a
    /// friend may be on the same frequency, so they get fresh observations.
    @ObservationIgnored var publishInterval: TimeInterval = 30
    @ObservationIgnored private var lastPublished: (snapshot: PlaybackSnapshot?, at: Date)?

    private enum Keys {
        static let share = "social.shareListening"
        static let seen = "social.notifiedIDs"
    }

    init(backend: SocialBackend, defaults: UserDefaults = .standard, fileStore: JSONFileStore = .live) {
        self.backend = backend
        self.defaults = defaults
        self.fileStore = fileStore
        self.shareListening = defaults.bool(forKey: Keys.share)
        self.customStickers = fileStore.load([InventoryItem].self, key: "custom-stickers") ?? []
        self.me = backend.currentUser
    }

    var isDemoBackend: Bool { backend.kind == .localDemo }

    // MARK: Derived

    var inbox: [Note] {
        notes.filter { $0.recipient.id == me?.id }.sorted { $0.createdAt > $1.createdAt }
    }
    var unreadNotes: [Note] { inbox.filter { !$0.isRead } }
    var savedNotes: [Note] { inbox.filter(\.isSaved) }
    var sentNotes: [Note] { notes.filter { $0.sender.id == me?.id }.sorted { $0.createdAt > $1.createdAt } }
    var receivedGifts: [Gift] {
        gifts.filter { $0.recipient.id == me?.id }.sorted { $0.createdAt > $1.createdAt }
    }
    var unopenedGifts: [Gift] { receivedGifts.filter { !$0.isOpened } }
    var receivedMixtapes: [Mixtape] {
        mixtapes.filter { $0.recipient.id == me?.id }.sorted { $0.createdAt > $1.createdAt }
    }
    var unopenedMixtapes: [Mixtape] { receivedMixtapes.filter { !$0.isOpened } }
    var sentMixtapes: [Mixtape] { mixtapes.filter { $0.sender.id == me?.id }.sorted { $0.createdAt > $1.createdAt } }
    /// Gifts and mixtapes waiting in the surprise drawer.
    var unopenedSurprises: Int { unopenedGifts.count + unopenedMixtapes.count }
    var allStickers: [InventoryItem] { inventory + customStickers }

    func friend(_ id: String) -> Profile? { connections.first { $0.friend.id == id }?.friend }

    /// Free stickers the user can give (one of each kind they own).
    var giftableStickers: [StickerDefinition] {
        let owned = Set(inventory.map(\.stickerID))
        return StickerDefinition.catalog.filter { !$0.isPremium && owned.contains($0.id) }
    }

    // MARK: Session

    func restore() async {
        me = await backend.restoreSession()
        isRestoring = false
        if me != nil { await refreshAll() }
    }

    func signUp(displayName: String) async throws {
        me = try await backend.signUp(displayName: displayName)
        await refreshAll()
    }

    func rename(_ name: String) async throws {
        me = try await backend.updateDisplayName(name)
    }

    func signOut() async {
        await backend.signOut()
        resetLocal()
    }

    func deleteAccount() async throws {
        try await backend.deleteAccount()
        resetLocal()
    }

    private func resetLocal() {
        me = nil
        connections = []; friendListening = [:]; notes = []; gifts = []; mixtapes = []; inventory = []; blocked = []
        for item in customStickers { SharedWidgetStore.live().removeMedia(item.customImageFileName) }
        customStickers = []
        fileStore.remove(key: "custom-stickers")
        onChange?()
    }

    // MARK: Refresh

    func refreshAll() async {
        guard me != nil else { return }
        do {
            async let c = backend.connections()
            async let l = backend.friendsListening()
            async let n = backend.notes()
            async let g = backend.gifts()
            async let i = backend.inventory()
            let (newConnections, listening, newNotes, newGifts, newInventory) = try await (c, l, n, g, i)
            connections = newConnections
            friendListening = Dictionary(listening.map { ($0.userID, $0.snapshot) }, uniquingKeysWith: { a, _ in a })
            notes = newNotes
            gifts = newGifts
            inventory = newInventory
            // A server without the mixtapes table (older schema) must not break the rest.
            if let tapes = try? await backend.mixtapes() { mixtapes = tapes }
            isOffline = false
            lastRefresh = .now
            onChange?()
        } catch SocialError.notSignedIn {
            me = nil
        } catch {
            isOffline = true
        }
    }

    func refreshBlocked() async {
        blocked = (try? await backend.blockedUsers()) ?? blocked
    }

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let seconds = min(max(self?.pollInterval ?? 20, 4), 120)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                await self?.refreshAll()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Listening

    /// Publishes when the song or play state changes, after a seek, or every
    /// `publishInterval` while playing (so friends get fresh observations).
    func publish(_ snapshot: PlaybackSnapshot?) async {
        guard me != nil else { return }
        guard shareListening else {
            if lastPublished != nil {
                try? await backend.publishListening(nil)
                lastPublished = nil
            }
            return
        }
        let now = Date.now
        if let last = lastPublished, !Self.shouldPublish(snapshot, after: last.snapshot, publishedAt: last.at, now: now, interval: publishInterval) {
            return
        }
        do {
            try await backend.publishListening(snapshot)
            lastPublished = (snapshot, now)
        } catch {
            isOffline = true
        }
    }

    nonisolated static func shouldPublish(_ snapshot: PlaybackSnapshot?, after last: PlaybackSnapshot?, publishedAt: Date, now: Date,
                              interval: TimeInterval) -> Bool {
        if snapshot?.track?.id != last?.track?.id || (snapshot?.isPlaying ?? false) != (last?.isPlaying ?? false) { return true }
        guard let snapshot, snapshot.isPlaying, let last else { return now.timeIntervalSince(publishedAt) >= 300 }
        // A seek or a stall makes the friend's estimate wrong: report it now.
        if abs(snapshot.progress(at: now) - last.progress(at: now)) > 2_500 { return true }
        return now.timeIntervalSince(publishedAt) >= interval
    }

    // MARK: Invitations and friends

    func createInvitation() async throws -> Invitation {
        try await backend.createInvitation()
    }

    func invitation(code: String) async throws -> Invitation {
        try await backend.invitation(code: code)
    }

    func acceptInvitation(code: String) async throws -> Connection {
        let connection = try await backend.acceptInvitation(code: code)
        pendingInviteCode = nil
        await refreshAll()
        return connection
    }

    func declineInvitation(code: String) async throws {
        try await backend.declineInvitation(code: code)
        pendingInviteCode = nil
    }

    func removeConnection(_ friendID: String) async throws {
        try await backend.removeConnection(friendID: friendID)
        await refreshAll()
    }

    func block(_ userID: String) async throws {
        try await backend.block(userID: userID)
        await refreshAll()
        await refreshBlocked()
    }

    func unblock(_ userID: String) async throws {
        try await backend.unblock(userID: userID)
        await refreshBlocked()
    }

    // MARK: Notes

    func sendNote(to friendID: String, body: String, paper: NotePaper) async throws {
        let note = try await backend.sendNote(to: friendID, body: body, paper: paper)
        notes.append(note)
        onChange?()
    }

    func markRead(_ note: Note) async {
        guard !note.isRead, let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index].readAt = .now
        onChange?()
        try? await backend.markNoteRead(note.id)
    }

    func setSaved(_ note: Note, saved: Bool) async throws {
        try await backend.setNoteSaved(note.id, saved: saved)
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            notes[index].savedAt = saved ? (notes[index].savedAt ?? .now) : nil
        }
    }

    func delete(_ note: Note) async throws {
        try await backend.deleteNote(note.id)
        notes.removeAll { $0.id == note.id }
        onChange?()
    }

    // MARK: Gifts

    func sendGift(stickerID: String, to friendID: String, message: String, wrapping: GiftWrapping, idempotencyKey: String) async throws -> Gift {
        let gift = try await backend.sendGift(stickerID: stickerID, to: friendID, message: message, wrapping: wrapping, idempotencyKey: idempotencyKey)
        if !gifts.contains(where: { $0.id == gift.id }) { gifts.append(gift) }
        return gift
    }

    func open(_ gift: Gift) async throws -> InventoryItem {
        let item = try await backend.openGift(gift.id)
        if let index = gifts.firstIndex(where: { $0.id == gift.id }) { gifts[index].openedAt = gifts[index].openedAt ?? .now }
        if !inventory.contains(where: { $0.id == item.id }) { inventory.append(item) }
        onChange?()
        return item
    }

    // MARK: Mixtapes

    func sendMixtape(_ draft: MixtapeDraft, to friendID: String, idempotencyKey: String) async throws -> Mixtape {
        let tape = try await backend.sendMixtape(draft, to: friendID, idempotencyKey: idempotencyKey)
        if !mixtapes.contains(where: { $0.id == tape.id }) { mixtapes.append(tape) }
        onChange?()
        return tape
    }

    /// Fetches Drops (mixtapes/CDs) and reports failure, so "Check Drop" can
    /// tell an empty inbox from a network problem.
    func refreshDrops() async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        let tapes = try await backend.mixtapes()
        mixtapes = tapes
        isOffline = false
        onChange?()
    }

    /// Downscales and uploads a photo for a Drop; returns its storage path.
    func uploadDropPhoto(_ imageData: Data) async throws -> String {
        guard let image = MediaLibrary.decode(imageData, maxPixel: 1600),
              var jpeg = SharedWidgetStore.jpegData(image, quality: 0.8) else {
            throw SocialError.invalidMixtape("That photo couldn't be opened.")
        }
        if jpeg.count > 1_900_000, let small = MediaLibrary.decode(imageData, maxPixel: 1100),
           let smaller = SharedWidgetStore.jpegData(small, quality: 0.7) {
            jpeg = smaller
        }
        let path = try await backend.uploadDropPhoto(jpeg)
        try? Self.cachePhoto(jpeg, path: path)
        return path
    }

    /// A Drop photo: from this phone's cache, else downloaded once and kept,
    /// so saved Drops reopen offline.
    func dropPhoto(path: String) async throws -> Data {
        if let cached = try? Data(contentsOf: Self.photoCacheURL(path)) { return cached }
        let data = try await backend.dropPhoto(path: path)
        try? Self.cachePhoto(data, path: path)
        return data
    }

    private static func photoCacheURL(_ path: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DropPhotos", isDirectory: true)
        return base.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
    }

    private static func cachePhoto(_ data: Data, path: String) throws {
        let url = photoCacheURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func open(_ mixtape: Mixtape) async throws -> Mixtape {
        let opened = try await backend.openMixtape(mixtape.id)
        if let index = mixtapes.firstIndex(where: { $0.id == mixtape.id }) { mixtapes[index] = opened }
        onChange?()
        return opened
    }

    // MARK: Custom stickers (local only)

    func addCustomSticker(png: Data) throws -> InventoryItem {
        let id = UUID().uuidString
        let fileName = "sticker-\(id).png"
        try SharedWidgetStore.live().writeMedia(png, fileName: fileName)
        let item = InventoryItem(id: "custom-\(id)", stickerID: "custom", source: .custom, receivedFrom: nil,
                                 acquiredAt: .now, customImageFileName: fileName)
        customStickers.append(item)
        fileStore.save(customStickers, key: "custom-stickers")
        return item
    }

    func removeCustomSticker(_ item: InventoryItem) {
        customStickers.removeAll { $0.id == item.id }
        SharedWidgetStore.live().removeMedia(item.customImageFileName)
        fileStore.save(customStickers, key: "custom-stickers")
    }

    // MARK: Notifications

    /// Posts a local notification for notes and gifts not announced before.
    func notifyAboutNewItems() async {
        var seen = Set(defaults.stringArray(forKey: Keys.seen) ?? [])
        let newNotes = unreadNotes.filter { !seen.contains($0.id) }
        // Gifts and CDs are surprises: no notification, no badge. They are
        // marked seen silently and found by opening the drawer.
        let newGifts = unopenedGifts.filter { !seen.contains($0.id) }
        let newTapes = unopenedMixtapes.filter { !seen.contains($0.id) }
        for id in newGifts.map(\.id) + newTapes.map(\.id) { seen.insert(id) }
        guard !newNotes.isEmpty else {
            defaults.set(Array(seen.suffix(500)), forKey: Keys.seen)
            return
        }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            let content = UNMutableNotificationContent()
            if let note = newNotes.first {
                content.title = "A note from \(note.sender.displayName)"
                content.body = "It's waiting in your TV drawer."
            }
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        for id in newNotes.map(\.id) { seen.insert(id) }
        defaults.set(Array(seen.suffix(500)), forKey: Keys.seen)
    }
}
