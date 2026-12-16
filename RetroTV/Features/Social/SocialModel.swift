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
    /// Refresh every 5 s instead of 20 s (while listening along).
    @ObservationIgnored var fastPolling = false
    @ObservationIgnored private var lastPublished: (trackID: String?, playing: Bool, at: Date)?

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
        connections = []; friendListening = [:]; notes = []; gifts = []; inventory = []; blocked = []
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
                let seconds: UInt64 = (self?.fastPolling ?? false) ? 5 : 20
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                await self?.refreshAll()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Listening

    /// Publishes when the song or play state changes, or once a minute while playing.
    func publish(_ snapshot: PlaybackSnapshot?) async {
        guard me != nil else { return }
        guard shareListening else {
            if lastPublished != nil {
                try? await backend.publishListening(nil)
                lastPublished = nil
            }
            return
        }
        let id = snapshot?.track?.id
        let playing = snapshot?.isPlaying ?? false
        if let last = lastPublished, last.trackID == id, last.playing == playing, Date.now.timeIntervalSince(last.at) < 60 { return }
        do {
            try await backend.publishListening(snapshot)
            lastPublished = (id, playing, .now)
        } catch {
            isOffline = true
        }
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
        let newGifts = unopenedGifts.filter { !seen.contains($0.id) }
        guard !newNotes.isEmpty || !newGifts.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            let content = UNMutableNotificationContent()
            if let note = newNotes.first {
                content.title = "A note from \(note.sender.displayName)"
                content.body = "It's waiting in your TV drawer."
            } else if let gift = newGifts.first {
                content.title = "\(gift.sender.displayName) sent you a gift"
                content.body = "Open the drawer to unwrap it."
            }
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        for id in newNotes.map(\.id) + newGifts.map(\.id) { seen.insert(id) }
        defaults.set(Array(seen.suffix(500)), forKey: Keys.seen)
    }
}
