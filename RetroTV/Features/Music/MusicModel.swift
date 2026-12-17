import AuthenticationServices
import CoreGraphics
import Foundation
import ImageIO
import Observation
import SwiftUI

/// "My channel": the user's own listening, from Spotify or from demo tracks.
@MainActor
@Observable
final class MusicModel {
    enum Connection: Equatable {
        case notConfigured
        case disconnected
        case connecting
        case connected(displayName: String)
        case failed(String)
    }

    private(set) var connection: Connection
    /// Plays the fictional demo tracks when Spotify isn't connected. Labelled "Demo" everywhere.
    var demoMode: Bool {
        didSet {
            defaults.set(demoMode, forKey: Keys.demo)
            Task { await refreshNow() }
        }
    }
    private(set) var snapshot: PlaybackSnapshot?
    private(set) var lyrics: Lyrics?
    private(set) var lastError: String?

    /// Called whenever the track or play state changes.
    @ObservationIgnored var onChange: (() -> Void)?
    /// Called after every poll, changed or not (Same Frequency observations).
    @ObservationIgnored var onPoll: (() -> Void)?

    /// Diagnostics: last successful Spotify reading and rate-limit history.
    private(set) var lastPollAt: Date?
    private(set) var rateLimitCount = 0
    private(set) var lastRateLimit: (at: Date, retryAfter: TimeInterval, quota: Bool)?
    @ObservationIgnored private var consecutiveRateLimits = 0

    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let lyricsService = LyricsService()
    @ObservationIgnored private var tokens: SpotifyTokens?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pausedUntil: Date?
    @ObservationIgnored private let demoEpoch: Date

    private enum Keys {
        static let demo = "music.demoMode"
        static let tokens = "spotify.tokens"
        static let name = "spotify.displayName"
    }

    init(keychain: KeychainStore = .tokens, defaults: UserDefaults = .standard, demoEpoch: Date? = nil) {
        self.keychain = keychain
        self.defaults = defaults
        self.demoEpoch = demoEpoch ?? Date(timeIntervalSince1970: 1_765_000_000)
        self.demoMode = defaults.object(forKey: Keys.demo) as? Bool ?? true
        if !AppConfig.isSpotifyConfigured {
            connection = .notConfigured
        } else if let saved = keychain.load(SpotifyTokens.self, account: Keys.tokens) {
            tokens = saved
            connection = .connected(displayName: defaults.string(forKey: Keys.name) ?? "Spotify")
        } else {
            connection = .disconnected
        }
    }

    var isSpotifyConnected: Bool {
        if case .connected = connection { return true }
        return false
    }

    /// True when the screen should ask to connect (no Spotify, no demo).
    var needsConnection: Bool { !isSpotifyConnected && !demoMode }

    var isSimulated: Bool { snapshot?.source == .simulated }

    /// True when the saved Spotify session may start songs ("Listen along").
    var canControlPlayback: Bool {
        guard isSpotifyConnected, let tokens else { return false }
        return tokens.scope.split(separator: " ").contains { $0 == SpotifyConfig.playbackControlScope }
    }

    /// True when the saved session may create playlists (mixtapes).
    var canCreatePlaylists: Bool {
        guard isSpotifyConnected, let tokens else { return false }
        return tokens.scope.split(separator: " ").contains { $0 == SpotifyConfig.playlistScope }
    }

    /// Scopes Spotify actually granted (diagnostics).
    var grantedScopes: [String] { tokens?.scope.split(separator: " ").map(String.init).sorted() ?? [] }

    /// Spotify track search for mixtapes.
    func searchTracks(_ query: String) async throws -> [TrackInfo] {
        guard isSpotifyConnected else { throw SpotifyError.notAuthorized }
        let token = try await validAccessToken()
        do {
            return try await SpotifyAPI().searchTracks(query, accessToken: token)
        } catch {
            noteRateLimit(error)
            throw error
        }
    }

    /// Makes a private playlist in the signed-in account and returns its link.
    func createPlaylist(name: String, description: String, trackURIs: [String]) async throws -> URL {
        guard isSpotifyConnected else { throw SpotifyError.notAuthorized }
        guard canCreatePlaylists else { throw SpotifyError.missingPlaylistScope }
        let token = try await validAccessToken()
        do {
            return try await SpotifyAPI().createPlaylist(name: name, description: description, trackURIs: trackURIs, accessToken: token).url
        } catch {
            noteRateLimit(error)
            throw error
        }
    }

    private func noteRateLimit(_ error: Error) {
        switch error {
        case SpotifyError.rateLimited(let retry):
            rateLimitCount += 1
            lastRateLimit = (.now, retry, false)
        case SpotifyError.quotaExceeded(let retry):
            rateLimitCount += 1
            lastRateLimit = (.now, retry, true)
        default: break
        }
    }

    /// Seconds until the next poll: 5 s while playing, 10 s otherwise. Demo
    /// tracks need no network and refresh every second.
    var pollInterval: TimeInterval {
        guard isSpotifyConnected else { return 1 }
        return snapshot?.isPlaying == true ? 5 : 10
    }

    /// Plays `track` from `positionMs` on the user's active Spotify device.
    func play(_ track: TrackInfo, at positionMs: Int) async throws {
        guard isSpotifyConnected else { throw SpotifyError.notAuthorized }
        guard canControlPlayback else { throw SpotifyError.missingPlaybackScope }
        let token = try await validAccessToken()
        try await SpotifyAPI().play(trackID: track.id, positionMs: positionMs, accessToken: token)
        try? await Task.sleep(nanoseconds: 700_000_000)
        await refreshNow()
    }

    // MARK: Connect / disconnect

    func connect(using authSession: WebAuthenticationSession) async {
        guard AppConfig.isSpotifyConfigured else { connection = .notConfigured; return }
        let auth = SpotifyAuth(clientID: AppConfig.spotifyClientID)
        let pkce = PKCEPair.generate()
        connection = .connecting
        do {
            let callback = try await authSession.authenticate(using: auth.authorizationURL(pkce: pkce),
                                                              callbackURLScheme: SpotifyConfig.callbackScheme,
                                                              preferredBrowserSession: nil)
            let code = try SpotifyAuth.code(from: callback, expectedState: pkce.state)
            let newTokens = try await auth.exchange(code: code, verifier: pkce.verifier)
            store(newTokens)
            let profile = try? await SpotifyAPI().me(accessToken: newTokens.accessToken)
            let name = profile?.display_name ?? profile?.id ?? "Spotify"
            defaults.set(name, forKey: Keys.name)
            connection = .connected(displayName: name)
            lastError = nil
            await refreshNow()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            connection = .disconnected
        } catch SpotifyError.cancelled {
            connection = .disconnected
        } catch {
            connection = .failed(message(for: error))
        }
    }

    func disconnect() {
        tokens = nil
        keychain.remove(Keys.tokens)
        defaults.removeObject(forKey: Keys.name)
        connection = AppConfig.isSpotifyConfigured ? .disconnected : .notConfigured
        Task { await refreshNow() }
    }

    // MARK: Polling

    /// Polls while the app is in the foreground: every 5 s for Spotify
    /// (a gentle rate), every second for demo tracks (no network).
    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshNow()
                let interval = self?.pollInterval ?? 5
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refreshNow() async {
        let previous = snapshot
        if isSpotifyConnected {
            if let pausedUntil, pausedUntil > .now { return }
            do {
                let token = try await validAccessToken()
                let reading = try await SpotifyAPI().currentlyPlaying(accessToken: token)
                snapshot = reading.flatMap { $0.track == nil ? nil : $0 }
                lastError = nil
                lastPollAt = .now
                consecutiveRateLimits = 0
            } catch SpotifyError.rateLimited(let retry) {
                // Wait Retry-After; if Spotify keeps asking, back off harder (max 10 min).
                consecutiveRateLimits += 1
                let wait = Self.backoff(retryAfter: retry, consecutive: consecutiveRateLimits)
                pausedUntil = .now.addingTimeInterval(wait)
                noteRateLimit(SpotifyError.rateLimited(retryAfter: retry))
                lastError = SpotifyError.rateLimited(retryAfter: retry).errorDescription
            } catch SpotifyError.quotaExceeded(let retry) {
                // Quota: don't retry automatically. Pause for at least an hour.
                pausedUntil = .now.addingTimeInterval(max(retry, 3600))
                noteRateLimit(SpotifyError.quotaExceeded(retryAfter: retry))
                lastError = SpotifyError.quotaExceeded(retryAfter: retry).errorDescription
            } catch SpotifyError.notAuthorized {
                disconnectExpired()
            } catch {
                lastError = message(for: error)
            }
        } else if demoMode {
            snapshot = Self.demoSnapshot(at: .now, epoch: demoEpoch)
        } else {
            snapshot = nil
        }
        if snapshot?.track?.id != previous?.track?.id {
            await trackChanged()
            onChange?()
        } else if snapshot?.isPlaying != previous?.isPlaying || abs((snapshot?.progressMs ?? 0) - (previous?.progress(at: .now) ?? 0)) > 3000 {
            onChange?()
        }
        onPoll?()
    }

    /// Retry-After, doubled for each further 429 in a row, capped at 10 minutes.
    nonisolated static func backoff(retryAfter: TimeInterval, consecutive: Int) -> TimeInterval {
        let factor = pow(2, Double(max(consecutive - 1, 0)))
        return min(max(retryAfter, 5) * factor, 600)
    }

    private func validAccessToken() async throws -> String {
        guard var current = tokens else { throw SpotifyError.notAuthorized }
        if current.isExpired() {
            current = try await SpotifyAuth(clientID: AppConfig.spotifyClientID).refresh(current)
            store(current)
        }
        return current.accessToken
    }

    private func store(_ newTokens: SpotifyTokens) {
        tokens = newTokens
        keychain.save(newTokens, account: Keys.tokens)
    }

    private func disconnectExpired() {
        tokens = nil
        keychain.remove(Keys.tokens)
        connection = .failed(SpotifyError.notAuthorized.errorDescription ?? "Session expired")
        snapshot = nil
    }

    private func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Couldn't reach Spotify. Check your connection."
    }

    // MARK: Track change: lyrics

    private func trackChanged() async {
        guard let track = snapshot?.track else {
            lyrics = nil
            return
        }
        let found = await lyricsService.lyrics(for: track)
        if snapshot?.track?.id == track.id { lyrics = found }
    }

    /// Lyrics for any track (used for friends' channels too).
    func lyrics(for track: TrackInfo) async -> Lyrics? {
        await lyricsService.lyrics(for: track)
    }

    // MARK: Demo

    /// The demo "radio": tracks loop forever from a fixed epoch, so the app and
    /// a demo friend agree on what is playing.
    static func demoSnapshot(at date: Date, epoch: Date, offsetSeconds: TimeInterval = 0) -> PlaybackSnapshot {
        let total = DemoCatalog.tracks.reduce(0) { $0 + $1.durationMs }
        var ms = Int(((date.timeIntervalSince(epoch) + offsetSeconds) * 1000).rounded()) % max(total, 1)
        if ms < 0 { ms += total }
        for track in DemoCatalog.tracks {
            if ms < track.durationMs {
                return PlaybackSnapshot(track: track, isPlaying: true, progressMs: ms, capturedAt: date, source: .simulated)
            }
            ms -= track.durationMs
        }
        return PlaybackSnapshot(track: DemoCatalog.tracks[0], isPlaying: true, progressMs: 0, capturedAt: date, source: .simulated)
    }
}
