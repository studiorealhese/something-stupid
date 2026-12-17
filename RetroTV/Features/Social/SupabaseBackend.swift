import Foundation

/// Supabase over plain HTTPS (GoTrue auth + PostgREST RPC), no SDK dependency.
/// All writes call the SECURITY DEFINER functions in backend/supabase/schema.sql.
///
/// Accounts for Test One are Supabase *anonymous* users with a display name:
/// no email or password is collected. The session lives in the Keychain;
/// deleting the app loses the account (see docs/BACKEND.md).
@MainActor
final class SupabaseBackend: SocialBackend {
    struct Session: Codable, Equatable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: String

        func isExpired(at date: Date = .now) -> Bool { date.addingTimeInterval(60) >= expiresAt }
    }

    let kind: SocialBackendKind = .supabase
    private(set) var currentUser: Profile?
    private let baseURL: URL
    private let anonKey: String
    private let keychain: KeychainStore
    private let urlSession: URLSession
    private var session: Session?

    private static let sessionAccount = "supabase.session"
    private static let profileAccount = "supabase.profile"

    init(baseURL: URL, anonKey: String, keychain: KeychainStore = .tokens, urlSession: URLSession = .shared) {
        self.baseURL = baseURL
        self.anonKey = anonKey
        self.keychain = keychain
        self.urlSession = urlSession
        self.session = keychain.load(Session.self, account: Self.sessionAccount)
        self.currentUser = keychain.load(Profile.self, account: Self.profileAccount)
    }

    // MARK: Account

    func restoreSession() async -> Profile? {
        guard session != nil else { return nil }
        do {
            _ = try await validToken()
            return currentUser
        } catch SocialError.notSignedIn {
            clearLocal()
            return nil
        } catch {
            // Offline: keep the cached profile; calls will retry later.
            return currentUser
        }
    }

    func signUp(displayName: String) async throws -> Profile {
        guard let name = SocialRules.validateDisplayName(displayName) else { throw SocialError.server("Choose a name between 1 and 30 characters.") }
        if session == nil {
            let data = try await authRequest(path: "auth/v1/signup", body: ["data": [String: String]()])
            try storeSession(from: data)
        }
        return try await saveProfile(name)
    }

    func updateDisplayName(_ name: String) async throws -> Profile {
        guard let valid = SocialRules.validateDisplayName(name) else { throw SocialError.server("Choose a name between 1 and 30 characters.") }
        return try await saveProfile(valid)
    }

    private func saveProfile(_ name: String) async throws -> Profile {
        struct Row: Decodable { let id: String; let displayName: String }
        let rows: [Row] = try await rpc("save_profile", ["p_display_name": name])
        guard let row = rows.first else { throw SocialError.server("Couldn't save your profile.") }
        let profile = Profile(id: row.id.lowercased(), displayName: row.displayName)
        currentUser = profile
        keychain.save(profile, account: Self.profileAccount)
        return profile
    }

    func signOut() async {
        if let token = session?.accessToken {
            var request = URLRequest(url: baseURL.appendingPathComponent("auth/v1/logout"))
            request.httpMethod = "POST"
            request.setValue(anonKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await urlSession.data(for: request)
        }
        clearLocal()
    }

    func deleteAccount() async throws {
        // Photos first (while still signed in); best effort, never blocks deletion.
        await deleteMyDropPhotos()
        try await rpcVoid("delete_account", [:])
        clearLocal()
    }

    private func clearLocal() {
        session = nil
        currentUser = nil
        keychain.remove(Self.sessionAccount)
        keychain.remove(Self.profileAccount)
    }

    // MARK: Invitations and connections

    private struct InvitationRow: Decodable {
        let id: String
        let code: String
        let inviterId: String
        let inviterName: String
        let createdAt: Date
        let expiresAt: Date
        let status: String

        var invitation: Invitation {
            Invitation(id: id, code: code, inviter: Profile(id: inviterId.lowercased(), displayName: inviterName),
                       createdAt: createdAt, expiresAt: expiresAt, status: Invitation.Status(rawValue: status) ?? .expired)
        }
    }

    private struct ConnectionRow: Decodable {
        let friendId: String
        let displayName: String
        let since: Date
        var connection: Connection { Connection(friend: Profile(id: friendId.lowercased(), displayName: displayName), since: since) }
    }

    func createInvitation() async throws -> Invitation {
        let rows: [InvitationRow] = try await rpc("create_invitation", [:])
        guard let row = rows.first else { throw SocialError.server("Couldn't create an invitation.") }
        return row.invitation
    }

    func invitation(code: String) async throws -> Invitation {
        let rows: [InvitationRow] = try await rpc("get_invitation", ["p_code": code])
        guard let invite = rows.first?.invitation else { throw SocialError.invitationNotFound }
        if invite.inviter.id == currentUser?.id { throw SocialError.ownInvitation }
        return invite
    }

    func acceptInvitation(code: String) async throws -> Connection {
        let rows: [ConnectionRow] = try await rpc("accept_invitation", ["p_code": code])
        guard let row = rows.first else { throw SocialError.invitationNotFound }
        return row.connection
    }

    func declineInvitation(code: String) async throws {
        try await rpcVoid("decline_invitation", ["p_code": code])
    }

    func connections() async throws -> [Connection] {
        let rows: [ConnectionRow] = try await rpc("my_connections", [:])
        return rows.map(\.connection)
    }

    func removeConnection(friendID: String) async throws {
        try await rpcVoid("remove_connection", ["p_friend": friendID])
    }

    func block(userID: String) async throws {
        try await rpcVoid("block_user", ["p_user": userID])
    }

    func unblock(userID: String) async throws {
        try await rpcVoid("unblock_user", ["p_user": userID])
    }

    func blockedUsers() async throws -> [Profile] {
        struct Row: Decodable { let id: String; let displayName: String }
        let rows: [Row] = try await rpc("my_blocked", [:])
        return rows.map { Profile(id: $0.id.lowercased(), displayName: $0.displayName) }
    }

    // MARK: Listening

    func publishListening(_ snapshot: PlaybackSnapshot?) async throws {
        guard let snapshot, let track = snapshot.track else {
            try await rpcVoid("clear_listening", [:])
            return
        }
        let trackJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(track))
        try await rpcVoid("publish_listening", [
            "p_track": trackJSON,
            "p_is_playing": snapshot.isPlaying,
            "p_progress_ms": snapshot.progress(at: .now),
            "p_source": snapshot.source.rawValue,
        ])
    }

    func friendsListening() async throws -> [FriendListening] {
        struct Row: Decodable {
            let userId: String
            let track: TrackInfo?
            let isPlaying: Bool
            let progressMs: Int
            let capturedAt: Date
            let source: String
        }
        let rows: [Row] = try await rpc("friends_listening", [:])
        return rows.map {
            FriendListening(userID: $0.userId.lowercased(), snapshot: PlaybackSnapshot(
                track: $0.track, isPlaying: $0.isPlaying, progressMs: $0.progressMs, capturedAt: $0.capturedAt,
                source: PlaybackSource(rawValue: $0.source) ?? .simulated))
        }
    }

    // MARK: Notes

    private struct NoteRow: Decodable {
        let id: String
        let senderId: String
        let senderName: String
        let recipientId: String
        let recipientName: String
        let body: String
        let paper: String
        let createdAt: Date
        let readAt: Date?
        let savedAt: Date?

        var note: Note {
            Note(id: id, sender: Profile(id: senderId.lowercased(), displayName: senderName),
                 recipient: Profile(id: recipientId.lowercased(), displayName: recipientName),
                 body: body, paper: NotePaper(rawValue: paper) ?? .plain, createdAt: createdAt, readAt: readAt, savedAt: savedAt)
        }
    }

    func sendNote(to recipientID: String, body: String, paper: NotePaper) async throws -> Note {
        let text = try SocialRules.validateNote(body)
        let rows: [NoteRow] = try await rpc("send_note", ["p_recipient": recipientID, "p_body": text, "p_paper": paper.rawValue])
        guard let note = rows.first?.note else { throw SocialError.server("The note wasn't sent.") }
        return note
    }

    func notes() async throws -> [Note] {
        let rows: [NoteRow] = try await rpc("my_notes", [:])
        return rows.map(\.note)
    }

    func markNoteRead(_ id: String) async throws {
        try await rpcVoid("mark_note_read", ["p_id": id])
    }

    func setNoteSaved(_ id: String, saved: Bool) async throws {
        try await rpcVoid("set_note_saved", ["p_id": id, "p_saved": saved])
    }

    func deleteNote(_ id: String) async throws {
        try await rpcVoid("delete_note", ["p_id": id])
    }

    // MARK: Stickers and gifts

    private struct InventoryRow: Decodable {
        let id: String
        let stickerId: String
        let source: String
        let receivedFromId: String?
        let receivedFromName: String?
        let acquiredAt: Date

        var item: InventoryItem {
            var from: Profile?
            if let receivedFromId { from = Profile(id: receivedFromId.lowercased(), displayName: receivedFromName ?? "Friend") }
            return InventoryItem(id: id, stickerID: stickerId, source: InventoryItem.Source(rawValue: source) ?? .gift,
                                 receivedFrom: from, acquiredAt: acquiredAt)
        }
    }

    private struct GiftRow: Decodable {
        let id: String
        let senderId: String
        let senderName: String
        let recipientId: String
        let recipientName: String
        let stickerId: String
        let message: String
        let wrapping: String
        let createdAt: Date
        let openedAt: Date?

        var gift: Gift {
            Gift(id: id, sender: Profile(id: senderId.lowercased(), displayName: senderName),
                 recipient: Profile(id: recipientId.lowercased(), displayName: recipientName), stickerID: stickerId,
                 message: message, wrapping: GiftWrapping(rawValue: wrapping) ?? .box, createdAt: createdAt, openedAt: openedAt)
        }
    }

    func inventory() async throws -> [InventoryItem] {
        let rows: [InventoryRow] = try await rpc("my_inventory", [:])
        return rows.map(\.item)
    }

    func sendGift(stickerID: String, to recipientID: String, message: String, wrapping: GiftWrapping, idempotencyKey: String) async throws -> Gift {
        let rows: [GiftRow] = try await rpc("send_gift", [
            "p_recipient": recipientID, "p_sticker": stickerID, "p_message": SocialRules.validateGiftMessage(message),
            "p_wrapping": wrapping.rawValue, "p_client_key": idempotencyKey,
        ])
        guard let gift = rows.first?.gift else { throw SocialError.server("The gift wasn't sent.") }
        return gift
    }

    func gifts() async throws -> [Gift] {
        let rows: [GiftRow] = try await rpc("my_gifts", [:])
        return rows.map(\.gift)
    }

    func openGift(_ id: String) async throws -> InventoryItem {
        let rows: [InventoryRow] = try await rpc("open_gift", ["p_id": id])
        guard let item = rows.first?.item else { throw SocialError.notFound }
        return item
    }

    // MARK: Mixtapes

    private struct MixtapeRow: Decodable {
        let id: String
        let senderId: String
        let senderName: String
        let recipientId: String
        let recipientName: String
        let title: String
        let dedication: String
        let design: MixtapeDesign
        let tracks: [MixtapeTrack]
        let createdAt: Date
        let openedAt: Date?

        var mixtape: Mixtape {
            Mixtape(id: id, sender: Profile(id: senderId.lowercased(), displayName: senderName),
                    recipient: Profile(id: recipientId.lowercased(), displayName: recipientName), title: title,
                    dedication: dedication, design: design, tracks: tracks, createdAt: createdAt, openedAt: openedAt)
        }
    }

    func sendMixtape(_ draft: MixtapeDraft, to recipientID: String, idempotencyKey: String) async throws -> Mixtape {
        let clean = try MixtapeRules.validate(draft)
        // Photos in memories stay on this phone (no private media storage yet).
        var shared = clean.design
        shared.memories = shared.memories.map { CDMemory(id: $0.id, text: $0.text, photoFileName: nil) }
        let design = try JSONSerialization.jsonObject(with: JSONEncoder().encode(shared))
        let tracks = try JSONSerialization.jsonObject(with: JSONEncoder().encode(clean.tracks))
        let rows: [MixtapeRow] = try await rpc("send_mixtape", [
            "p_recipient": recipientID, "p_title": clean.title, "p_dedication": clean.dedication,
            "p_design": design, "p_tracks": tracks, "p_client_key": idempotencyKey,
        ])
        guard let tape = rows.first?.mixtape else { throw SocialError.server("The mixtape wasn't sent.") }
        return tape
    }

    func mixtapes() async throws -> [Mixtape] {
        let rows: [MixtapeRow] = try await rpc("my_mixtapes", [:])
        return rows.map(\.mixtape)
    }

    func openMixtape(_ id: String) async throws -> Mixtape {
        let rows: [MixtapeRow] = try await rpc("open_mixtape", ["p_id": id])
        guard let tape = rows.first?.mixtape else { throw SocialError.notFound }
        return tape
    }

    // MARK: Drop photos (Storage bucket "drop-photos", see schema.sql)

    private static let photoBucket = "drop-photos"

    func uploadDropPhoto(_ jpeg: Data) async throws -> String {
        guard jpeg.count <= 2_000_000 else { throw SocialError.invalidMixtape("That photo is too large.") }
        let token = try await validToken()
        guard let uid = session?.userID else { throw SocialError.notSignedIn }
        let path = "\(uid)/\(UUID().uuidString.lowercased()).jpg"
        var request = URLRequest(url: baseURL.appendingPathComponent("storage/v1/object/\(Self.photoBucket)/\(path)"))
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        request.httpBody = jpeg
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 200..<300: return path
        case 401, 403: throw SocialError.server("Photo upload isn't allowed. Re-run schema.sql (drop-photos bucket).")
        case 404: throw SocialError.server("The drop-photos bucket is missing on the server. Re-run schema.sql.")
        default: throw SocialError.server(Self.serverMessage(data) ?? "Photo upload failed (\(response.statusCode)).")
        }
    }

    func dropPhoto(path: String) async throws -> Data {
        let token = try await validToken()
        var request = URLRequest(url: baseURL.appendingPathComponent("storage/v1/object/authenticated/\(Self.photoBucket)/\(path)"))
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw response.statusCode == 400 || response.statusCode == 404 ? SocialError.notFound
                : SocialError.server("The photo couldn't be loaded (\(response.statusCode)).")
        }
        return data
    }

    /// Removes every photo in my folder of the drop-photos bucket.
    private func deleteMyDropPhotos() async {
        guard let token = try? await validToken(), let uid = session?.userID else { return }
        func request(_ path: String, method: String, body: [String: Any]) -> URLRequest? {
            var r = URLRequest(url: baseURL.appendingPathComponent(path))
            r.httpMethod = method
            r.setValue(anonKey, forHTTPHeaderField: "apikey")
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            return r
        }
        struct Item: Decodable { let name: String }
        for _ in 0..<10 {
            do {
                guard let list = request("storage/v1/object/list/\(Self.photoBucket)", method: "POST",
                                         body: ["prefix": uid, "limit": 100, "offset": 0]) else { return }
                let (data, response) = try await send(list)
                guard (200..<300).contains(response.statusCode),
                      let items = try? JSONDecoder().decode([Item].self, from: data), !items.isEmpty,
                      let delete = request("storage/v1/object/\(Self.photoBucket)", method: "DELETE",
                                           body: ["prefixes": items.map { "\(uid)/\($0.name)" }]) else { return }
                let (_, deleted) = try await send(delete)
                guard (200..<300).contains(deleted.statusCode) else { return }
            } catch {
                return
            }
        }
    }

    // MARK: Transport

    private func validToken() async throws -> String {
        guard var current = session else { throw SocialError.notSignedIn }
        if current.isExpired() {
            let data: Data
            do {
                data = try await authRequest(path: "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                                             body: ["refresh_token": current.refreshToken])
            } catch SocialError.server(_) {
                throw SocialError.notSignedIn
            }
            try storeSession(from: data)
            current = session ?? current
        }
        return current.accessToken
    }

    private func storeSession(from data: Data) throws {
        struct Raw: Decodable {
            struct User: Decodable { let id: String }
            let access_token: String
            let refresh_token: String
            let expires_in: Double
            let user: User
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else {
            throw SocialError.server("Sign-in failed. Anonymous sign-ins may be disabled on the server.")
        }
        let new = Session(accessToken: raw.access_token, refreshToken: raw.refresh_token,
                          expiresAt: .now.addingTimeInterval(raw.expires_in), userID: raw.user.id.lowercased())
        session = new
        keychain.save(new, account: Self.sessionAccount)
    }

    private func authRequest(path: String, query: [URLQueryItem] = [], body: [String: Any]) async throws -> Data {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw SocialError.server(Self.serverMessage(data) ?? "Sign-in failed (\(response.statusCode)).")
        }
        return data
    }

    private func rpc<T: Decodable>(_ function: String, _ args: [String: Any]) async throws -> T {
        let data = try await rpcData(function, args, retry: true)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw SocialError.server("Unexpected reply from the server.")
        }
    }

    private func rpcVoid(_ function: String, _ args: [String: Any]) async throws {
        _ = try await rpcData(function, args, retry: true)
    }

    private func rpcData(_ function: String, _ args: [String: Any], retry: Bool) async throws -> Data {
        let token = try await validToken()
        var request = URLRequest(url: baseURL.appendingPathComponent("rest/v1/rpc/\(function)"))
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: args)
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 200..<300:
            return data
        case 401 where retry:
            // Token revoked or clock skew: force a refresh once.
            session?.expiresAt = .distantPast
            return try await rpcData(function, args, retry: false)
        case 401:
            throw SocialError.notSignedIn
        default:
            throw Self.mapError(Self.serverMessage(data), status: response.statusCode)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = 20
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw SocialError.network("No response from the server.") }
            return (data, http)
        } catch let error as SocialError {
            throw error
        } catch {
            throw SocialError.network("You seem to be offline. We'll try again soon.")
        }
    }

    static func serverMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["message"] ?? object["msg"] ?? object["error_description"]) as? String
    }

    /// Maps the `raise exception '<code>'` messages from schema.sql.
    static func mapError(_ message: String?, status: Int) -> SocialError {
        switch message ?? "" {
        case "not_signed_in": return .notSignedIn
        case "invitation_not_found": return .invitationNotFound
        case "invitation_expired": return .invitationExpired
        case "own_invitation": return .ownInvitation
        case "already_connected": return .alreadyConnected
        case "not_connected": return .notConnected
        case "blocked": return .blocked
        case "empty_note": return .emptyNote
        case "note_too_long": return .noteTooLong
        case "sticker_unavailable": return .stickerUnavailable
        case "not_found": return .notFound
        case "invalid_mixtape": return .invalidMixtape("That mixtape can't be sent. Check the title, dedication and songs.")
        case "invalid_name": return .server("Choose a name between 1 and 30 characters.")
        default: return .server("Something went wrong on the server (\(status)).")
        }
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = PostgresDate.parse(raw) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date \(raw)")
            }
            return date
        }
        return d
    }()
}

/// Postgres timestamptz JSON ("2026-12-16T06:00:00.123456+00:00") → Date.
enum PostgresDate {
    static func parse(_ raw: String) -> Date? {
        var text = raw.replacingOccurrences(of: " ", with: "T")
        // Keep at most 3 fractional digits; ISO8601DateFormatter rejects more on some iOS versions.
        if let dot = text.firstIndex(of: ".") {
            let afterDot = text.index(after: dot)
            let end = text[afterDot...].firstIndex { !$0.isNumber } ?? text.endIndex
            let digits = text[afterDot..<end]
            text.replaceSubrange(afterDot..<end, with: String((digits + "000").prefix(3)))
        }
        if let date = withFraction.date(from: text) { return date }
        return plain.date(from: text)
    }

    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
