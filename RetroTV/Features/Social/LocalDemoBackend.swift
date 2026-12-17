import Foundation

/// An on-device backend with fictional friends, used when no server is
/// configured (and in tests). Nothing leaves the phone. Everything it shows is
/// marked as demo in the UI.
@MainActor
final class LocalDemoBackend: SocialBackend {
    struct State: Codable {
        var me: Profile?
        var connections: [Connection] = []
        var blocked: [Profile] = []
        var invitations: [Invitation] = []
        var notes: [Note] = []
        var deletedNoteIDs: Set<String> = []
        /// Demo replies wait until this date before they "arrive".
        var deliverAt: [String: Date] = [:]
        var inventory: [InventoryItem] = []
        var gifts: [Gift] = []
        var giftKeys: [String: String] = [:]
        var myListening: PlaybackSnapshot?
        /// Optional so files saved by older versions still load.
        var mixtapes: [Mixtape]?
        var mixtapeKeys: [String: String]?
    }

    let kind: SocialBackendKind = .localDemo
    private(set) var state: State
    private let store: JSONFileStore?
    private let now: () -> Date
    private let demoEpoch: Date

    static let jules = Profile(id: "demo-jules", displayName: "Jules", isDemo: true)
    static let alex = Profile(id: "demo-alex", displayName: "Alex", isDemo: true)

    init(store: JSONFileStore?, now: @escaping () -> Date = { .now }, demoEpoch: Date = Date(timeIntervalSince1970: 1_765_000_000)) {
        self.store = store
        self.now = now
        self.demoEpoch = demoEpoch
        self.state = store?.load(State.self, key: "demo-backend") ?? State()
    }

    var currentUser: Profile? { state.me }

    private func persist() { store?.save(state, key: "demo-backend") }

    private func requireMe() throws -> Profile {
        guard let me = state.me else { throw SocialError.notSignedIn }
        return me
    }

    // MARK: Account

    func restoreSession() async -> Profile? { state.me }

    func signUp(displayName: String) async throws -> Profile {
        guard let name = SocialRules.validateDisplayName(displayName) else { throw SocialError.server("Choose a name between 1 and 30 characters.") }
        let me = Profile(id: "local-\(UUID().uuidString)", displayName: name)
        let t = now()
        state = State()
        state.me = me
        state.connections = [Connection(friend: Self.jules, since: t), Connection(friend: Self.alex, since: t)]
        state.inventory = StickerDefinition.catalog.filter { !$0.isPremium }.map {
            InventoryItem(id: "starter-\($0.id)", stickerID: $0.id, source: .starter, receivedFrom: nil, acquiredAt: t)
        }
        let welcome = Note(id: UUID().uuidString, sender: Self.jules, recipient: me,
                           body: "Hi \(name)! This is a demo note from Jules, a pretend friend. Real friends appear here once the app is connected to its server.",
                           paper: .lined, createdAt: t, readAt: nil, savedAt: nil)
        state.notes = [welcome]
        state.gifts = [Gift(id: UUID().uuidString, sender: Self.alex, recipient: me, stickerID: "star",
                            message: "A demo gift from Alex.", wrapping: .box, createdAt: t, openedAt: nil)]
        state.mixtapes = [Self.demoDrop(to: me, at: t), Self.demoMixtape(to: me, at: t), Self.demoCD(to: me, at: t)]
        persist()
        return me
    }

    func updateDisplayName(_ name: String) async throws -> Profile {
        var me = try requireMe()
        guard let valid = SocialRules.validateDisplayName(name) else { throw SocialError.server("Choose a name between 1 and 30 characters.") }
        me.displayName = valid
        state.me = me
        persist()
        return me
    }

    func signOut() async {
        state = State()
        store?.remove(key: "demo-backend")
    }

    func deleteAccount() async throws {
        await signOut()
    }

    // MARK: Invitations and connections

    func createInvitation() async throws -> Invitation {
        let me = try requireMe()
        let t = now()
        let invite = Invitation(id: UUID().uuidString, code: InviteLink.makeCode(), inviter: me, createdAt: t,
                                expiresAt: t.addingTimeInterval(7 * 86_400), status: .pending)
        state.invitations.append(invite)
        persist()
        return invite
    }

    func invitation(code: String) async throws -> Invitation {
        let me = try requireMe()
        if let own = state.invitations.first(where: { $0.code == code }) {
            if own.inviter.id == me.id { throw SocialError.ownInvitation }
            return own
        }
        // Any other well-formed code stands for a pretend friend in demo mode.
        let friend = Profile(id: "demo-\(code)", displayName: "Friend \(code.prefix(4))", isDemo: true)
        let t = now()
        return Invitation(id: "demo-\(code)", code: code, inviter: friend, createdAt: t, expiresAt: t.addingTimeInterval(86_400), status: .pending)
    }

    func acceptInvitation(code: String) async throws -> Connection {
        let invite = try await invitation(code: code)
        guard !state.connections.contains(where: { $0.friend.id == invite.inviter.id }) else { throw SocialError.alreadyConnected }
        guard !state.blocked.contains(where: { $0.id == invite.inviter.id }) else { throw SocialError.blocked }
        let connection = Connection(friend: invite.inviter, since: now())
        state.connections.append(connection)
        persist()
        return connection
    }

    func declineInvitation(code: String) async throws {
        _ = try requireMe()
    }

    func connections() async throws -> [Connection] {
        _ = try requireMe()
        return state.connections
    }

    func removeConnection(friendID: String) async throws {
        state.connections.removeAll { $0.friend.id == friendID }
        persist()
    }

    func block(userID: String) async throws {
        if let friend = state.connections.first(where: { $0.friend.id == userID })?.friend,
           !state.blocked.contains(friend) {
            state.blocked.append(friend)
        }
        state.connections.removeAll { $0.friend.id == userID }
        state.notes.removeAll { $0.sender.id == userID }
        state.gifts.removeAll { $0.sender.id == userID && !$0.isOpened }
        state.mixtapes?.removeAll { $0.sender.id == userID && !$0.isOpened }
        persist()
    }

    func unblock(userID: String) async throws {
        state.blocked.removeAll { $0.id == userID }
        persist()
    }

    func blockedUsers() async throws -> [Profile] { state.blocked }

    // MARK: Listening

    func publishListening(_ snapshot: PlaybackSnapshot?) async throws {
        state.myListening = snapshot
    }

    func friendsListening() async throws -> [FriendListening] {
        // Jules listens to the demo radio 30 s behind you (same song, not in
        // sync); Alex is 1.5 s behind, so Same Frequency can be tried in demo.
        var result: [FriendListening] = []
        if state.connections.contains(where: { $0.friend.id == Self.jules.id }) {
            result.append(FriendListening(userID: Self.jules.id, snapshot: MusicModel.demoSnapshot(at: now(), epoch: demoEpoch, offsetSeconds: -30)))
        }
        if state.connections.contains(where: { $0.friend.id == Self.alex.id }) {
            result.append(FriendListening(userID: Self.alex.id, snapshot: MusicModel.demoSnapshot(at: now(), epoch: demoEpoch, offsetSeconds: -1.5)))
        }
        return result
    }

    // MARK: Notes

    func sendNote(to recipientID: String, body: String, paper: NotePaper) async throws -> Note {
        let me = try requireMe()
        let text = try SocialRules.validateNote(body)
        guard let friend = state.connections.first(where: { $0.friend.id == recipientID })?.friend else { throw SocialError.notConnected }
        let t = now()
        let note = Note(id: UUID().uuidString, sender: me, recipient: friend, body: text, paper: paper, createdAt: t)
        state.notes.append(note)
        // A pretend reply arrives a few seconds later so receiving can be tried.
        let reply = Note(id: UUID().uuidString, sender: friend, recipient: me,
                         body: "(Demo reply) Got your note, thank you! \u{1F4FA}", paper: .plain,
                         createdAt: t.addingTimeInterval(5))
        state.notes.append(reply)
        state.deliverAt[reply.id] = t.addingTimeInterval(5)
        persist()
        return note
    }

    func notes() async throws -> [Note] {
        _ = try requireMe()
        let t = now()
        return state.notes.filter { note in
            !state.deletedNoteIDs.contains(note.id) && (state.deliverAt[note.id].map { $0 <= t } ?? true)
        }
    }

    func markNoteRead(_ id: String) async throws {
        try updateNote(id) { if $0.readAt == nil { $0.readAt = self.now() } }
    }

    func setNoteSaved(_ id: String, saved: Bool) async throws {
        try updateNote(id) { $0.savedAt = saved ? ($0.savedAt ?? self.now()) : nil }
    }

    func deleteNote(_ id: String) async throws {
        state.deletedNoteIDs.insert(id)
        persist()
    }

    private func updateNote(_ id: String, _ change: (inout Note) -> Void) throws {
        let me = try requireMe()
        guard let index = state.notes.firstIndex(where: { $0.id == id }) else { throw SocialError.notFound }
        guard state.notes[index].recipient.id == me.id else { throw SocialError.notFound }
        change(&state.notes[index])
        persist()
    }

    // MARK: Stickers and gifts

    func inventory() async throws -> [InventoryItem] {
        _ = try requireMe()
        return state.inventory
    }

    func sendGift(stickerID: String, to recipientID: String, message: String, wrapping: GiftWrapping, idempotencyKey: String) async throws -> Gift {
        let me = try requireMe()
        if let existing = state.giftKeys[idempotencyKey], let gift = state.gifts.first(where: { $0.id == existing }) {
            return gift
        }
        guard let sticker = StickerDefinition.find(stickerID), !sticker.isPremium,
              state.inventory.contains(where: { $0.stickerID == stickerID }) else { throw SocialError.stickerUnavailable }
        guard let friend = state.connections.first(where: { $0.friend.id == recipientID })?.friend else { throw SocialError.notConnected }
        let gift = Gift(id: UUID().uuidString, sender: me, recipient: friend, stickerID: stickerID,
                        message: SocialRules.validateGiftMessage(message), wrapping: wrapping, createdAt: now(), openedAt: nil)
        state.gifts.append(gift)
        state.giftKeys[idempotencyKey] = gift.id
        persist()
        return gift
    }

    func gifts() async throws -> [Gift] {
        _ = try requireMe()
        return state.gifts
    }

    func openGift(_ id: String) async throws -> InventoryItem {
        let me = try requireMe()
        guard let index = state.gifts.firstIndex(where: { $0.id == id && $0.recipient.id == me.id }) else { throw SocialError.notFound }
        let itemID = "gift-\(id)"
        if let existing = state.inventory.first(where: { $0.id == itemID }) { return existing }
        state.gifts[index].openedAt = now()
        let gift = state.gifts[index]
        let item = InventoryItem(id: itemID, stickerID: gift.stickerID, source: .gift, receivedFrom: gift.sender, acquiredAt: now())
        state.inventory.append(item)
        persist()
        return item
    }

    // MARK: Mixtapes

    /// A demo Memory CD from Alex, sealed in the drawer.
    static func demoCD(to me: Profile, at date: Date) -> Mixtape {
        var design = MixtapeDesign()
        design.format = .cd
        design.cdKind = .memory
        design.finish = .holographic
        design.shellColor = TVColor(hex: 0xF6C9D4)
        design.labelColor = TVColor(hex: 0x111111)
        design.stickerIDs = ["star"]
        design.letter = "I burned you a CD like it's 2003. Put it in your TV. (This is a demo CD; real ones come from your friends.)"
        design.memories = [CDMemory(id: "demo-memory-1", text: "the night we got lost and found the best noodles"),
                           CDMemory(id: "demo-memory-2", text: "you singing in the car with all the windows down"),
                           CDMemory(id: "demo-memory-3", text: "more of those, please")]
        return Mixtape(id: "demo-cd-\(UUID().uuidString)", sender: alex, recipient: me, title: "us, so far",
                       dedication: "", design: design, tracks: Array(DemoCatalog.tracks.prefix(2)).map { MixtapeTrack($0) },
                       createdAt: date.addingTimeInterval(-60), openedAt: nil)
    }

    /// A demo Drop from Jules: a message, a song and two stickers to keep.
    static func demoDrop(to me: Profile, at date: Date) -> Mixtape {
        var draft = MixtapeDraft()
        draft.title = "A Drop from Jules"
        draft.design.dropVersion = 1
        draft.design.letter = "found this and thought of you. (A demo Drop; real ones come from your friends.)"
        draft.design.giftStickers = ["frog_heart", "chrome_star"].filter { StickerCatalog.all.contains($0) }
        draft.design.dropPalette = .bubblegum
        draft.design.dropFont = .handwritten
        draft.tracks = [MixtapeTrack(DemoCatalog.tracks[0])]
        let clean = (try? MixtapeRules.validate(draft)) ?? draft
        return Mixtape(id: "demo-drop-\(UUID().uuidString)", sender: jules, recipient: me, title: clean.title,
                       dedication: "", design: clean.design, tracks: clean.tracks,
                       createdAt: date.addingTimeInterval(-120), openedAt: nil)
    }

    static func demoMixtape(to me: Profile, at date: Date) -> Mixtape {
        var design = MixtapeDesign()
        design.shellColor = TVColor(hex: 0xDDDDDD)
        design.stickerIDs = ["heart", "star"]
        return Mixtape(id: "demo-mixtape-\(UUID().uuidString)", sender: jules, recipient: me, title: "Songs for slow mornings",
                       dedication: "A demo mixtape from Jules. Real mixtapes hold real Spotify songs, and you can open them as a playlist in Spotify.",
                       design: design, tracks: DemoCatalog.tracks.map { MixtapeTrack($0) }, createdAt: date, openedAt: nil)
    }

    func sendMixtape(_ draft: MixtapeDraft, to recipientID: String, idempotencyKey: String) async throws -> Mixtape {
        let me = try requireMe()
        if let existing = state.mixtapeKeys?[idempotencyKey], let tape = state.mixtapes?.first(where: { $0.id == existing }) {
            return tape
        }
        let clean = try MixtapeRules.validate(draft)
        guard let friend = state.connections.first(where: { $0.friend.id == recipientID })?.friend else { throw SocialError.notConnected }
        let tape = Mixtape(id: UUID().uuidString, sender: me, recipient: friend, title: clean.title, dedication: clean.dedication,
                           design: clean.design, tracks: clean.tracks, createdAt: now(), openedAt: nil)
        state.mixtapes = (state.mixtapes ?? []) + [tape]
        var keys = state.mixtapeKeys ?? [:]
        keys[idempotencyKey] = tape.id
        state.mixtapeKeys = keys
        persist()
        return tape
    }

    func mixtapes() async throws -> [Mixtape] {
        let me = try requireMe()
        if state.mixtapes == nil {
            // Accounts made before mixtapes existed get the demo one too.
            state.mixtapes = [Self.demoDrop(to: me, at: now()), Self.demoMixtape(to: me, at: now()), Self.demoCD(to: me, at: now())]
            persist()
        }
        return state.mixtapes ?? []
    }

    func openMixtape(_ id: String) async throws -> Mixtape {
        let me = try requireMe()
        guard var list = state.mixtapes, let index = list.firstIndex(where: { $0.id == id && $0.recipient.id == me.id }) else {
            throw SocialError.notFound
        }
        if list[index].openedAt == nil { list[index].openedAt = now() }
        state.mixtapes = list
        persist()
        return list[index]
    }

    // MARK: Drop photos (kept on this phone in demo mode)

    private static var photoDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("demo-drop-photos", isDirectory: true)
    }

    func uploadDropPhoto(_ jpeg: Data) async throws -> String {
        let me = try requireMe()
        let name = "\(UUID().uuidString.lowercased()).jpg"
        let dir = Self.photoDirectory.appendingPathComponent(me.id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try jpeg.write(to: dir.appendingPathComponent(name))
        return "\(me.id)/\(name)"
    }

    func dropPhoto(path: String) async throws -> Data {
        _ = try requireMe()
        guard !path.contains(".."), let data = try? Data(contentsOf: Self.photoDirectory.appendingPathComponent(path)) else {
            throw SocialError.notFound
        }
        return data
    }
}
