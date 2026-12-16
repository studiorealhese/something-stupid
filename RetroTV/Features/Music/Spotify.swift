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
enum SpotifyConfig {
    static let callbackScheme = "retrotv-spotify"
    static let redirectURI = "retrotv-spotify://callback"
    static let scopes = ["user-read-currently-playing", "user-read-playback-state", "user-modify-playback-state"]
    static let playbackControlScope = "user-modify-playback-state"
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
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        if http.statusCode == 400 || http.statusCode == 401 { throw SpotifyError.notAuthorized }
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

    /// nil when nothing is playing (HTTP 204).
    func currentlyPlaying(accessToken: String, now: Date = .now) async throws -> PlaybackSnapshot? {
        let data = try await get("me/player/currently-playing?additional_types=track", accessToken: accessToken)
        guard let data, !data.isEmpty else { return nil }
        return try Self.parseCurrentlyPlaying(data, now: now)
    }

    /// Parses `/me/player/currently-playing`. Podcasts, ads and local files
    /// without an ID come back as `track == nil`.
    static func parseCurrentlyPlaying(_ data: Data, now: Date = .now) throws -> PlaybackSnapshot {
        struct Image: Decodable { let url: String; let width: Int? }
        struct Artist: Decodable { let name: String }
        struct Album: Decodable { let name: String; let images: [Image]? }
        struct External: Decodable { let spotify: String? }
        struct Item: Decodable {
            let id: String?
            let name: String
            let duration_ms: Int
            let artists: [Artist]?
            let album: Album?
            let external_urls: External?
        }
        struct Raw: Decodable {
            let is_playing: Bool
            let progress_ms: Int?
            let currently_playing_type: String?
            let item: Item?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw SpotifyError.invalidResponse }
        var track: TrackInfo?
        if let item = raw.item, let id = item.id, raw.currently_playing_type ?? "track" == "track" {
            // Pick a ~300 px image: big enough for the screen, small for the widget.
            let images = (item.album?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
            let art = images.first { ($0.width ?? 0) >= 280 } ?? images.last
            track = TrackInfo(id: id, title: item.name,
                              artist: (item.artists ?? []).map(\.name).joined(separator: ", "),
                              album: item.album?.name ?? "",
                              artworkURL: art.flatMap { URL(string: $0.url) },
                              durationMs: max(item.duration_ms, 1),
                              spotifyURL: item.external_urls?.spotify.flatMap { URL(string: $0) } ?? URL(string: "https://open.spotify.com/track/\(id)"))
        }
        return PlaybackSnapshot(track: track, isPlaying: raw.is_playing && track != nil,
                                progressMs: raw.progress_ms ?? 0, capturedAt: now, source: .spotify)
    }

    /// Starts `trackID` at `positionMs` on the user's active Spotify device.
    func play(trackID: String, positionMs: Int, accessToken: String) async throws {
        guard let url = URL(string: "me/player/play", relativeTo: SpotifyConfig.apiBase) else { throw SpotifyError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.playBody(trackID: trackID, positionMs: positionMs)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        try Self.checkPlayResponse(status: http.statusCode, body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }

    static func playBody(trackID: String, positionMs: Int) -> Data {
        let body: [String: Any] = ["uris": ["spotify:track:\(trackID)"], "position_ms": max(positionMs, 0)]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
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
        case 429: throw SpotifyError.rateLimited(retryAfter: max(Double(retryAfter ?? "") ?? 30, 5))
        default: throw SpotifyError.server(status)
        }
    }

    private func get(_ path: String, accessToken: String) async throws -> Data? {
        guard let url = URL(string: path, relativeTo: SpotifyConfig.apiBase) else { throw SpotifyError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        switch http.statusCode {
        case 200: return data
        case 204: return nil
        case 401: throw SpotifyError.notAuthorized
        case 403: throw SpotifyError.userNotAllowlisted
        case 429:
            let retry = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
            throw SpotifyError.rateLimited(retryAfter: max(retry, 5))
        default: throw SpotifyError.server(http.statusCode)
        }
    }
}
