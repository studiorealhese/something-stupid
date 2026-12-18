import BackgroundTasks
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import UserNotifications
import WidgetKit

/// The app's single source of truth. Owns the feature models and keeps the
/// widget in step with them.
@MainActor
@Observable
final class AppModel {
    let router: AppRouter
    let television: TelevisionModel
    let customization: CustomizationModel
    let music: MusicModel
    let social: SocialModel
    /// On-device Drop bookkeeping (discovered Drops, gifted stickers).
    let drops: DropKeeper

    private(set) var artworkImage: CGImage?
    private(set) var channelLyrics: Lyrics?
    var hasOnboarded: Bool {
        didSet { defaults.set(hasOnboarded, forKey: "app.hasOnboarded") }
    }
    /// Friend whose music my Spotify follows ("Listen along"), if any.
    private(set) var listeningAlongWith: String?
    private(set) var listenAlongMessage: String?
    /// Same Frequency: who I'm confirmed to be listening with right now.
    private(set) var sameFrequency = SameFrequencyDetector()
    var sameFrequencySettings: SameFrequencySettings {
        didSet {
            sameFrequencySettings.save(to: defaults)
            if !sameFrequencySettings.detectionEnabled { sameFrequency.reset() }
            updatePolling()
            syncWidget(renderSnapshots: false)
        }
    }
    /// Diagnostics: a stamp shown on the widget for two minutes.
    var widgetPing: Date? {
        didSet { syncWidget(renderSnapshots: false) }
    }
    /// Banner shown on the home screen when a Same Frequency session starts.
    var sameFrequencyBanner: SameFrequencyBanner?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let widgetSync: WidgetSync
    @ObservationIgnored private let artwork: ArtworkCache
    @ObservationIgnored private var contentTrackID: String?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var listenAlongTask: Task<Void, Never>?
    @ObservationIgnored private var lastListenAlongPlay: Date = .distantPast
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var lastAlert: [String: Date] = [:]
    /// No second alert for the same friend within this time.
    static let alertCooldown: TimeInterval = 20 * 60

    static let refreshTaskID = "com.studiorealhese.retrotv.refresh"

    init(defaults: UserDefaults, fileStore: JSONFileStore, backend: SocialBackend, widgetStore: SharedWidgetStore = .live()) {
        self.defaults = defaults
        router = AppRouter()
        television = TelevisionModel(defaults: defaults)
        customization = CustomizationModel(store: fileStore)
        music = MusicModel(defaults: defaults)
        social = SocialModel(backend: backend, defaults: defaults, fileStore: fileStore)
        drops = DropKeeper(defaults: defaults)
        widgetSync = WidgetSync(store: widgetStore)
        artwork = ArtworkCache(store: widgetStore)
        hasOnboarded = defaults.bool(forKey: "app.hasOnboarded")
        sameFrequencySettings = SameFrequencySettings.load(from: defaults)
        wire()
    }

    /// The configuration used on devices: Supabase when configured, else the on-device demo.
    static func live() -> AppModel {
        if AppConfig.isUITesting { return uiTesting() }
        let backend: SocialBackend
        if let url = AppConfig.supabaseURL, AppConfig.isBackendConfigured {
            backend = SupabaseBackend(baseURL: url, anonKey: AppConfig.supabaseAnonKey)
        } else {
            backend = LocalDemoBackend(store: .live)
        }
        return AppModel(defaults: .standard, fileStore: .live, backend: backend)
    }

    /// Clean, offline state for UI tests (fresh defaults, temporary files, demo backend).
    static func uiTesting() -> AppModel {
        let suite = "ui-tests"
        UserDefaults().removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let files = JSONFileStore.temporary()
        let model = AppModel(defaults: defaults, fileStore: files, backend: LocalDemoBackend(store: files))
        model.hasOnboarded = !ProcessInfo.processInfo.arguments.contains("-show-onboarding")
        return model
    }

    private func wire() {
        television.onDrawerOpened = { [weak self] drawer in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard let self, self.television.isOpen(drawer) else { return }
                self.router.present(.drawer(drawer))
            }
        }
        television.onKnobTurned = { [weak self] in self?.nextChannel() }
        television.onPowerChanged = { [weak self] in self?.syncWidget(renderSnapshots: true) }
        customization.onChange = { [weak self] needsSnapshot in
            guard let self else { return }
            self.syncWidget(renderSnapshots: needsSnapshot)
            Task { await self.channelContentChanged() }
        }
        music.onChange = { [weak self] in
            guard let self else { return }
            Task { await self.channelContentChanged() }
        }
        music.onPoll = { [weak self] in
            guard let self else { return }
            self.evaluateSameFrequency()
            Task { await self.social.publish(self.music.snapshot) }
        }
        social.onChange = { [weak self] in
            guard let self else { return }
            self.customization.pruneDecorations(owned: Set(self.social.allStickers.map(\.id)))
            self.evaluateSameFrequency()
            Task { await self.channelContentChanged() }
            self.syncWidget(renderSnapshots: false)
        }
    }

    // MARK: Lifecycle

    func start() async {
        guard !started else { return }
        started = true
        await social.restore()
        await music.refreshNow()
        await channelContentChanged()
        syncWidget(renderSnapshots: true)
        let customStickerFiles = social.customStickers.compactMap(\.customImageFileName)
        widgetSync.pruneMedia(keeping: customization.referencedMedia.union(customStickerFiles).union([artwork.fileName].compactMap { $0 }))
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active {
            music.startPolling()
            social.startPolling()
            Task { await social.refreshAll() }
        } else {
            if listeningAlongWith != nil { stopListeningAlong() }
            music.stopPolling()
            social.stopPolling()
            syncWidget(renderSnapshots: false)
            scheduleBackgroundRefresh()
        }
    }

    /// Opportunistic refresh while in the background (iOS decides when).
    func backgroundRefresh() async {
        await social.restore()
        await social.refreshAll()
        await music.refreshNow()
        await social.publish(music.snapshot)
        evaluateSameFrequency()
        await channelContentChanged()
        await social.notifyAboutNewItems()
        syncWidget(renderSnapshots: false)
        scheduleBackgroundRefresh()
    }

    func scheduleBackgroundRefresh() {
        guard !AppConfig.isUITesting else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func handle(_ url: URL) {
        if url.scheme == SpotifyConfig.callbackScheme {
            // The Spotify app returning after "play this gift" (App Remote).
            // Sign-in callbacks never arrive here: ASWebAuthenticationSession
            // catches those itself.
            music.handleSpotifyCallback(url)
            return
        }
        if url.scheme == "retrotv", url.host == "invite", let code = InviteLink.code(from: url.absoluteString) {
            social.pendingInviteCode = code
            router.present(.invitation(code))
            return
        }
        router.handle(url)
    }

    // MARK: Listen along

    /// Follows a friend: whenever their song or position drifts from mine,
    /// my Spotify jumps to it. Runs while the app is open. Needs Premium and
    /// an active Spotify device; it is not an official Jam.
    func startListeningAlong(with friendID: String) async {
        listenAlongMessage = nil
        guard music.isSpotifyConnected else { listenAlongMessage = "Connect Spotify first."; return }
        guard music.canControlPlayback else { listenAlongMessage = SpotifyError.missingPlaybackScope.errorDescription; return }
        listeningAlongWith = friendID
        updatePolling()
        customization.channelID = friendID
        await social.refreshAll()
        await followStep(force: true)
        guard listeningAlongWith == friendID else { return }
        listenAlongTask?.cancel()
        listenAlongTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4 * 1_000_000_000)
                await self?.followStep(force: false)
            }
        }
    }

    func stopListeningAlong(message: String? = nil) {
        listenAlongTask?.cancel()
        listenAlongTask = nil
        listeningAlongWith = nil
        updatePolling()
        listenAlongMessage = message
    }

    // MARK: Same Frequency

    /// Compares my latest listening with my friends' and updates the
    /// shared-listening state. Called after every Spotify poll and friends refresh.
    func evaluateSameFrequency(at date: Date = .now) {
        guard sameFrequencySettings.detectionEnabled else { return }
        let connected = Set(social.connections.map(\.friend.id))
        let friends = social.friendListening.filter { connected.contains($0.key) }
        let before = sameFrequency.confirmed
        let events = sameFrequency.observe(mine: music.snapshot, friends: friends, at: date)
        for event in events {
            if case .started(let id) = event { announce(friendID: id, at: date) }
        }
        updatePolling()
        if sameFrequency.confirmed != before { syncWidget(renderSnapshots: false) }
    }

    /// Faster friend refreshes and listening reports only while they matter.
    private func updatePolling() {
        if listeningAlongWith != nil || sameFrequency.hasCandidates {
            social.pollInterval = 5
        } else if sameFrequency.isActive {
            social.pollInterval = 10
        } else {
            social.pollInterval = 20
        }
        social.publishInterval = sameFrequency.isActive ? 8 : 30
    }

    private func announce(friendID: String, at date: Date) {
        guard sameFrequencySettings.alertsEnabled, let friend = social.friend(friendID) else { return }
        if let last = lastAlert[friendID], date.timeIntervalSince(last) < Self.alertCooldown { return }
        lastAlert[friendID] = date
        let title = "You + \(friend.displayName): \(sameFrequencySettings.displayLabel)"
        if isActive {
            sameFrequencyBanner = SameFrequencyBanner(text: title)
        } else {
            let song = music.snapshot?.track?.title
            Task {
                let center = UNUserNotificationCenter.current()
                let settings = await center.notificationSettings()
                guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = song.map { "You're both listening to “\($0)” right now." } ?? "You're listening to the same thing right now."
                try? await center.add(UNNotificationRequest(identifier: "same-frequency-\(friendID)", content: content, trigger: nil))
            }
        }
    }

    // MARK: Mixtapes

    /// Opens a received mixtape in Spotify as a private playlist in my own
    /// account (made once, then reused). Playback happens in Spotify.
    func playlistURL(for mixtape: Mixtape) async throws -> URL {
        let key = "mixtape.playlist.\(mixtape.id)"
        if let saved = defaults.string(forKey: key), let url = URL(string: saved) { return url }
        let uris = mixtape.spotifyTracks.map(\.uri)
        guard !uris.isEmpty else { throw SocialError.invalidMixtape("These are demo songs, so there's nothing to open in Spotify.") }
        let description = "A mixtape from \(mixtape.sender.displayName), made with Something Stupid."
        let url = try await music.createPlaylist(name: mixtape.title, description: description, trackURIs: uris)
        defaults.set(url.absoluteString, forKey: key)
        return url
    }

    /// Plays a received CD through Spotify after the recipient taps Play.
    /// • Single: the song.
    /// • Mixtape with a pasted playlist link: that playlist.
    /// • Mixtape of picked songs: a private playlist in my account when I
    ///   allowed playlists (made once, then reused), else the songs in order.
    func playGift(_ mixtape: Mixtape) async -> MusicModel.GiftPlayResult {
        let kind = mixtape.design.cdKind ?? .mixtape
        if kind == .single, let track = mixtape.spotifyTracks.first {
            return await music.playGift(.tracks([track.uri]), fallbackURL: track.openURL)
        }
        if let id = MixtapeDesign.playlistID(from: mixtape.design.playlistURL) {
            return await music.playGift(.context("spotify:playlist:\(id)"), fallbackURL: mixtape.design.playlistOpenURL)
        }
        let uris = mixtape.spotifyTracks.map(\.uri)
        guard !uris.isEmpty else { return .failed("These are demo songs, so they aren't on Spotify.") }
        if music.canCreatePlaylists, let url = try? await playlistURL(for: mixtape),
           let id = MixtapeDesign.playlistID(from: url.absoluteString) {
            return await music.playGift(.context("spotify:playlist:\(id)"), fallbackURL: url)
        }
        return await music.playGift(.tracks(uris), fallbackURL: mixtape.spotifyTracks.first?.openURL)
    }

    private func followStep(force: Bool) async {
        guard let id = listeningAlongWith else { return }
        let now = Date.now
        guard let theirs = social.friendListening[id], let track = theirs.track,
              !theirs.isStale(at: now, maxAge: ScreenStateBuilder.staleAfter) else {
            if force { stopListeningAlong(message: "They aren't playing anything right now.") }
            return
        }
        guard theirs.isPlaying else { return }
        if case .match = SameFrequencyDetector.compare(mine: music.snapshot, theirs: theirs, at: now) { return }
        guard force || now.timeIntervalSince(lastListenAlongPlay) > 10 else { return }
        lastListenAlongPlay = now
        do {
            try await music.play(track, at: theirs.progress(at: .now))
            listenAlongMessage = nil
        } catch {
            stopListeningAlong(message: (error as? LocalizedError)?.errorDescription ?? "Spotify didn't start the song.")
        }
    }

    // MARK: Channels and screen

    var screenBuilder: ScreenStateBuilder {
        ScreenStateBuilder(isPowerOn: television.isPowerOn, channelID: customization.channelID,
                           displayMode: customization.currentLook.style == .lyrics ? .lyrics : .song, myName: social.me?.displayName ?? "Me",
                           mySnapshot: music.snapshot, needsConnection: music.needsConnection,
                           connections: social.connections, friendListening: social.friendListening,
                           lyrics: channelLyrics, artworkFileName: artwork.fileName,
                           sameFrequency: sameFrequencySettings.detectionEnabled ? sameFrequency.confirmed : [:],
                           sameFrequencySettings: sameFrequencySettings,
                           clock: music.clock, lyricsOffsetMs: customization.lyricsOffsetMs)
    }

    var channels: [Channel] { screenBuilder.channels }

    var currentChannel: Channel {
        let builder = screenBuilder
        return builder.channels.first { $0.id == builder.resolvedChannelID } ?? builder.channels[0]
    }

    func selectChannel(_ id: String) {
        customization.channelID = id
    }

    func nextChannel() {
        let list = channels
        guard let index = list.firstIndex(where: { $0.id == currentChannel.id }) else { return }
        customization.channelID = list[(index + 1) % list.count].id
    }

    /// Loads lyrics and artwork for whatever the selected channel is playing.
    func channelContentChanged() async {
        let track = screenBuilder.channelSnapshot?.track
        if track?.id != contentTrackID {
            contentTrackID = track?.id
            channelLyrics = nil
            if let track {
                let found = await music.lyrics(for: track)
                if contentTrackID == track.id { channelLyrics = found }
            }
            if await artwork.load(for: track) { artworkImage = artwork.image }
        }
        syncWidget(renderSnapshots: false)
    }

    // MARK: Widget

    func syncWidget(renderSnapshots: Bool) {
        if renderSnapshots {
            widgetSync.renderSnapshots(appearance: customization.appearance, isPowerOn: television.isPowerOn)
        }
        let builder = screenBuilder
        let now = Date.now
        let timeline = builder.widgetTimeline(at: now)
        var state = WidgetState()
        state.mode = customization.widgetMode
        state.classicBackground = customization.classicBackground
        state.screen = builder.state(at: now)
        state.screenBackground = customization.screenBackground
        state.appearanceScreenColor = customization.appearance.screenColor
        state.lyricsStyle = customization.lyricsStyle
        state.lyricSchedule = timeline.schedule
        state.playbackEndsAt = timeline.endsAt
        state.unreadNotes = social.unreadNotes.count
        state.unopenedGifts = social.unopenedSurprises
        state.device = customization.appearance.device
        state.skin = customization.skin
        state.look = customization.currentLook
        state.squareSkin = customization.squareSkin
        state.squareLook = customization.look(for: customization.squareSkin)
        state.wideSkin = customization.wideSkin
        state.wideLook = customization.look(for: customization.wideSkin)
        state.content = screenContent(at: now)
        // No counts on the widget: Drops are a surprise until checked.
        state.unreadNotes = 0
        state.unopenedGifts = 0
        if let ping = widgetPing, Date.now.timeIntervalSince(ping) < 120 { state.diagnosticPing = ping }
        widgetSync.write(state)
    }
}

/// Writes the widget's files and asks WidgetKit to reload, coalescing bursts.
@MainActor
final class WidgetSync {
    let store: SharedWidgetStore
    private var lastWritten: WidgetState?
    private var reloadTask: Task<Void, Never>?
    private var revision = 0
    /// Render scale for the TV snapshots (canvas points → pixels).
    static let snapshotScale: CGFloat = 1.0

    init(store: SharedWidgetStore) {
        self.store = store
    }

    func renderSnapshots(appearance: TVAppearance, isPowerOn: Bool) {
        for size in TVWidgetSize.allCases {
            let region = DeviceGeometry.widget(appearance.device).widgetRegion(for: size)
            render(TVSnapshotView(part: .body, appearance: appearance, isPowerOn: isPowerOn, includesCabinet: size == .large),
                   layer: .body, region: region, size: size)
            if appearance.decorations.isEmpty {
                store.removeSnapshot(layer: .decor, size: size)
            } else {
                render(TVSnapshotView(part: .decorations, appearance: appearance, isPowerOn: isPowerOn),
                       layer: .decor, region: region, size: size)
            }
        }
        revision += 1
        lastWritten = nil
        scheduleReload()
    }

    private func render(_ view: TVSnapshotView, layer: SharedWidgetStore.SnapshotLayer, region r: CGRect, size: TVWidgetSize) {
        let renderer = ImageRenderer(content: view.frame(width: TVCanvasSpec.canvasSize.width, height: TVCanvasSpec.canvasSize.height))
        renderer.scale = Self.snapshotScale
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return }
        let s = Self.snapshotScale
        let crop = CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s).integral
        guard let part = image.cropping(to: crop), let png = SharedWidgetStore.pngData(part) else { return }
        try? store.saveSnapshot(png, layer: layer, size: size)
    }

    func write(_ state: WidgetState) {
        var state = state
        state.snapshotRevision = revision
        var comparable = state
        comparable.updatedAt = lastWritten?.updatedAt ?? state.updatedAt
        // Lyric schedules shift every second; only rewrite when something visible changed.
        comparable.lyricSchedule = lastWritten?.lyricSchedule ?? state.lyricSchedule
        comparable.playbackEndsAt = lastWritten?.playbackEndsAt ?? state.playbackEndsAt
        if let last = lastWritten, last == comparable,
           // Lyrics that arrived after the song (or went away) must reach the widget.
           last.lyricSchedule.isEmpty == state.lyricSchedule.isEmpty,
           abs((last.playbackEndsAt ?? .distantPast).timeIntervalSince(state.playbackEndsAt ?? .distantPast)) < 5 {
            return
        }
        do {
            try store.saveWidgetState(state)
            lastWritten = state
            scheduleReload()
        } catch {
            #if DEBUG
            print("WidgetSync: \(error)")
            #endif
        }
    }

    func pruneMedia(keeping names: Set<String>) {
        store.pruneMedia(keeping: names)
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            WidgetDiagnostics.recordReloadRequest(in: self.store)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
