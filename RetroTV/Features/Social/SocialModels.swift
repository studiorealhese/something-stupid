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

/// How the cassette or CD looks. Black and white by default.
struct MixtapeDesign: Codable, Hashable {
    var format: MixtapeFormat = .cassette
    var shellColor: TVColor = TVColor(hex: 0x2A2A2A)
    var labelColor: TVColor = TVColor(hex: 0xFFFFFF)
    /// Up to three catalogue stickers stuck on the case.
    var stickerIDs: [String] = []

    static let maxStickers = 3
    static let colorPresets: [TVColor] = ([0xFFFFFF, 0xDDDDDD, 0xA8A8A8, 0x555555, 0x2A2A2A, 0x111111] as [UInt32]).map { TVColor(hex: $0) }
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
        guard !clean.tracks.isEmpty else { throw SocialError.invalidMixtape("Add at least one song.") }
        guard clean.tracks.count <= maxTracks else { throw SocialError.invalidMixtape("A mixtape holds up to \(maxTracks) songs.") }
        var stickers: [String] = []
        for id in draft.design.stickerIDs where !stickers.contains(id) {
            if let def = StickerDefinition.find(id), !def.isPremium { stickers.append(id) }
        }
        clean.design.stickerIDs = Array(stickers.prefix(MixtapeDesign.maxStickers))
        return clean
    }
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
