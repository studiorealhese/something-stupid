import Foundation
import UIKit
#if canImport(SpotifyiOS)
import SpotifyiOS
#endif

/// A player-state reading pushed by the Spotify app (App Remote).
struct RemotePlayerState: Equatable {
    var trackURI: String
    var title: String
    var artist: String
    var album: String
    var durationMs: Int
    var positionMs: Int
    var isPaused: Bool
    var contextURI: String?
    /// Ads, podcasts and episodes aren't songs; the TV ignores them.
    var isSong: Bool

    /// The 22-character ID of a `spotify:track:…` URI.
    var trackID: String? {
        let prefix = "spotify:track:"
        guard isSong, trackURI.hasPrefix(prefix) else { return nil }
        return String(trackURI.dropFirst(prefix.count))
    }
}

/// Thin wrapper round the Spotify iOS SDK's App Remote (official SDK,
/// https://github.com/spotify/ios-sdk). It talks to the Spotify app on this
/// iPhone; nothing is streamed through this app.
///
/// What it is used for:
/// • `authorizeAndPlay(uri:)`: after the user taps Play on a gift, wakes
///   the Spotify app and starts that song or playlist. This works even when
///   no Spotify device is active, which the Web API cannot do.
/// • `connect(accessToken:)`: while Spotify is running, subscribes to
///   player-state changes so track changes arrive instantly instead of by
///   polling. The Web API token works when it carries app-remote-control.
///
/// Limits (Spotify): the Spotify app must be installed; App Remote drops when
/// either app is backgrounded for long; on-demand playback of a chosen URI
/// needs Premium (Free accounts may get shuffle or a preview instead).
/// Callbacks arrive on the main thread.
final class SpotifyRemote: NSObject {
    /// Called on the main actor with every pushed player state.
    var onPlayerState: ((RemotePlayerState) -> Void)?
    /// Called on the main actor when the connection opens (true) or drops (false).
    var onConnectionChange: ((Bool) -> Void)?

    private(set) var isConnected = false
    private let log = SpotifyLog.shared

    #if canImport(SpotifyiOS)
    private lazy var appRemote: SPTAppRemote? = {
        guard AppConfig.isSpotifyConfigured, let redirect = URL(string: SpotifyConfig.redirectURI) else { return nil }
        let configuration = SPTConfiguration(clientID: AppConfig.spotifyClientID, redirectURL: redirect)
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.delegate = self
        return remote
    }()
    #endif

    /// True when this build includes the Spotify iOS SDK.
    static var isSDKAvailable: Bool {
        #if canImport(SpotifyiOS)
        return true
        #else
        return false
        #endif
    }

    /// The Spotify app is installed (needs `spotify` in LSApplicationQueriesSchemes).
    @MainActor
    static var isSpotifyInstalled: Bool {
        guard let url = URL(string: "spotify:") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    // MARK: Play a gift

    /// Opens the Spotify app and starts `uri` (a track, album or playlist).
    /// The first time, Spotify shows a one-off "allow Something Stupid to
    /// control playback" screen. Spotify then returns to this app through
    /// the redirect URI. Returns false when Spotify isn't installed or the
    /// SDK is missing.
    @MainActor
    func authorizeAndPlay(uri: String) async -> Bool {
        #if canImport(SpotifyiOS)
        guard let appRemote else {
            log.add("remote", "authorizeAndPlay skipped: Spotify not configured")
            return false
        }
        log.add("remote", "authorizeAndPlayURI \(uri)")
        return await withCheckedContinuation { continuation in
            appRemote.authorizeAndPlayURI(uri) { [log] spotifyInstalled in
                log.add("remote", "authorizeAndPlayURI → Spotify installed: \(spotifyInstalled)")
                continuation.resume(returning: spotifyInstalled)
            }
        }
        #else
        log.add("remote", "authorizeAndPlay skipped: SDK not in this build")
        return false
        #endif
    }

    /// Plays `uri` over an open App Remote connection (Spotify already running).
    @MainActor
    func play(uri: String) async throws {
        #if canImport(SpotifyiOS)
        guard let playerAPI = appRemote?.playerAPI, isConnected else { throw SpotifyError.noActiveDevice }
        log.add("remote", "playerAPI.play \(uri)")
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            playerAPI.play(uri, callback: { [log] _, error in
                if let error {
                    log.add("remote", "playerAPI.play failed: \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
        #else
        throw SpotifyError.noActiveDevice
        #endif
    }

    /// Handles `retrotv-spotify://callback…` from the Spotify app after
    /// `authorizeAndPlayURI`. Returns the App Remote token if one came back.
    @MainActor
    @discardableResult
    func handleCallback(_ url: URL) -> String? {
        #if canImport(SpotifyiOS)
        guard let appRemote, let parameters = appRemote.authorizationParameters(from: url) else {
            log.add("remote", "callback without App Remote parameters")
            return nil
        }
        if let token = parameters[SPTAppRemoteAccessTokenKey] {
            log.add("remote", "callback: Spotify authorised playback control")
            appRemote.connectionParameters.accessToken = token
            return token
        }
        if let error = parameters[SPTAppRemoteErrorDescriptionKey] {
            log.add("remote", "callback error: \(error)")
        }
        return nil
        #else
        return nil
        #endif
    }

    // MARK: Live player state

    /// Connects to the running Spotify app. Fails quietly (and the app keeps
    /// polling the Web API) when Spotify isn't running on this iPhone.
    @MainActor
    func connect(accessToken: String?) {
        #if canImport(SpotifyiOS)
        guard let appRemote, !appRemote.isConnected else { return }
        if let accessToken { appRemote.connectionParameters.accessToken = accessToken }
        guard appRemote.connectionParameters.accessToken != nil else { return }
        log.add("remote", "connecting to the Spotify app…")
        appRemote.connect()
        #endif
    }

    @MainActor
    func disconnect() {
        #if canImport(SpotifyiOS)
        guard let appRemote, appRemote.isConnected else { return }
        appRemote.disconnect()
        #endif
    }

    /// Forgets the App Remote token (Spotify disconnected in this app).
    @MainActor
    func reset() {
        disconnect()
        #if canImport(SpotifyiOS)
        appRemote?.connectionParameters.accessToken = nil
        #endif
    }

    private func setConnected(_ connected: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isConnected = connected
            self.onConnectionChange?(connected)
        }
    }

    private func deliver(_ state: RemotePlayerState) {
        DispatchQueue.main.async { [weak self] in self?.onPlayerState?(state) }
    }
}

#if canImport(SpotifyiOS)
extension SpotifyRemote: SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        log.add("remote", "connected to the Spotify app")
        setConnected(true)
        appRemote.playerAPI?.delegate = self
        appRemote.playerAPI?.subscribe(toPlayerState: { [log] _, error in
            if let error { log.add("remote", "subscribe failed: \(error.localizedDescription)") }
        })
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        log.add("remote", "connection failed (Spotify not running, or not authorised): \(error?.localizedDescription ?? "no detail")")
        setConnected(false)
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        log.add("remote", "disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
        setConnected(false)
    }

    func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let track = playerState.track
        let state = RemotePlayerState(
            trackURI: track.uri,
            title: track.name,
            artist: track.artist.name,
            album: track.album.name,
            durationMs: Int(track.duration),
            positionMs: playerState.playbackPosition,
            isPaused: playerState.isPaused,
            contextURI: playerState.contextURI.absoluteString.isEmpty ? nil : playerState.contextURI.absoluteString,
            isSong: !(track.isAdvertisement || track.isEpisode || track.isPodcast))
        deliver(state)
    }
}
#endif
