import Foundation

struct Profile: Codable, Hashable, Identifiable {
    var id: String
    var displayName: String
    /// Demo friends are fictional and exist only in demo mode.
    var isDemo: Bool = false

    var initial: String { String(displayName.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased() }
}

struct Connection: Codable, Hashable, Identifiable {
    var friend: Profile
    var since: Date
    var id: String { friend.id }
}

struct Invitation: Codable, Hashable, Identifiable {
    enum Status: String, Codable { case pending, accepted, declined, expired }
    var id: String
    /// Short code people can type: 8 characters, no look-alikes.
    var code: String
    var inviter: Profile
    var createdAt: Date
    var expiresAt: Date
    var status: Status

    var shareURL: URL { InviteLink.url(code: code) }
}

enum InviteLink {
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func url(code: String) -> URL {
        URL(string: "retrotv://invite?code=\(code)")!
    }

    static func makeCode() -> String {
        String((0..<8).map { _ in alphabet.randomElement()! })
    }

    /// Accepts "ABCD-2345", "abcd2345", a retrotv:// link or text containing either.
    static func code(from input: String) -> String? {
        if let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme == "retrotv", url.host == "invite",
           let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value {
            return normalize(code)
        }
        if let range = input.range(of: "code=") {
            return normalize(String(input[range.upperBound...].prefix(9)))
        }
        return normalize(input)
    }

    private static func normalize(_ raw: String) -> String? {
        let cleaned = raw.uppercased().filter { $0 != "-" && $0 != " " }
        guard cleaned.count == 8, cleaned.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return cleaned
    }

    static func display(_ code: String) -> String {
        guard code.count == 8 else { return code }
        return "\(code.prefix(4))-\(code.suffix(4))"
    }
}

/// What a friend is listening to, as they published it.
struct FriendListening: Codable, Hashable {
    var userID: String
    var snapshot: PlaybackSnapshot
}

enum NotePaper: String, Codable, CaseIterable, Identifiable {
    case plain, lined, grid
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
    var assetName: String { "paper_\(rawValue)" }
}

struct Note: Codable, Hashable, Identifiable {
    var id: String
    var sender: Profile
    var recipient: Profile
    var body: String
    var paper: NotePaper
    var createdAt: Date
    var readAt: Date?
    var savedAt: Date?

    var isRead: Bool { readAt != nil }
    var isSaved: Bool { savedAt != nil }

    static let maxLength = 600

    /// First line, for list rows.
    var preview: String {
        let first = body.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? body
        return first.count > 60 ? String(first.prefix(57)) + "…" : first
    }
}

/// Built-in stickers. Premium items are catalogued but never sold until
/// StoreKit and the monetisation model are reviewed.
struct StickerDefinition: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var assetName: String
    var isPremium: Bool

    static let catalog: [StickerDefinition] = [
        .init(id: "heart", name: "Heart", assetName: "sticker_heart", isPremium: false),
        .init(id: "star", name: "Star", assetName: "sticker_star", isPremium: false),
        .init(id: "spark", name: "Spark", assetName: "sticker_spark", isPremium: false),
        .init(id: "moon", name: "Moon", assetName: "sticker_moon", isPremium: false),
        .init(id: "flower", name: "Flower", assetName: "sticker_flower", isPremium: false),
        .init(id: "record", name: "Record", assetName: "sticker_record", isPremium: false),
        .init(id: "bow", name: "Bow", assetName: "sticker_bow", isPremium: false),
        .init(id: "lightning", name: "Lightning", assetName: "sticker_lightning", isPremium: false),
        .init(id: "smile", name: "Smile", assetName: "sticker_smile", isPremium: false),
        .init(id: "fish", name: "Fish", assetName: "sticker_fish", isPremium: false),
        .init(id: "cherries", name: "Cherries", assetName: "sticker_cherries", isPremium: false),
        .init(id: "butterfly", name: "Butterfly", assetName: "sticker_butterfly", isPremium: false),
        .init(id: "cassette", name: "Cassette", assetName: "sticker_cassette", isPremium: false),
        .init(id: "sun", name: "Sun", assetName: "sticker_sun", isPremium: false),
        .init(id: "wave", name: "Wave", assetName: "sticker_wave", isPremium: false),
        .init(id: "burst", name: "Burst", assetName: "sticker_burst", isPremium: false),
        .init(id: "cat_star", name: "Kitty star", assetName: "sticker_cat_star", isPremium: false),
        .init(id: "star_boots", name: "Star in boots", assetName: "sticker_star_boots", isPremium: false),
    ]

    static func find(_ id: String) -> StickerDefinition? { catalog.first { $0.id == id } }
}

/// Ownership of one sticker. Placement on the TV lives in `TVDecoration`
/// and refers to the item by `id`.
struct InventoryItem: Codable, Hashable, Identifiable {
    enum Source: String, Codable { case starter, gift, custom }
    var id: String
    var stickerID: String
    var source: Source
    var receivedFrom: Profile?
    var acquiredAt: Date
    /// Custom stickers: image in the media folder (local only).
    var customImageFileName: String?

    var definition: StickerDefinition? { StickerDefinition.find(stickerID) }
}

enum GiftWrapping: String, Codable, CaseIterable, Identifiable {
    case box, envelope, none
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .box: return "Gift box"
        case .envelope: return "Envelope"
        case .none: return "No wrapping"
        }
    }
}

struct Gift: Codable, Hashable, Identifiable {
    var id: String
    var sender: Profile
    var recipient: Profile
    var stickerID: String
    var message: String
    var wrapping: GiftWrapping
    var createdAt: Date
    var openedAt: Date?

    var isOpened: Bool { openedAt != nil }
}

// MARK: - Mixtapes

enum MixtapeFormat: String, Codable, CaseIterable, Identifiable {
    case cassette, cd
    var id: String { rawValue }
    var displayName: String { self == .cd ? "CD" : "Cassette" }
}

/// One song on a mixtape. Playback always happens in Spotify.
struct MixtapeTrack: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var durationMs: Int
    var spotifyURL: URL?

    init(id: String, title: String, artist: String, durationMs: Int, spotifyURL: URL? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.durationMs = durationMs; self.spotifyURL = spotifyURL
    }

    init(_ track: TrackInfo) {
        self.init(id: track.id, title: track.title, artist: track.artist, durationMs: track.durationMs, spotifyURL: track.spotifyURL)
    }

    /// Fictional demo songs are not on Spotify.
    var isDemo: Bool { id.hasPrefix("demo-") }
    /// Real Spotify track IDs are 22 base-62 characters.
    var isSpotifyTrack: Bool { !isDemo && id.count == 22 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
    var uri: String { "spotify:track:\(id)" }
    /// Opens this song in the Spotify app (or web player).
    var openURL: URL? {
        guard isSpotifyTrack else { return nil }
        return spotifyURL ?? URL(string: "https://open.spotify.com/track/\(id)")
    }
}

/// The four kinds of burned CD.
enum CDKind: String, Codable, CaseIterable, Identifiable {
    case single, mixtape, memory, original
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .single: return "Single"
        case .mixtape: return "Mixtape"
        case .memory: return "Memory CD"
        case .original: return "Original CD"
        }
    }

    var blurb: String {
        switch self {
        case .single: return "One song that says it"
        case .mixtape: return "A playlist or songs you pick"
        case .memory: return "Memories, a letter and song dedications"
        case .original: return "Your own song or voice recording"
        }
    }

    var symbol: String {
        switch self {
        case .single: return "music.note"
        case .mixtape: return "music.note.list"
        case .memory: return "heart.text.square"
        case .original: return "mic"
        }
    }

    var coverAssetName: String { "cd_cover_\(rawValue)" }
    /// Original audio needs private media storage and licensing checks: not built yet.
    var isAvailable: Bool { self != .original }
}

/// Disc surface. Neutral finishes come from the CD pack; holographic and
/// glitter add an effect on top of silver.
enum CDFinish: String, Codable, CaseIterable, Identifiable {
    case chrome, silver, white, black, clear, holographic, glitter
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chrome: return "Chrome"
        case .silver: return "Silver"
        case .white: return "Printable white"
        case .black: return "Black"
        case .clear: return "Transparent"
        case .holographic: return "Holographic"
        case .glitter: return "Glitter"
        }
    }

    var assetName: String {
        switch self {
        case .holographic, .glitter: return "cd_finish_silver"
        default: return "cd_finish_\(rawValue)"
        }
    }

    /// Light finishes get dark handwriting.
    var isDark: Bool { self == .black }
}

/// The jewel case plastic.
enum CDCaseStyle: String, Codable, CaseIterable, Identifiable {
    case clear, smoke, frost, black
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .clear: return "Clear"
        case .smoke: return "Smoke"
        case .frost: return "Frost"
        case .black: return "Black"
        }
    }
}

/// One written memory on a Memory CD. Photos stay on the sender's phone in
/// this version (private media storage is not set up yet).
struct CDMemory: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var text: String
    /// Local photo (sender's device only; never uploaded).
    var photoFileName: String?

    init(id: String = UUID().uuidString, text: String, photoFileName: String? = nil) {
        self.id = id; self.text = text; self.photoFileName = photoFileName
    }
}

/// How the cassette or CD looks. Black and white by default; colours come
/// only from what the sender picks.
struct MixtapeDesign: Codable, Hashable {
    var format: MixtapeFormat = .cassette
    /// Cassette shell / CD disc tint.
    var shellColor: TVColor = TVColor(hex: 0x2A2A2A)
    /// Cassette label / CD handwriting ink.
    var labelColor: TVColor = TVColor(hex: 0xFFFFFF)
    /// Up to three catalogue stickers stuck on the case.
    var stickerIDs: [String] = []

    // Burned CDs (nil kind: a cassette or an older CD mixtape).
    var cdKind: CDKind?
    var finish: CDFinish = .chrome
    var caseStyle: CDCaseStyle = .clear
    /// Title written by hand on the disc (otherwise printed).
    var handwritten: Bool = true
    /// Letter folded inside the case.
    var letter: String = ""
    /// An existing Spotify playlist (Mixtape CDs).
    var playlistURL: String?
    var memories: [CDMemory] = []

    // Universal Drops (redesign). nil `dropVersion`: an older CD or mixtape.
    /// 1 for a Drop made by the redesigned composer.
    var dropVersion: Int?
    /// Collectible stickers given with the Drop (`StickerCatalog` IDs).
    var giftStickers: [String] = []
    /// How the message looks on the recipient's screen.
    var dropPalette: ScreenPalette?
    var dropFont: ScreenFont?
    /// Uploaded Drop photos: storage paths "<sender uid>/<uuid>.jpg".
    var photoPaths: [String] = []

    var isDrop: Bool { dropVersion != nil }
    static let maxGiftStickers = 5
    static let maxPhotos = 4

    static let maxStickers = 3
    static let colorPresets: [TVColor] = ([0xFFFFFF, 0xDDDDDD, 0xA8A8A8, 0x555555, 0x2A2A2A, 0x111111] as [UInt32]).map { TVColor(hex: $0) }
    /// Disc tints: none (white = the finish as it is) plus soft colours.
    static let discTints: [TVColor] = ([0xFFFFFF, 0xF6C9D4, 0xF9E3A6, 0xC8E6C9, 0xBFD7F2, 0xD9C8F0, 0xA8A8A8] as [UInt32]).map { TVColor(hex: $0) }

    var isCD: Bool { cdKind != nil || format == .cd }

    init() {}

    enum CodingKeys: String, CodingKey {
        case format, shellColor, labelColor, stickerIDs, cdKind, finish, caseStyle, handwritten, letter, playlistURL, memories
        case dropVersion, giftStickers, dropPalette, dropFont, photoPaths
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? c.decodeIfPresent(MixtapeFormat.self, forKey: .format)) ?? .cassette
        shellColor = (try? c.decodeIfPresent(TVColor.self, forKey: .shellColor)) ?? TVColor(hex: 0x2A2A2A)
        labelColor = (try? c.decodeIfPresent(TVColor.self, forKey: .labelColor)) ?? TVColor(hex: 0xFFFFFF)
        stickerIDs = (try? c.decodeIfPresent([String].self, forKey: .stickerIDs)) ?? []
        cdKind = try? c.decodeIfPresent(CDKind.self, forKey: .cdKind)
        finish = (try? c.decodeIfPresent(CDFinish.self, forKey: .finish)) ?? .chrome
        caseStyle = (try? c.decodeIfPresent(CDCaseStyle.self, forKey: .caseStyle)) ?? .clear
        handwritten = (try? c.decodeIfPresent(Bool.self, forKey: .handwritten)) ?? true
        letter = (try? c.decodeIfPresent(String.self, forKey: .letter)) ?? ""
        playlistURL = try? c.decodeIfPresent(String.self, forKey: .playlistURL)
        memories = (try? c.decodeIfPresent([CDMemory].self, forKey: .memories)) ?? []
        dropVersion = try? c.decodeIfPresent(Int.self, forKey: .dropVersion)
        giftStickers = (try? c.decodeIfPresent([String].self, forKey: .giftStickers)) ?? []
        dropPalette = try? c.decodeIfPresent(ScreenPalette.self, forKey: .dropPalette)
        dropFont = try? c.decodeIfPresent(ScreenFont.self, forKey: .dropFont)
        photoPaths = (try? c.decodeIfPresent([String].self, forKey: .photoPaths)) ?? []
    }

    /// The Spotify playlist ID in a pasted link or URI, if it is one.
    static func playlistID(from text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        var candidate: Substring?
        if text.hasPrefix("spotify:playlist:") {
            candidate = text.dropFirst("spotify:playlist:".count)
        } else if let url = URL(string: text), let host = url.host?.lowercased(), host == "open.spotify.com" || host == "spotify.com" || host.hasSuffix(".spotify.com") {
            let parts = url.path.split(separator: "/")
            if let i = parts.firstIndex(of: "playlist"), i + 1 < parts.count { candidate = parts[i + 1] }
        }
        guard let id = candidate, id.count == 22, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return String(id)
    }

    /// Opens the linked playlist in Spotify.
    var playlistOpenURL: URL? {
        Self.playlistID(from: playlistURL).flatMap { URL(string: "https://open.spotify.com/playlist/\($0)") }
    }
}

/// What the sender composes.
struct MixtapeDraft: Codable, Hashable {
    var title: String = ""
    var dedication: String = ""
    var design = MixtapeDesign()
    var tracks: [MixtapeTrack] = []
}

struct Mixtape: Codable, Hashable, Identifiable {
    var id: String
    var sender: Profile
    var recipient: Profile
    var title: String
    var dedication: String
    var design: MixtapeDesign
    var tracks: [MixtapeTrack]
    var createdAt: Date
    var openedAt: Date?

    var isOpened: Bool { openedAt != nil }
    var totalDurationMs: Int { tracks.reduce(0) { $0 + $1.durationMs } }
    var spotifyTracks: [MixtapeTrack] { tracks.filter(\.isSpotifyTrack) }
}

enum MixtapeRules {
    static let maxTitle = 40
    static let maxDedication = 300
    static let maxTracks = 30
    static let maxLetter = 1000
    static let maxMemories = 12
    static let maxMemoryText = 280

    /// Trims, removes duplicate songs and unknown stickers, and checks limits.
    static func validate(_ draft: MixtapeDraft) throws -> MixtapeDraft {
        var clean = draft
        clean.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.dedication = draft.dedication.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.title.isEmpty else { throw SocialError.invalidMixtape("Give your mixtape a title.") }
        guard clean.title.count <= maxTitle else { throw SocialError.invalidMixtape("Titles can be up to \(maxTitle) characters.") }
        guard clean.dedication.count <= maxDedication else {
            throw SocialError.invalidMixtape("Dedications can be up to \(maxDedication) characters.")
        }
        var seen = Set<String>()
        clean.tracks = draft.tracks.filter { seen.insert($0.id).inserted }
        guard clean.tracks.count <= maxTracks else { throw SocialError.invalidMixtape("A mixtape holds up to \(maxTracks) songs.") }
        clean.design.letter = draft.design.letter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.design.letter.count <= maxLetter else {
            throw SocialError.invalidMixtape("Letters can be up to \(maxLetter) characters.")
        }
        clean.design.memories = draft.design.memories
            .map { CDMemory(id: $0.id, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), photoFileName: $0.photoFileName) }
            .filter { !$0.text.isEmpty || $0.photoFileName != nil }
        guard clean.design.memories.count <= maxMemories,
              clean.design.memories.allSatisfy({ $0.text.count <= maxMemoryText }) else {
            throw SocialError.invalidMixtape("A Memory CD holds up to \(maxMemories) memories of \(maxMemoryText) characters.")
        }
        if draft.design.isDrop { return try validateDrop(draft, clean: clean) }
        switch draft.design.cdKind {
        case nil:
            guard !clean.tracks.isEmpty else { throw SocialError.invalidMixtape("Add at least one song.") }
            clean.design.playlistURL = nil
        case .single:
            guard clean.tracks.count == 1 else { throw SocialError.invalidMixtape("A single holds exactly one song.") }
            clean.design.playlistURL = nil
            clean.design.format = .cd
        case .mixtape:
            let playlist = MixtapeDesign.playlistID(from: draft.design.playlistURL)
            if let raw = draft.design.playlistURL, !raw.trimmingCharacters(in: .whitespaces).isEmpty, playlist == nil {
                throw SocialError.invalidMixtape("That doesn't look like a Spotify playlist link.")
            }
            guard playlist != nil || !clean.tracks.isEmpty else {
                throw SocialError.invalidMixtape("Add songs or paste a Spotify playlist link.")
            }
            clean.design.playlistURL = playlist.map { "https://open.spotify.com/playlist/\($0)" }
            clean.design.format = .cd
        case .memory:
            guard !clean.design.memories.isEmpty || !clean.design.letter.isEmpty else {
                throw SocialError.invalidMixtape("Write a memory or a letter for your Memory CD.")
            }
            clean.design.playlistURL = nil
            clean.design.format = .cd
        case .original:
            throw SocialError.invalidMixtape("Original CDs are coming soon.")
        }
        var stickers: [String] = []
        for id in draft.design.stickerIDs where !stickers.contains(id) {
            if let def = StickerDefinition.find(id), !def.isPremium { stickers.append(id) }
        }
        clean.design.stickerIDs = Array(stickers.prefix(MixtapeDesign.maxStickers))
        return clean
    }

    /// A universal Drop: any mix of message, one song / several songs OR a
    /// playlist, and collectible stickers, but never empty. `cdKind` is set
    /// so the server accepts a Drop without songs and older app versions
    /// still open it as a CD.
    static func validateDrop(_ draft: MixtapeDraft, clean input: MixtapeDraft) throws -> MixtapeDraft {
        var clean = input
        let playlist = MixtapeDesign.playlistID(from: draft.design.playlistURL)
        if let raw = draft.design.playlistURL, !raw.trimmingCharacters(in: .whitespaces).isEmpty, playlist == nil {
            throw SocialError.invalidMixtape("That doesn't look like a Spotify playlist link.")
        }
        clean.design.playlistURL = playlist.map { "https://open.spotify.com/playlist/\($0)" }
        if playlist != nil { clean.tracks = [] }
        var gifts: [String] = []
        for id in draft.design.giftStickers where StickerCatalog.all.contains(id) && !gifts.contains(id) { gifts.append(id) }
        guard gifts.count <= MixtapeDesign.maxGiftStickers else {
            throw SocialError.invalidMixtape("A Drop holds up to \(MixtapeDesign.maxGiftStickers) stickers.")
        }
        clean.design.giftStickers = gifts
        guard draft.design.photoPaths.count <= MixtapeDesign.maxPhotos,
              draft.design.photoPaths.allSatisfy({ $0.count <= 120 && !$0.contains("..") }) else {
            throw SocialError.invalidMixtape("A Drop holds up to \(MixtapeDesign.maxPhotos) photos.")
        }
        clean.design.photoPaths = draft.design.photoPaths
        guard playlist != nil || !clean.tracks.isEmpty || !clean.design.letter.isEmpty || !gifts.isEmpty
                || !clean.design.photoPaths.isEmpty else {
            throw SocialError.invalidMixtape("Add a song, a playlist, a message, a photo or a sticker.")
        }
        clean.design.dropVersion = 1
        clean.design.format = .cd
        clean.design.stickerIDs = []
        if playlist != nil {
            clean.design.cdKind = .mixtape
        } else if clean.tracks.count == 1 {
            clean.design.cdKind = .single
        } else if clean.tracks.isEmpty {
            clean.design.cdKind = .memory
        } else {
            clean.design.cdKind = .mixtape
        }
        return clean
    }
}

extension Mixtape {
    /// True when opening it should offer to play music.
    var hasMusic: Bool { design.playlistOpenURL != nil || !spotifyTracks.isEmpty }
    /// True when it has demo songs only (not on Spotify).
    var hasDemoMusicOnly: Bool { design.playlistOpenURL == nil && spotifyTracks.isEmpty && !tracks.isEmpty }
}

enum SocialError: Error, LocalizedError, Equatable {
    case notSignedIn
    case invitationNotFound
    case invitationExpired
    case ownInvitation
    case alreadyConnected
    case notConnected
    case blocked
    case emptyNote
    case noteTooLong
    case stickerUnavailable
    case invalidMixtape(String)
    case notFound
    case network(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Create your account first."
        case .invitationNotFound: return "That invitation code doesn't exist."
        case .invitationExpired: return "That invitation has expired or was already used."
        case .ownInvitation: return "That's your own invitation. Share it with a friend!"
        case .alreadyConnected: return "You're already connected."
        case .notConnected: return "You can only send things to connected friends."
        case .blocked: return "You can't send to this person."
        case .emptyNote: return "Write something first."
        case .noteTooLong: return "Notes can be up to \(Note.maxLength) characters."
        case .stickerUnavailable: return "That sticker isn't available to send."
        case .invalidMixtape(let message): return message
        case .notFound: return "It's no longer there."
        case .network(let message): return message
        case .server(let message): return message
        }
    }
}

/// Everything the app needs from a backend. Implemented by `SupabaseBackend`
/// (real accounts) and `LocalDemoBackend` (on-device, fictional friends).
@MainActor
protocol SocialBackend: AnyObject {
    var kind: SocialBackendKind { get }
    var currentUser: Profile? { get }

    func restoreSession() async -> Profile?
    func signUp(displayName: String) async throws -> Profile
    func updateDisplayName(_ name: String) async throws -> Profile
    func signOut() async
    func deleteAccount() async throws

    func createInvitation() async throws -> Invitation
    func invitation(code: String) async throws -> Invitation
    func acceptInvitation(code: String) async throws -> Connection
    func declineInvitation(code: String) async throws
    func connections() async throws -> [Connection]
    func removeConnection(friendID: String) async throws
    func block(userID: String) async throws
    func unblock(userID: String) async throws
    func blockedUsers() async throws -> [Profile]

    func publishListening(_ snapshot: PlaybackSnapshot?) async throws
    func friendsListening() async throws -> [FriendListening]

    func sendNote(to recipientID: String, body: String, paper: NotePaper) async throws -> Note
    func notes() async throws -> [Note]
    func markNoteRead(_ id: String) async throws
    func setNoteSaved(_ id: String, saved: Bool) async throws
    func deleteNote(_ id: String) async throws

    func inventory() async throws -> [InventoryItem]
    func sendGift(stickerID: String, to recipientID: String, message: String, wrapping: GiftWrapping, idempotencyKey: String) async throws -> Gift
    func gifts() async throws -> [Gift]
    func openGift(_ id: String) async throws -> InventoryItem

    func sendMixtape(_ draft: MixtapeDraft, to recipientID: String, idempotencyKey: String) async throws -> Mixtape
    func mixtapes() async throws -> [Mixtape]
    func openMixtape(_ id: String) async throws -> Mixtape
    /// Uploads a JPEG for a Drop; returns its storage path.
    func uploadDropPhoto(_ jpeg: Data) async throws -> String
    /// Downloads a Drop photo the signed-in user may see.
    func dropPhoto(path: String) async throws -> Data
}

enum SocialBackendKind: Equatable {
    case supabase
    case localDemo
}

/// Shared validation so every backend enforces the same rules.
enum SocialRules {
    static func validateNote(_ body: String) throws -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SocialError.emptyNote }
        guard trimmed.count <= Note.maxLength else { throw SocialError.noteTooLong }
        return trimmed
    }

    static func validateDisplayName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...30).contains(trimmed.count) else { return nil }
        return trimmed
    }

    static func validateGiftMessage(_ message: String) -> String {
        String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
    }
}

extension Mixtape {
    /// The words shown on the screen: a Drop's message, or an older gift's
    /// letter / dedication.
    var dropMessage: String {
        let letter = design.letter.trimmingCharacters(in: .whitespacesAndNewlines)
        return letter.isEmpty ? dedication.trimmingCharacters(in: .whitespacesAndNewlines) : letter
    }
}
