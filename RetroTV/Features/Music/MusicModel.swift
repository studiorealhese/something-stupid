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
    private(set) var snapshot: PlaybackSnapshot? {
        didSet { if snapshot != oldValue { clock.ingest(snapshot) } }
    }
    /// Smooth local playback position for lyrics (see `PlaybackClock`). Fed by
    /// every Spotify reading: App Remote pushes, polls and demo playback.
    private(set) var clock = PlaybackClock()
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

    /// Where the current song plays from (spotify:playlist:…, album…), when Spotify says.
    private(set) var contextURI: String?
    /// Diagnostics: track changes seen this session, and how they were noticed.
    private(set) var trackChangeCount = 0
    private(set) var lastTrackChange: (at: Date, trackID: String?, via: String)?
    /// True while App Remote is connected to the Spotify app (live updates).
    private(set) var isRemoteConnected = false
    @ObservationIgnored let remote = SpotifyRemote()
    @ObservationIgnored private var lastRemoteTrackAt: Date?
    @ObservationIgnored private var artworkFillTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<SpotifyTokens, Error>?
    @ObservationIgnored private let log = SpotifyLog.shared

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
        remote.onPlayerState = { [weak self] state in
            Task { @MainActor in await self?.applyRemote(state) }
        }
        remote.onConnectionChange = { [weak self] connected in
            Task { @MainActor in
                guard let self else { return }
                let wasConnected = self.isRemoteConnected
                self.isRemoteConnected = connected
                // Back to normal polling straight away when live updates stop.
                if wasConnected && !connected { self.restartPollingIfRunning() }
            }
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

    /// True when the saved session may connect to the Spotify app (live updates).
    var canUseAppRemote: Bool {
        guard isSpotifyConnected, let tokens else { return false }
        return tokens.scope.split(separator: " ").contains { $0 == SpotifyConfig.appRemoteScope }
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

    /// Seconds until the next poll: 2 s while playing, 6 s otherwise. While
    /// the Spotify app pushes live updates (App Remote) polling is only a
    /// 30 s safety net, which saves most of the Web API quota. Demo tracks
    /// need no network and refresh every second.
    var pollInterval: TimeInterval {
        guard isSpotifyConnected else { return 1 }
        if isRemoteConnected { return 30 }
        // Without live updates, check often while playing so a pause, skip or
        // seek made in Spotify reaches the lyrics within ~2 s (the local clock
        // keeps lines moving smoothly in between). Only while the app is open.
        return snapshot?.isPlaying == true ? 2 : 6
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

    // MARK: Gifts: user-initiated playback

    enum GiftPlayResult: Equatable {
        /// Spotify started it; the user stays in this app.
        case playing(device: String)
        /// The Spotify app was opened and asked to play it.
        case handedToSpotify
        /// Open this link: Spotify shows the song or playlist, the user taps play.
        case openLink(URL, note: String?)
        case failed(String)
    }

    /// Starts a gift after the recipient taps Play. Tries, in order:
    /// 1. App Remote, when the Spotify app on this iPhone is already connected;
    /// 2. the Web API on an available Spotify device (Premium);
    /// 3. App Remote's authorizeAndPlayURI, which opens Spotify and plays;
    /// 4. a plain link that opens the item in Spotify.
    /// Only ever called from an explicit tap. No audio passes through this app.
    func playGift(_ target: SpotifyAPI.PlayTarget, fallbackURL: URL?) async -> GiftPlayResult {
        log.add("gift", "play requested: \(SpotifyAPI.describe(target)) · connected \(isSpotifyConnected) · control scope \(canControlPlayback) · remote \(isRemoteConnected)")
        var note: String?

        if isSpotifyConnected && canControlPlayback {
            // 1. Spotify is running here and talking to us: play directly.
            if isRemoteConnected, let uri = target.primaryURI, Self.isSingleURI(target) {
                do {
                    try await remote.play(uri: uri)
                    log.add("gift", "playing via App Remote")
                    return .playing(device: "this iPhone")
                } catch {
                    log.add("gift", "App Remote play failed, trying Web API")
                }
            }
            // 2. Web API on the active (or any available) device.
            do {
                let token = try await validAccessToken()
                let api = SpotifyAPI()
                let devices = try await api.devices(accessToken: token)
                log.add("gift", "devices: \(devices.isEmpty ? "none" : devices.map { "\($0.type)\($0.is_active ? "*" : "")" }.joined(separator: ", "))")
                if let device = SpotifyAPI.pickDevice(devices) {
                    try await api.play(target, deviceID: device.is_active ? nil : device.id, accessToken: token)
                    log.add("gift", "playing via Web API on a \(device.type)")
                    scheduleRefresh(after: 1.2)
                    return .playing(device: device.name)
                }
                log.add("gift", "no Spotify device open; waking the Spotify app")
            } catch SpotifyError.premiumRequired {
                log.add("gift", "Premium required for remote playback; opening in Spotify instead")
                note = "Starting a chosen song from another app needs Spotify Premium, so it's open in Spotify for you to press play."
                if let fallbackURL { return .openLink(fallbackURL, note: note) }
            } catch {
                noteRateLimit(error)
                log.add("gift", "Web API play failed: \(error)")
                note = (error as? LocalizedError)?.errorDescription
            }
        }

        // 3. Open Spotify on this iPhone and play (works without our sign-in).
        if SpotifyRemote.isSDKAvailable, AppConfig.isSpotifyConfigured, SpotifyRemote.isSpotifyInstalled, let uri = target.primaryURI {
            if await remote.authorizeAndPlay(uri: uri) {
                return .handedToSpotify
            }
        }

        // 4. Plain link (Spotify app if installed, otherwise the web player / App Store).
        if let fallbackURL {
            log.add("gift", "opening link fallback")
            if !SpotifyRemote.isSpotifyInstalled {
                note = note ?? "Spotify isn't installed on this iPhone, so this opens on the web."
            }
            return .openLink(fallbackURL, note: note)
        }
        return .failed(note ?? "Spotify couldn't start this gift.")
    }

    /// App Remote and deep links take one URI; a multi-song list doesn't fit.
    private static func isSingleURI(_ target: SpotifyAPI.PlayTarget) -> Bool {
        if case .tracks(let uris, _) = target { return uris.count == 1 }
        return true
    }

    /// Lists the user's Spotify devices (diagnostics).
    func listDevices() async throws -> [SpotifyAPI.Device] {
        guard isSpotifyConnected else { throw SpotifyError.notAuthorized }
        let devices = try await SpotifyAPI().devices(accessToken: try await validAccessToken())
        log.add("diag", "devices: \(devices.isEmpty ? "none" : devices.map { "\($0.type)\($0.is_active ? "*" : "")" }.joined(separator: ", "))")
        return devices
    }

    private func scheduleRefresh(after seconds: Double) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            await self?.refreshNow()
        }
    }

    // MARK: App Remote (live player state)

    /// Handles `retrotv-spotify://…` sent back by the Spotify app.
    func handleSpotifyCallback(_ url: URL) {
        if remote.handleCallback(url) != nil {
            // Spotify is now running and playing: listen for live changes.
            remote.connect(accessToken: nil)
        }
    }

    /// Connects to the Spotify app for live updates when it's running.
    func connectRemoteIfPossible() {
        guard isSpotifyConnected, canUseAppRemote, SpotifyRemote.isSDKAvailable, SpotifyRemote.isSpotifyInstalled,
              !remote.isConnected else { return }
        Task {
            guard let token = try? await validAccessToken() else { return }
            remote.connect(accessToken: token)
        }
    }

    /// A pushed player state: update the screen at once; fetch artwork after.
    private func applyRemote(_ state: RemotePlayerState) async {
        guard isSpotifyConnected else { return }
        let previous = snapshot
        contextURI = state.contextURI
        guard let id = state.trackID else {
            // Ad, podcast or episode: nothing for the TV to show.
            if previous != nil {
                snapshot = nil
                await trackChanged()
                onChange?()
            }
            onPoll?()
            return
        }
        if var current = previous, current.track?.id == id {
            current.isPlaying = !state.isPaused
            current.progressMs = state.positionMs
            current.capturedAt = .now
            let changedPlayState = current.isPlaying != previous?.isPlaying
            snapshot = current
            if changedPlayState { log.add("remote", state.isPaused ? "paused" : "playing") }
            onChange?()
        } else {
            let track = TrackInfo(id: id, title: state.title, artist: state.artist, album: state.album, artworkURL: nil,
                                  durationMs: max(state.durationMs, 1), spotifyURL: URL(string: "https://open.spotify.com/track/\(id)"))
            snapshot = PlaybackSnapshot(track: track, isPlaying: !state.isPaused, progressMs: state.positionMs,
                                        capturedAt: .now, source: .spotify)
            lastRemoteTrackAt = .now
            noteTrackChange(id, via: "App Remote")
            await trackChanged()
            onChange?()
            // One Web API call fills in artwork and the open.spotify.com link.
            artworkFillTask?.cancel()
            artworkFillTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                await self?.refreshNow()
            }
        }
        onPoll?()
    }

    private func noteTrackChange(_ id: String?, via source: String) {
        trackChangeCount += 1
        lastTrackChange = (.now, id, source)
        log.add("track", "now \(id.map { "spotify:track:\($0)" } ?? "nothing") (seen via \(source))")
    }

    // MARK: Connect / disconnect

    func connect(using authSession: WebAuthenticationSession) async {
        guard AppConfig.isSpotifyConfigured else { connection = .notConfigured; return }
        let auth = SpotifyAuth(clientID: AppConfig.spotifyClientID)
        let pkce = PKCEPair.generate()
        connection = .connecting
        log.add("auth", "connect: opening Spotify sign-in (PKCE, scopes: \(SpotifyConfig.scopes.joined(separator: " ")))")
        do {
            let callback = try await authSession.authenticate(using: auth.authorizationURL(pkce: pkce),
                                                              callbackURLScheme: SpotifyConfig.callbackScheme,
                                                              preferredBrowserSession: nil)
            let code = try SpotifyAuth.code(from: callback, expectedState: pkce.state)
            let newTokens = try await auth.exchange(code: code, verifier: pkce.verifier)
            store(newTokens)
            log.add("auth", "connected · granted: \(newTokens.scope) · token valid until \(newTokens.expiresAt.formatted(date: .omitted, time: .standard))")
            let profile = try? await SpotifyAPI().me(accessToken: newTokens.accessToken)
            let name = profile?.display_name ?? profile?.id ?? "Spotify"
            defaults.set(name, forKey: Keys.name)
            connection = .connected(displayName: name)
            lastError = nil
            await refreshNow()
            connectRemoteIfPossible()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            log.add("auth", "connect cancelled by user")
            connection = .disconnected
        } catch SpotifyError.cancelled {
            log.add("auth", "connect: user declined on Spotify's page")
            connection = .disconnected
        } catch {
            log.add("auth", "connect failed: \(error)")
            connection = .failed(message(for: error))
        }
    }

    func disconnect() {
        log.add("auth", "disconnected by user: tokens removed from the Keychain")
        tokens = nil
        keychain.remove(Keys.tokens)
        defaults.removeObject(forKey: Keys.name)
        remote.reset()
        contextURI = nil
        connection = AppConfig.isSpotifyConfigured ? .disconnected : .notConfigured
        Task { await refreshNow() }
    }

    // MARK: Polling

    /// Polls while the app is in the foreground: every 5 s for Spotify
    /// (a gentle rate), every second for demo tracks (no network).
    func startPolling() {
        connectRemoteIfPossible()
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
        // App Remote doesn't survive the background; reconnect when active.
        remote.disconnect()
    }

    /// Restarts the poll loop at once (e.g. App Remote dropped while the loop
    /// was sleeping its 30 s safety interval).
    private func restartPollingIfRunning() {
        guard pollTask != nil else { return }
        pollTask?.cancel()
        pollTask = nil
        startPolling()
    }

    func refreshNow() async {
        let previous = snapshot
        if isSpotifyConnected {
            if let pausedUntil, pausedUntil > .now { return }
            do {
                let token = try await validAccessToken()
                let reading = try await SpotifyAPI().currentlyPlaying(accessToken: token)
                let fresh = reading.flatMap { $0.snapshot.track == nil ? nil : $0.snapshot }
                if isRemoteConnected, let at = lastRemoteTrackAt, Date.now.timeIntervalSince(at) < 10,
                   fresh?.track?.id != previous?.track?.id {
                    // The Spotify app just pushed a newer song; the Web API
                    // can lag a second or two. Keep the pushed reading.
                    log.add("poll", "Web API still reports the previous song; keeping the App Remote reading")
                } else {
                    snapshot = fresh
                    contextURI = reading?.contextURI
                }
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
            if snapshot?.source == .spotify || previous?.source == .spotify {
                noteTrackChange(snapshot?.track?.id, via: "Web API poll")
            }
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
            // Single flight: Spotify may rotate the refresh token, so two
            // parallel refreshes could make the second one fail (invalid_grant).
            if let inFlight = refreshTask {
                current = try await inFlight.value
            } else {
                log.add("auth", "access token expired; refreshing")
                let expired = current
                let task = Task { try await SpotifyAuth(clientID: AppConfig.spotifyClientID).refresh(expired) }
                refreshTask = task
                defer { refreshTask = nil }
                current = try await task.value
                store(current)
            }
        }
        return current.accessToken
    }

    private func store(_ newTokens: SpotifyTokens) {
        tokens = newTokens
        keychain.save(newTokens, account: Keys.tokens)
    }

    private func disconnectExpired() {
        log.add("auth", "session expired or revoked (refresh refused): asking the user to connect again")
        remote.reset()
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
