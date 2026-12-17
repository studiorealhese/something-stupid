import CryptoKit
import Foundation
import Security

/// Spotify Web API access with Authorization Code + PKCE. There is no client
/// secret in the app; tokens are kept in the Keychain only.
///
/// Spotify rules that shape this code (checked December 2026):
/// • Development Mode apps need a Premium owner and allow 5 listed users.
/// • `GET /v1/me/player/currently-playing` (scope user-read-currently-playing)
///   is the only "now playing" source; there is no friend-activity, Jam or
///   lyrics endpoint in the public API.
/// • `PUT /v1/me/player/play` (scope user-modify-playback-state, Premium
///   only) starts a song at a position on the user's active device. "Listen
///   along" uses it to follow a friend; it is not an official Jam.
/// • Mixtapes: `GET /v1/search` (max 10 results per page since Feb 2026),
///   `POST /v1/me/playlists` and `POST /v1/playlists/{id}/items` (scope
///   playlist-modify-private) turn a received mixtape into a private playlist
///   in the recipient's own account. Playback stays in Spotify.
/// • 429 with reason QUOTA_EXCEEDED means the app's quota is used up: stop,
///   don't retry automatically. A plain 429 means wait Retry-After.
/// • App Remote (Spotify iOS SDK, scope app-remote-control) talks to the
///   Spotify app on this iPhone: it pushes player-state changes while Spotify
///   runs, and `authorizeAndPlayURI` wakes Spotify to play a gift when no
///   device is active. See SpotifyRemote.swift.
enum SpotifyConfig {
    static let callbackScheme = "retrotv-spotify"
    static let redirectURI = "retrotv-spotify://callback"
    static let scopes = ["user-read-currently-playing", "user-read-playback-state", "user-modify-playback-state",
                         "playlist-modify-private", "app-remote-control"]
    static let playbackControlScope = "user-modify-playback-state"
    static let playlistScope = "playlist-modify-private"
    static let appRemoteScope = "app-remote-control"
    /// Search page size; Spotify allows 1…10.
    static let searchLimit = 10
    static let authorizeURL = URL(string: "https://accounts.spotify.com/authorize")!
    static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!
    static let apiBase = URL(string: "https://api.spotify.com/v1/")!
}

// MARK: - PKCE

struct PKCEPair: Equatable {
    let verifier: String
    let challenge: String
    let state: String

    /// RFC 7636: 64-character verifier from the unreserved alphabet, S256 challenge.
    static func generate() -> PKCEPair {
        let verifier = randomURLSafe(byteCount: 48)
        return PKCEPair(verifier: verifier, challenge: challenge(for: verifier), state: randomURLSafe(byteCount: 16))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func randomURLSafe(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        if SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) != errSecSuccess {
            bytes = (0..<byteCount).map { _ in UInt8.random(in: 0...255) }
        }
        return base64URL(Data(bytes))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Tokens

struct SpotifyTokens: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var scope: String

    func isExpired(at date: Date = .now) -> Bool { date.addingTimeInterval(60) >= expiresAt }
}

enum SpotifyError: Error, LocalizedError, Equatable {
    case notConfigured
    case cancelled
    case stateMismatch
    case authorizationDenied(String)
    case notAuthorized
    /// 403 in Development Mode: the account is not on the app's user list.
    case userNotAllowlisted
    case rateLimited(retryAfter: TimeInterval)
    case server(Int)
    case invalidResponse
    /// Playback control needs Spotify Premium.
    case premiumRequired
    /// Nothing is open in Spotify on any device.
    case noActiveDevice
    /// Connected before playback control was requested: connect again.
    case missingPlaybackScope
    /// Connected before playlist access was requested: connect again.
    case missingPlaylistScope
    /// The app's Spotify quota is used up for now. Don't retry automatically.
    case quotaExceeded(retryAfter: TimeInterval)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Spotify isn't set up in this build yet."
        case .cancelled: return "Spotify sign-in was cancelled."
        case .stateMismatch: return "Spotify sign-in could not be verified. Please try again."
        case .authorizationDenied(let reason): return "Spotify didn't allow access (\(reason))."
        case .notAuthorized: return "Your Spotify session expired. Connect again."
        case .userNotAllowlisted:
            return "This Spotify account isn't on the app's tester list yet. While the app is in Spotify Development Mode, the owner must add each account (up to 5) in the Spotify Developer Dashboard."
        case .rateLimited: return "Spotify asked us to slow down. Trying again shortly."
        case .server(let code): return "Spotify is unavailable right now (\(code))."
        case .invalidResponse: return "Spotify sent something we didn't understand."
        case .premiumRequired: return "Listening along needs Spotify Premium."
        case .noActiveDevice: return "Open Spotify and play anything for a second, then try again: Spotify needs an active device."
        case .missingPlaybackScope: return "Reconnect Spotify once to allow listening along."
        case .missingPlaylistScope: return "Reconnect Spotify once to allow making playlists."
        case .quotaExceeded: return "This test app has used up its Spotify allowance for now. Music updates pause for a while; try again later."
        }
    }
}

// MARK: - Auth

struct SpotifyAuth {
    var clientID: String
    var session: URLSession = .shared

    func authorizationURL(pkce: PKCEPair) -> URL {
        var c = URLComponents(url: SpotifyConfig.authorizeURL, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: SpotifyConfig.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "scope", value: SpotifyConfig.scopes.joined(separator: " ")),
        ]
        return c.url!
    }

    /// Validates the callback and returns the authorization code.
    static func code(from callback: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            throw error == "access_denied" ? SpotifyError.cancelled : SpotifyError.authorizationDenied(error)
        }
        guard value("state") == expectedState else { throw SpotifyError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw SpotifyError.invalidResponse }
        return code
    }

    func exchange(code: String, verifier: String) async throws -> SpotifyTokens {
        try await tokenRequest([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": SpotifyConfig.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ], previousRefreshToken: nil)
    }

    func refresh(_ tokens: SpotifyTokens) async throws -> SpotifyTokens {
        try await tokenRequest([
            "grant_type": "refresh_token",
            "refresh_token": tokens.refreshToken,
            "client_id": clientID,
        ], previousRefreshToken: tokens.refreshToken)
    }

    private func tokenRequest(_ form: [String: String], previousRefreshToken: String?) async throws -> SpotifyTokens {
        var request = URLRequest(url: SpotifyConfig.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(form).data(using: .utf8)
        let grant = form["grant_type"] ?? "?"
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        SpotifyLog.shared.add("auth", "POST /api/token (\(grant)) → \(http.statusCode)")
        if http.statusCode == 400 || http.statusCode == 401 {
            // invalid_grant: the refresh token was revoked or expired. Only the
            // error code is logged, never the body's other fields.
            struct Err: Decodable { let error: String? }
            let reason = (try? JSONDecoder().decode(Err.self, from: data))?.error ?? "unknown"
            SpotifyLog.shared.add("auth", "token error: \(reason)")
            throw SpotifyError.notAuthorized
        }
        guard http.statusCode == 200 else { throw SpotifyError.server(http.statusCode) }
        return try Self.parseTokens(data, previousRefreshToken: previousRefreshToken)
    }

    static func parseTokens(_ data: Data, previousRefreshToken: String?, now: Date = .now) throws -> SpotifyTokens {
        struct Raw: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Double
            let scope: String?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw SpotifyError.invalidResponse }
        // Spotify may rotate the refresh token; keep the old one if it doesn't.
        guard let refresh = raw.refresh_token ?? previousRefreshToken else { throw SpotifyError.invalidResponse }
        return SpotifyTokens(accessToken: raw.access_token, refreshToken: refresh,
                             expiresAt: now.addingTimeInterval(raw.expires_in), scope: raw.scope ?? "")
    }

    static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }
}

// MARK: - API

struct SpotifyAPI {
    var session: URLSession = .shared

    struct Profile: Decodable, Equatable {
        let id: String
        let display_name: String?
    }

    func me(accessToken: String) async throws -> Profile {
        let data = try await get("me", accessToken: accessToken)
        guard let data, let profile = try? JSONDecoder().decode(Profile.self, from: data) else { throw SpotifyError.invalidResponse }
        return profile
    }

    /// What is playing plus where it is playing from (album, playlist…).
    struct NowPlaying: Equatable {
        var snapshot: PlaybackSnapshot
        /// e.g. spotify:playlist:… when playing from a playlist; nil otherwise.
        var contextURI: String?
        var contextType: String?
    }

    /// nil when nothing is playing (HTTP 204).
    func currentlyPlaying(accessToken: String, now: Date = .now) async throws -> NowPlaying? {
        let data = try await get("me/player/currently-playing?additional_types=track", accessToken: accessToken)
        guard let data, !data.isEmpty else { return nil }
        let snapshot = try Self.parseCurrentlyPlaying(data, now: now)
        let context = Self.parseContext(data)
        return NowPlaying(snapshot: snapshot, contextURI: context?.uri, contextType: context?.type)
    }

    /// The `context` object of a currently-playing response, if any.
    static func parseContext(_ data: Data) -> (type: String?, uri: String)? {
        struct Context: Decodable { let type: String?; let uri: String? }
        struct Raw: Decodable { let context: Context? }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data), let uri = raw.context?.uri, !uri.isEmpty else { return nil }
        return (raw.context?.type, uri)
    }

    // MARK: Devices and playback

    struct Device: Decodable, Equatable, Identifiable {
        let id: String?
        let name: String
        let type: String
        let is_active: Bool
        let is_restricted: Bool?

        var identifier: String { id ?? name }
    }

    /// Devices with Spotify open (`GET /me/player/devices`, user-read-playback-state).
    func devices(accessToken: String) async throws -> [Device] {
        guard let data = try await get("me/player/devices", accessToken: accessToken) else { return [] }
        return try Self.parseDevices(data)
    }

    static func parseDevices(_ data: Data) throws -> [Device] {
        struct Raw: Decodable { let devices: [Device] }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw SpotifyError.invalidResponse }
        return raw.devices
    }

    /// Best device for a user-initiated play: the active one, else this
    /// iPhone (a Smartphone), else any other controllable device.
    static func pickDevice(_ devices: [Device]) -> Device? {
        let usable = devices.filter { $0.id != nil && $0.is_restricted != true }
        return usable.first(where: \.is_active)
            ?? usable.first { $0.type.lowercased() == "smartphone" }
            ?? usable.first
    }

    /// What a play request starts.
    enum PlayTarget: Equatable {
        /// One or more tracks (`spotify:track:…`), in order.
        case tracks([String], positionMs: Int = 0)
        /// An album or playlist (`spotify:playlist:…`), from the start.
        case context(String)

        /// The single URI App Remote / deep links can open.
        var primaryURI: String? {
            switch self {
            case .tracks(let uris, _): return uris.first
            case .context(let uri): return uri
            }
        }
    }

    /// Starts `trackID` at `positionMs` on the user's active Spotify device.
    func play(trackID: String, positionMs: Int, accessToken: String) async throws {
        try await play(.tracks(["spotify:track:\(trackID)"], positionMs: positionMs), deviceID: nil, accessToken: accessToken)
    }

    /// `PUT /me/player/play` (Premium, user-modify-playback-state). With a
    /// `deviceID`, Spotify transfers playback there first.
    func play(_ target: PlayTarget, deviceID: String?, accessToken: String) async throws {
        var path = "me/player/play"
        if let deviceID, let encoded = deviceID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            path += "?device_id=\(encoded)"
        }
        guard let url = URL(string: path, relativeTo: SpotifyConfig.apiBase) else { throw SpotifyError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.playBody(target)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        SpotifyLog.shared.add("api", "PUT /me/player/play \(Self.describe(target))\(deviceID == nil ? "" : " on a chosen device") → \(http.statusCode)")
        try Self.checkPlayResponse(status: http.statusCode, body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }

    static func describe(_ target: PlayTarget) -> String {
        switch target {
        case .tracks(let uris, _): return uris.count == 1 ? uris[0] : "\(uris.count) tracks"
        case .context(let uri): return uri
        }
    }

    static func playBody(_ target: PlayTarget) -> Data {
        let body: [String: Any]
        switch target {
        case .tracks(let uris, let positionMs):
            // Spotify accepts a bounded list; 100 is plenty for a gift.
            body = ["uris": Array(uris.prefix(100)), "position_ms": max(positionMs, 0)]
        case .context(let uri):
            body = ["context_uri": uri]
        }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// Parses `/me/player/currently-playing`. Podcasts, ads and local files
    /// without an ID come back as `track == nil`.
    static func parseCurrentlyPlaying(_ data: Data, now: Date = .now) throws -> PlaybackSnapshot {
        struct Raw: Decodable {
            let is_playing: Bool
            let progress_ms: Int?
            let currently_playing_type: String?
            let item: SpotifyTrackItem?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw SpotifyError.invalidResponse }
        var track: TrackInfo?
        if let item = raw.item, raw.currently_playing_type ?? "track" == "track" {
            track = item.trackInfo
        }
        return PlaybackSnapshot(track: track, isPlaying: raw.is_playing && track != nil,
                                progressMs: raw.progress_ms ?? 0, capturedAt: now, source: .spotify)
    }

    static func playBody(trackID: String, positionMs: Int) -> Data {
        playBody(.tracks(["spotify:track:\(trackID)"], positionMs: positionMs))
    }

    static func checkPlayResponse(status: Int, body: Data, retryAfter: String?) throws {
        switch status {
        case 200, 202, 204: return
        case 401: throw SpotifyError.notAuthorized
        case 404: throw SpotifyError.noActiveDevice
        case 403:
            let text = String(data: body, encoding: .utf8) ?? ""
            if text.contains("PREMIUM_REQUIRED") { throw SpotifyError.premiumRequired }
            if text.lowercased().contains("scope") { throw SpotifyError.missingPlaybackScope }
            throw SpotifyError.userNotAllowlisted
        case 429: throw rateLimitError(body: body, retryAfter: retryAfter)
        default: throw SpotifyError.server(status)
        }
    }

    /// 429: a quota error (stop) or a plain rate limit (wait Retry-After).
    static func rateLimitError(body: Data, retryAfter: String?) -> SpotifyError {
        let wait = max(Double(retryAfter?.trimmingCharacters(in: .whitespaces) ?? "") ?? 30, 5)
        struct Body: Decodable { struct E: Decodable { let reason: String? }; let error: E? }
        if let parsed = try? JSONDecoder().decode(Body.self, from: body), parsed.error?.reason == "QUOTA_EXCEEDED" {
            return .quotaExceeded(retryAfter: wait)
        }
        return .rateLimited(retryAfter: wait)
    }

    // MARK: Search and playlists (mixtapes)

    /// Track search, at most `SpotifyConfig.searchLimit` results.
    func searchTracks(_ query: String, accessToken: String) async throws -> [TrackInfo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var c = URLComponents()
        c.queryItems = [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "type", value: "track"),
                        URLQueryItem(name: "limit", value: String(SpotifyConfig.searchLimit))]
        let data = try await get("search?\(c.percentEncodedQuery ?? "")", accessToken: accessToken)
        guard let data else { return [] }
        return try Self.parseSearch(data)
    }

    static func parseSearch(_ data: Data) throws -> [TrackInfo] {
        struct Page: Decodable { let items: [SpotifyTrackItem?]? }
        struct Raw: Decodable { let tracks: Page? }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw SpotifyError.invalidResponse }
        return (raw.tracks?.items ?? []).compactMap { $0?.trackInfo }
    }

    struct CreatedPlaylist: Equatable {
        let id: String
        let url: URL
    }

    /// Creates a private playlist for the signed-in user and fills it.
    func createPlaylist(name: String, description: String, trackURIs: [String], accessToken: String) async throws -> CreatedPlaylist {
        let body = Self.playlistBody(name: name, description: description)
        let data = try await send("POST", "me/playlists", body: body, accessToken: accessToken, scopeError: .missingPlaylistScope)
        let playlist = try Self.parseCreatedPlaylist(data)
        for chunk in stride(from: 0, to: trackURIs.count, by: 100).map({ Array(trackURIs[$0..<min($0 + 100, trackURIs.count)]) }) {
            _ = try await send("POST", "playlists/\(playlist.id)/items", body: Self.itemsBody(uris: chunk),
                               accessToken: accessToken, scopeError: .missingPlaylistScope)
        }
        return playlist
    }

    static func playlistBody(name: String, description: String) -> Data {
        // Spotify rejects descriptions with line breaks; keep it short and on one line.
        let oneLine = description.replacingOccurrences(of: "\n", with: " ")
        let body: [String: Any] = ["name": String(name.prefix(100)), "description": String(oneLine.prefix(280)), "public": false]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    static func itemsBody(uris: [String]) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["uris": uris], options: [.sortedKeys])) ?? Data()
    }

    static func parseCreatedPlaylist(_ data: Data) throws -> CreatedPlaylist {
        struct External: Decodable { let spotify: String? }
        struct Raw: Decodable { let id: String; let external_urls: External? }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data),
              let url = raw.external_urls?.spotify.flatMap({ URL(string: $0) }) ?? URL(string: "https://open.spotify.com/playlist/\(raw.id)")
        else { throw SpotifyError.invalidResponse }
        return CreatedPlaylist(id: raw.id, url: url)
    }

    private func send(_ method: String, _ path: String, body: Data, accessToken: String, scopeError: SpotifyError) async throws -> Data {
        guard let url = URL(string: path, relativeTo: SpotifyConfig.apiBase) else { throw SpotifyError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        SpotifyLog.shared.add("api", "\(method) /\(path) → \(http.statusCode)")
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw SpotifyError.notAuthorized
        case 403:
            let text = (String(data: data, encoding: .utf8) ?? "").lowercased()
            throw text.contains("scope") ? scopeError : SpotifyError.userNotAllowlisted
        case 429: throw Self.rateLimitError(body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        default: throw SpotifyError.server(http.statusCode)
        }
    }

    private func get(_ path: String, accessToken: String) async throws -> Data? {
        guard let url = URL(string: path, relativeTo: SpotifyConfig.apiBase) else { throw SpotifyError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        if !(http.statusCode == 200 || http.statusCode == 204) {
            // Successful polls aren't logged (they'd flood the log); failures are.
            let endpoint = path.split(separator: "?").first.map(String.init) ?? path
            SpotifyLog.shared.add("api", "GET /\(endpoint) → \(http.statusCode)\(http.value(forHTTPHeaderField: "Retry-After").map { " Retry-After \($0)" } ?? "")")
        }
        switch http.statusCode {
        case 200: return data
        case 204: return nil
        case 401: throw SpotifyError.notAuthorized
        case 403: throw SpotifyError.userNotAllowlisted
        case 429:
            throw Self.rateLimitError(body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        default: throw SpotifyError.server(http.statusCode)
        }
    }
}

/// A track object as the Web API returns it (currently playing, search).
struct SpotifyTrackItem: Decodable {
    struct Image: Decodable { let url: String; let width: Int? }
    struct Artist: Decodable { let name: String }
    struct Album: Decodable { let name: String; let images: [Image]? }
    struct External: Decodable { let spotify: String? }

    let id: String?
    let name: String
    let duration_ms: Int
    let artists: [Artist]?
    let album: Album?
    let external_urls: External?

    /// nil for local files without an ID.
    var trackInfo: TrackInfo? {
        guard let id else { return nil }
        // Pick a ~300 px image: big enough for the screen, small for the widget.
        let images = (album?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        let art = images.first { ($0.width ?? 0) >= 280 } ?? images.last
        return TrackInfo(id: id, title: name,
                         artist: (artists ?? []).map(\.name).joined(separator: ", "),
                         album: album?.name ?? "",
                         artworkURL: art.flatMap { URL(string: $0.url) },
                         durationMs: max(duration_ms, 1),
                         spotifyURL: external_urls?.spotify.flatMap { URL(string: $0) } ?? URL(string: "https://open.spotify.com/track/\(id)"))
    }
}
