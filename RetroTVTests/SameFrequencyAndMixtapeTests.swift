import XCTest
@testable import RetroTV

// MARK: - Same Frequency detection accuracy

final class SameFrequencyDetectorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let songA = TrackInfo(id: "song-a", title: "A", artist: "X", album: "", artworkURL: nil, durationMs: 200_000, spotifyURL: nil)
    private let songB = TrackInfo(id: "song-b", title: "B", artist: "X", album: "", artworkURL: nil, durationMs: 180_000, spotifyURL: nil)

    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    /// A reading taken at `taken` seconds, when the song was at `positionMs`.
    private func snap(_ track: TrackInfo, positionMs: Int, taken: Double, playing: Bool = true) -> PlaybackSnapshot {
        PlaybackSnapshot(track: track, isPlaying: playing, progressMs: positionMs, capturedAt: at(taken), source: .spotify)
    }

    /// My fresh reading at time t (song started at t = -30 s).
    private func mine(_ t: Double, track: TrackInfo? = nil) -> PlaybackSnapshot {
        snap(track ?? songA, positionMs: Int((30 + t) * 1000), taken: t)
    }

    /// A friend's report made at time r, `behindMs` behind me.
    private func theirs(reportedAt r: Double, behindMs: Int = 1_500, track: TrackInfo? = nil, playing: Bool = true) -> PlaybackSnapshot {
        snap(track ?? songA, positionMs: Int((30 + r) * 1000) - behindMs, taken: r, playing: playing)
    }

    /// Runs observations every 4 s from `from` to `to`, with the friend
    /// reporting every `reportEvery` seconds. Returns events with their time.
    private func run(_ d: inout SameFrequencyDetector, from: Double, to: Double, reportEvery: Double = 8,
                     behindMs: Int = 1_500) -> [(Double, SameFrequencyEvent)] {
        var out: [(Double, SameFrequencyEvent)] = []
        var t = from
        while t <= to {
            let report = (t / reportEvery).rounded(.down) * reportEvery
            for e in d.observe(mine: mine(t), friends: ["j": theirs(reportedAt: report, behindMs: behindMs)], at: at(t)) {
                out.append((t, e))
            }
            t += 4
        }
        return out
    }

    func testFiveSecondTolerance() {
        let me = mine(0)
        XCTAssertTrue(SameFrequencyDetector.compare(mine: me, theirs: theirs(reportedAt: 0, behindMs: 4_900), at: at(0)).isMatch)
        XCTAssertEqual(SameFrequencyDetector.compare(mine: me, theirs: theirs(reportedAt: 0, behindMs: 5_100), at: at(0)),
                       .drift(differenceMs: 5_100))
        XCTAssertEqual(SameFrequencyDetector.compare(mine: me, theirs: theirs(reportedAt: 0, track: songB), at: at(0)), .differentTrack)
        XCTAssertEqual(SameFrequencyDetector.compare(mine: me, theirs: theirs(reportedAt: 0, playing: false), at: at(0)), .notPlaying)
        XCTAssertEqual(SameFrequencyDetector.compare(mine: nil, theirs: theirs(reportedAt: 0), at: at(0)), .noData)
    }

    func testPositionsAreEstimatedFromReportTime() {
        // Their report is 20 s old but playing normally: still 1.5 s apart now.
        let reading = SameFrequencyDetector.compare(mine: mine(20), theirs: theirs(reportedAt: 0), at: at(20))
        XCTAssertEqual(reading, .match(differenceMs: 1_500, trackID: "song-a"))
    }

    func testASingleReadingNeverConfirms() {
        var d = SameFrequencyDetector()
        XCTAssertTrue(d.observe(mine: mine(0), friends: ["j": theirs(reportedAt: 0)], at: at(0)).isEmpty)
        XCTAssertEqual(d.session(for: "j")?.confidence, .candidate)
        XCTAssertTrue(d.confirmed.isEmpty)
        XCTAssertTrue(d.hasCandidates)
    }

    func testConfirmsAfterRepeatedFreshObservations() {
        var d = SameFrequencyDetector()
        let events = run(&d, from: 0, to: 20)
        XCTAssertEqual(events.count, 1)
        // 4 observations (0, 4, 8, 12 s), 2 reports (0, 8 s), ≥ 10 s span → confirmed at 12 s.
        XCTAssertEqual(events.first?.0, 12)
        XCTAssertEqual(events.first?.1, .started(friendID: "j"))
        XCTAssertEqual(d.confirmed["j"], .confirmed)
        XCTAssertFalse(d.hasCandidates)
    }

    func testOneOldReportCannotConfirmOnItsOwn() {
        var d = SameFrequencyDetector()
        let report = theirs(reportedAt: 0)
        var t = 0.0
        while t <= 80 {
            XCTAssertTrue(d.observe(mine: mine(t), friends: ["j": report], at: at(t)).isEmpty, "t=\(t)")
            t += 4
        }
        XCTAssertNil(d.confirmed["j"], "the friend never reported again")
    }

    func testReadingsTooCloseTogetherCountOnce() {
        var d = SameFrequencyDetector()
        _ = d.observe(mine: mine(0), friends: ["j": theirs(reportedAt: 0)], at: at(0))
        _ = d.observe(mine: mine(1), friends: ["j": theirs(reportedAt: 1)], at: at(1))
        _ = d.observe(mine: mine(2), friends: ["j": theirs(reportedAt: 2)], at: at(2))
        XCTAssertEqual(d.session(for: "j")?.observations, 1)
    }

    func testDriftOutsideToleranceNeverStarts() {
        var d = SameFrequencyDetector()
        XCTAssertTrue(run(&d, from: 0, to: 60, behindMs: 6_000).isEmpty)
        XCTAssertNil(d.session(for: "j"))
    }

    func testCandidateDropsOnFirstDivergence() {
        var d = SameFrequencyDetector()
        _ = d.observe(mine: mine(0), friends: ["j": theirs(reportedAt: 0)], at: at(0))
        XCTAssertNotNil(d.session(for: "j"))
        let events = d.observe(mine: mine(4), friends: ["j": theirs(reportedAt: 4, behindMs: 20_000)], at: at(4))
        XCTAssertTrue(events.isEmpty, "candidates end silently")
        XCTAssertNil(d.session(for: "j"))
    }

    func testDivergenceEndsAConfirmedSessionAfterTwoMisses() {
        var d = SameFrequencyDetector()
        _ = run(&d, from: 0, to: 16)
        XCTAssertNotNil(d.confirmed["j"])
        // They jump to another spot in the song.
        XCTAssertTrue(d.observe(mine: mine(20), friends: ["j": theirs(reportedAt: 20, behindMs: 40_000)], at: at(20)).isEmpty,
                      "one miss is tolerated")
        XCTAssertNotNil(d.confirmed["j"])
        let events = d.observe(mine: mine(24), friends: ["j": theirs(reportedAt: 24, behindMs: 40_000)], at: at(24))
        XCTAssertEqual(events, [.ended(friendID: "j")])
        XCTAssertNil(d.session(for: "j"))
    }

    func testAMatchBetweenMissesKeepsTheSession() {
        var d = SameFrequencyDetector()
        _ = run(&d, from: 0, to: 16)
        _ = d.observe(mine: mine(20), friends: ["j": theirs(reportedAt: 20, behindMs: 40_000)], at: at(20))
        _ = d.observe(mine: mine(24), friends: ["j": theirs(reportedAt: 24)], at: at(24))
        XCTAssertEqual(d.session(for: "j")?.misses, 0)
        _ = d.observe(mine: mine(28), friends: ["j": theirs(reportedAt: 28, behindMs: 40_000)], at: at(28))
        XCTAssertNotNil(d.confirmed["j"])
    }

    func testPausingEndsTheSession() {
        var d = SameFrequencyDetector()
        _ = run(&d, from: 0, to: 16)
        _ = d.observe(mine: mine(20), friends: ["j": theirs(reportedAt: 20, playing: false)], at: at(20))
        let events = d.observe(mine: mine(24), friends: ["j": theirs(reportedAt: 24, playing: false)], at: at(24))
        XCTAssertEqual(events, [.ended(friendID: "j")])
    }

    func testSongChangeKeepsTheSessionAndRaisesConfidence() {
        var d = SameFrequencyDetector()
        // Song A ends at t = 170 s for me (started at -30 s, 200 s long).
        var t = 140.0
        while t <= 168 {
            let report = (t / 8).rounded(.down) * 8
            _ = d.observe(mine: mine(t), friends: ["j": theirs(reportedAt: report)], at: at(t))
            t += 4
        }
        XCTAssertEqual(d.confirmed["j"], .confirmed)
        // I'm on song B; their last report is still song A, 8 s old and almost over.
        let meOnB = snap(songB, positionMs: 2_000, taken: 172)
        let oldReport = theirs(reportedAt: 164)
        XCTAssertTrue(SameFrequencyDetector.isTrackChange(mine: meOnB, theirs: oldReport, at: at(172)))
        XCTAssertTrue(d.observe(mine: meOnB, friends: ["j": oldReport], at: at(172)).isEmpty)
        XCTAssertEqual(d.session(for: "j")?.misses, 0, "a song change isn't a divergence")
        // Their new report arrives: both on song B.
        let theirB = snap(songB, positionMs: 4_500, taken: 176)
        _ = d.observe(mine: snap(songB, positionMs: 6_000, taken: 176), friends: ["j": theirB], at: at(176))
        XCTAssertEqual(d.confirmed["j"], .strong)
        XCTAssertEqual(d.session(for: "j")?.trackIDs, ["song-a", "song-b"])
    }

    func testSwitchingToAnotherSongMidwayIsADivergence() {
        let me = mine(60)
        let they = snap(songB, positionMs: 50_000, taken: 60)
        XCTAssertFalse(SameFrequencyDetector.isTrackChange(mine: me, theirs: they, at: at(60)))
    }

    func testStaleReportsLoseTheSession() {
        var d = SameFrequencyDetector()
        _ = run(&d, from: 0, to: 16)
        let lastReport = theirs(reportedAt: 16)
        // They stop reporting (app closed, network, rate limit). Their last
        // report keeps matching while it's at most 60 s old (until t = 76);
        // 90 s after that last match the session ends.
        var ended: Double?
        var t = 20.0
        while t <= 220, ended == nil {
            if !d.observe(mine: mine(t), friends: ["j": lastReport], at: at(t)).isEmpty { ended = t }
            t += 4
        }
        XCTAssertNotNil(ended)
        XCTAssertGreaterThan(ended ?? 0, 16 + 60 + 90)
        XCTAssertLessThanOrEqual(ended ?? .infinity, 16 + 60 + 90 + 4)
    }

    func testMyOwnStaleReadingIsNotAnObservation() {
        // Spotify rate-limited me: my last reading is 40 s old.
        var d = SameFrequencyDetector()
        let old = mine(0)
        _ = d.observe(mine: old, friends: ["j": theirs(reportedAt: 40)], at: at(40))
        XCTAssertNil(d.session(for: "j"), "nothing is decided from my stale data")
    }

    func testSeveralFriendsAtOnce() {
        var d = SameFrequencyDetector()
        var t = 0.0
        while t <= 20 {
            let r = (t / 8).rounded(.down) * 8
            _ = d.observe(mine: mine(t), friends: [
                "alex": theirs(reportedAt: r, behindMs: 1_000),
                "jules": theirs(reportedAt: r, behindMs: 30_000),
                "sam": theirs(reportedAt: r, behindMs: 3_000),
            ], at: at(t))
            t += 4
        }
        XCTAssertEqual(Set(d.confirmedFriendIDs), ["alex", "sam"])
        XCTAssertNil(d.confirmed["jules"])
    }

    func testResetClearsEverything() {
        var d = SameFrequencyDetector()
        _ = run(&d, from: 0, to: 16)
        d.reset()
        XCTAssertFalse(d.isActive)
    }

    func testSettingsDecodeOldAndPartialData() throws {
        let partial = try JSONDecoder().decode(SameFrequencySettings.self, from: Data(#"{"alertsEnabled":false}"#.utf8))
        XCTAssertFalse(partial.alertsEnabled)
        XCTAssertTrue(partial.detectionEnabled)
        XCTAssertEqual(partial.displayLabel, "Same frequency ♡")
        var long = SameFrequencySettings()
        long.label = String(repeating: "x", count: 60)
        XCTAssertEqual(long.displayLabel.count, SameFrequencySettings.maxLabelLength)
        long.label = "   "
        XCTAssertEqual(long.displayLabel, "Same frequency ♡")
    }

    func testPublishingCadence() {
        let now = at(100)
        let a = mine(100)
        XCTAssertTrue(SocialModel.shouldPublish(a, after: nil, publishedAt: at(99), now: now, interval: 30), "started playing")
        XCTAssertFalse(SocialModel.shouldPublish(a, after: mine(90), publishedAt: at(90), now: now, interval: 30))
        XCTAssertTrue(SocialModel.shouldPublish(a, after: mine(60), publishedAt: at(60), now: now, interval: 30))
        XCTAssertTrue(SocialModel.shouldPublish(a, after: mine(90), publishedAt: at(90), now: now, interval: 8), "fast while matching")
        XCTAssertFalse(SocialModel.shouldPublish(a, after: mine(95), publishedAt: at(95), now: now, interval: 8))
        let seek = snap(songA, positionMs: 20_000, taken: 100)
        XCTAssertTrue(SocialModel.shouldPublish(seek, after: mine(95), publishedAt: at(95), now: now, interval: 30), "a seek is reported now")
        XCTAssertTrue(SocialModel.shouldPublish(mine(100, track: songB), after: mine(95), publishedAt: at(95), now: now, interval: 30))
    }
}

// MARK: - Spotify permissions and rate limits

final class SpotifyLimitsTests: XCTestCase {
    func testScopesCoverEveryFeature() {
        XCTAssertTrue(SpotifyConfig.scopes.contains("user-read-currently-playing"))
        XCTAssertTrue(SpotifyConfig.scopes.contains(SpotifyConfig.playbackControlScope))
        XCTAssertTrue(SpotifyConfig.scopes.contains(SpotifyConfig.playlistScope))
        XCTAssertFalse(SpotifyConfig.scopes.contains("playlist-modify-public"), "mixtape playlists are private")
        let url = SpotifyAuth(clientID: "id").authorizationURL(pkce: .generate()).absoluteString
        XCTAssertTrue(url.contains("playlist-modify-private"))
        XCTAssertLessThanOrEqual(SpotifyConfig.searchLimit, 10, "Spotify allows at most 10 search results per page")
    }

    func testQuotaAndRateLimitAreToldApart() {
        let quota = Data(#"{"error":{"status":429,"message":"Too many requests","reason":"QUOTA_EXCEEDED"}}"#.utf8)
        let plain = Data(#"{"error":{"status":429,"message":"Too many requests"}}"#.utf8)
        XCTAssertEqual(SpotifyAPI.rateLimitError(body: quota, retryAfter: "120"), .quotaExceeded(retryAfter: 120))
        XCTAssertEqual(SpotifyAPI.rateLimitError(body: plain, retryAfter: "30"), .rateLimited(retryAfter: 30))
        XCTAssertEqual(SpotifyAPI.rateLimitError(body: Data(), retryAfter: nil), .rateLimited(retryAfter: 30))
        XCTAssertEqual(SpotifyAPI.rateLimitError(body: Data(), retryAfter: "1"), .rateLimited(retryAfter: 5), "never faster than 5 s")
        XCTAssertThrowsError(try SpotifyAPI.checkPlayResponse(status: 429, body: quota, retryAfter: "60")) { error in
            XCTAssertEqual(error as? SpotifyError, .quotaExceeded(retryAfter: 60))
        }
    }

    func testBackoffDoublesAndIsCapped() {
        XCTAssertEqual(MusicModel.backoff(retryAfter: 10, consecutive: 1), 10)
        XCTAssertEqual(MusicModel.backoff(retryAfter: 10, consecutive: 2), 20)
        XCTAssertEqual(MusicModel.backoff(retryAfter: 10, consecutive: 3), 40)
        XCTAssertEqual(MusicModel.backoff(retryAfter: 400, consecutive: 3), 600)
        XCTAssertEqual(MusicModel.backoff(retryAfter: 0, consecutive: 1), 5)
    }

    func testParseSearchSkipsLocalFilesAndNulls() throws {
        let json = """
        {"tracks":{"items":[
          {"id":"0123456789abcdefghijkl","name":"Real song","duration_ms":181000,"artists":[{"name":"Band"}],
           "album":{"name":"LP","images":[]},"external_urls":{"spotify":"https://open.spotify.com/track/0123456789abcdefghijkl"}},
          null,
          {"id":null,"name":"Local file","duration_ms":1000}
        ]}}
        """
        let tracks = try SpotifyAPI.parseSearch(Data(json.utf8))
        XCTAssertEqual(tracks.map(\.title), ["Real song"])
        XCTAssertEqual(tracks.first?.artist, "Band")
        XCTAssertThrowsError(try SpotifyAPI.parseSearch(Data("nope".utf8)))
    }

    func testPlaylistRequests() throws {
        let body = try JSONSerialization.jsonObject(with: SpotifyAPI.playlistBody(name: "Slow mornings", description: "From Jules\nwith love")) as? [String: Any]
        XCTAssertEqual(body?["name"] as? String, "Slow mornings")
        XCTAssertEqual(body?["public"] as? Bool, false)
        XCTAssertEqual(body?["description"] as? String, "From Jules with love", "Spotify rejects line breaks")
        let items = try JSONSerialization.jsonObject(with: SpotifyAPI.itemsBody(uris: ["spotify:track:a", "spotify:track:b"])) as? [String: Any]
        XCTAssertEqual(items?["uris"] as? [String], ["spotify:track:a", "spotify:track:b"])
        let created = try SpotifyAPI.parseCreatedPlaylist(Data(#"{"id":"pl1","external_urls":{"spotify":"https://open.spotify.com/playlist/pl1"}}"#.utf8))
        XCTAssertEqual(created.url.absoluteString, "https://open.spotify.com/playlist/pl1")
        let bare = try SpotifyAPI.parseCreatedPlaylist(Data(#"{"id":"pl2"}"#.utf8))
        XCTAssertEqual(bare.url.absoluteString, "https://open.spotify.com/playlist/pl2")
    }
}

// MARK: - Mixtapes

final class MixtapeRulesTests: XCTestCase {
    private let real = MixtapeTrack(id: "0123456789abcdefghijkl", title: "Real", artist: "Band", durationMs: 200_000)
    private let demo = MixtapeTrack(DemoCatalog.tracks[0])

    private func draft(title: String = "For you", tracks: [MixtapeTrack]? = nil) -> MixtapeDraft {
        MixtapeDraft(title: title, dedication: "  hi  ", design: MixtapeDesign(), tracks: tracks ?? [real])
    }

    func testValidationTrimsAndChecksLimits() throws {
        let clean = try MixtapeRules.validate(draft(title: "  For you  "))
        XCTAssertEqual(clean.title, "For you")
        XCTAssertEqual(clean.dedication, "hi")
        XCTAssertThrowsError(try MixtapeRules.validate(draft(title: "   ")))
        XCTAssertThrowsError(try MixtapeRules.validate(draft(title: String(repeating: "a", count: 41))))
        XCTAssertThrowsError(try MixtapeRules.validate(draft(tracks: [])))
        var long = draft()
        long.dedication = String(repeating: "x", count: 301)
        XCTAssertThrowsError(try MixtapeRules.validate(long))
        let many = (0..<31).map { MixtapeTrack(id: "t\($0)", title: "S", artist: "A", durationMs: 1000) }
        XCTAssertThrowsError(try MixtapeRules.validate(draft(tracks: many)))
    }

    func testDuplicateSongsAndStickersAreCleanedUp() throws {
        var d = draft(tracks: [real, real, demo])
        d.design.stickerIDs = ["heart", "heart", "not-a-sticker", "star", "moon", "bow"]
        let clean = try MixtapeRules.validate(d)
        XCTAssertEqual(clean.tracks.map(\.id), [real.id, demo.id])
        XCTAssertEqual(clean.design.stickerIDs, ["heart", "star", "moon"])
    }

    func testOnlyRealSpotifySongsGoToThePlaylist() {
        XCTAssertTrue(real.isSpotifyTrack)
        XCTAssertEqual(real.uri, "spotify:track:0123456789abcdefghijkl")
        XCTAssertEqual(real.openURL?.absoluteString, "https://open.spotify.com/track/0123456789abcdefghijkl")
        XCTAssertTrue(demo.isDemo)
        XCTAssertFalse(demo.isSpotifyTrack)
        XCTAssertNil(demo.openURL)
        XCTAssertFalse(MixtapeTrack(id: "../../me", title: "", artist: "", durationMs: 0).isSpotifyTrack)
    }

    func testDesignRoundTripsThroughTheServerDecoder() throws {
        var design = MixtapeDesign()
        design.format = .cd
        design.shellColor = TVColor(hex: 0x555555)
        design.stickerIDs = ["heart"]
        let tracks = [real]
        let decodedDesign = try SupabaseBackend.decoder.decode(MixtapeDesign.self, from: JSONEncoder().encode(design))
        let decodedTracks = try SupabaseBackend.decoder.decode([MixtapeTrack].self, from: JSONEncoder().encode(tracks))
        XCTAssertEqual(decodedDesign, design)
        XCTAssertEqual(decodedTracks, tracks)
    }

    func testDefaultLookIsBlackAndWhite() {
        let design = MixtapeDesign()
        for color in [design.shellColor, design.labelColor] + MixtapeDesign.colorPresets {
            XCTAssertEqual(color.red, color.green, accuracy: 0.001)
            XCTAssertEqual(color.green, color.blue, accuracy: 0.001)
        }
    }
}

@MainActor
final class MixtapeBackendTests: XCTestCase {
    private func signedIn() async throws -> LocalDemoBackend {
        let backend = LocalDemoBackend(store: nil)
        _ = try await backend.signUp(displayName: "Sam")
        return backend
    }

    private var draft: MixtapeDraft {
        MixtapeDraft(title: "For you", dedication: "♡", design: MixtapeDesign(),
                     tracks: [MixtapeTrack(id: "0123456789abcdefghijkl", title: "Real", artist: "Band", durationMs: 200_000)])
    }

    func testDemoAccountReceivesAWrappedMixtape() async throws {
        let backend = try await signedIn()
        let all = try await backend.mixtapes()
        let tapes = all.filter { !$0.isCD }
        XCTAssertEqual(tapes.count, 1)
        XCTAssertEqual(tapes.first?.sender.id, LocalDemoBackend.jules.id)
        XCTAssertFalse(tapes.first?.isOpened ?? true)
        XCTAssertTrue(all.allSatisfy { $0.tracks.allSatisfy(\.isDemo) }, "demo mixtapes never pretend to be real songs")
        let cds = all.filter { $0.isCD && !$0.design.isDrop }
        XCTAssertEqual(all.filter(\.design.isDrop).count, 1, "a demo Drop waits to be found")
        XCTAssertEqual(cds.count, 1, "a sealed demo CD waits in the drawer")
        XCTAssertEqual(cds.first?.design.cdKind, .memory)
        XCTAssertFalse(cds.first?.isOpened ?? true)
    }

    func testSendIsIdempotentAndOnlyToFriends() async throws {
        let backend = try await signedIn()
        let friend = try await backend.connections()[0].friend
        let a = try await backend.sendMixtape(draft, to: friend.id, idempotencyKey: "key-1")
        let b = try await backend.sendMixtape(draft, to: friend.id, idempotencyKey: "key-1")
        XCTAssertEqual(a.id, b.id)
        let all = try await backend.mixtapes()
        XCTAssertEqual(all.filter { $0.sender.id != friend.id && $0.recipient.id == friend.id }.count, 1, "sent once")
        do {
            _ = try await backend.sendMixtape(draft, to: "stranger", idempotencyKey: "key-2")
            XCTFail("mixtapes only go to connections")
        } catch {}
        var empty = draft
        empty.tracks = []
        do {
            _ = try await backend.sendMixtape(empty, to: friend.id, idempotencyKey: "key-3")
            XCTFail("a mixtape needs songs")
        } catch {}
    }

    func testOpeningTwiceKeepsTheFirstDate() async throws {
        let backend = try await signedIn()
        let tape = try await backend.mixtapes()[0]
        let first = try await backend.openMixtape(tape.id)
        let second = try await backend.openMixtape(tape.id)
        XCTAssertNotNil(first.openedAt)
        XCTAssertEqual(first.openedAt, second.openedAt)
    }

    func testOnlyTheRecipientCanOpen() async throws {
        let backend = try await signedIn()
        let friend = try await backend.connections()[0].friend
        let sent = try await backend.sendMixtape(draft, to: friend.id, idempotencyKey: "key-9")
        do {
            _ = try await backend.openMixtape(sent.id)
            XCTFail("the sender can't unwrap their own mixtape")
        } catch {}
    }

    func testBlockingRemovesTheirUnopenedMixtapes() async throws {
        let backend = try await signedIn()
        try await backend.block(userID: LocalDemoBackend.jules.id)
        let tapes = try await backend.mixtapes()
        XCTAssertFalse(tapes.contains { $0.sender.id == LocalDemoBackend.jules.id })
    }

    func testSavedDemoStateFromBeforeMixtapesStillLoads() throws {
        let data = try JSONEncoder().encode(LocalDemoBackend.State())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["mixtapes"] = nil
        object["mixtapeKeys"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)
        XCTAssertNoThrow(try JSONDecoder().decode(LocalDemoBackend.State.self, from: old))
    }

    func testDemoFriendsListenAtDifferentDistances() async throws {
        let backend = try await signedIn()
        let listening = try await backend.friendsListening()
        let me = MusicModel.demoSnapshot(at: .now, epoch: Date(timeIntervalSince1970: 1_765_000_000))
        let byID = Dictionary(uniqueKeysWithValues: listening.map { ($0.userID, $0.snapshot) })
        // Alex is 1.5 s behind (Same Frequency), Jules 30 s behind (same radio, not in sync).
        if let alex = byID[LocalDemoBackend.alex.id], alex.track?.id == me.track?.id {
            XCTAssertTrue(SameFrequencyDetector.compare(mine: me, theirs: alex, at: .now).isMatch)
        }
        if let jules = byID[LocalDemoBackend.jules.id], jules.track?.id == me.track?.id {
            XCTAssertFalse(SameFrequencyDetector.compare(mine: me, theirs: jules, at: .now).isMatch)
        }
        XCTAssertEqual(byID.count, 2)
    }
}

// MARK: - Widget refresh diagnostics and shared state

final class WidgetDiagnosticsTests: XCTestCase {
    func testSamplesPairEachBuildWithTheRequestBeforeIt() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let requests = [t, t.addingTimeInterval(100), t.addingTimeInterval(5000)]
        let builds = [
            WidgetDiagnostics.Build(builtAt: t.addingTimeInterval(2.5), family: "small"),
            WidgetDiagnostics.Build(builtAt: t.addingTimeInterval(104), family: "large"),
            WidgetDiagnostics.Build(builtAt: t.addingTimeInterval(-10), family: "small"),
            WidgetDiagnostics.Build(builtAt: t.addingTimeInterval(3000), family: "small"),
        ]
        let samples = WidgetDiagnostics.samples(requests: requests, builds: builds)
        XCTAssertEqual(samples.map(\.latency), [2.5, 4], "no request before, or more than 15 min: not a sample")
        XCTAssertEqual(WidgetDiagnostics.median([4, 1, 3]), 3)
        XCTAssertEqual(WidgetDiagnostics.median([4, 1, 3, 2]), 2.5)
        XCTAssertNil(WidgetDiagnostics.median([]))
    }

    func testLogsRoundTripInTheSharedFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SharedWidgetStore(directory: dir, isShared: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let t = Date(timeIntervalSince1970: 1_800_000_000.25)
        WidgetDiagnostics.recordReloadRequest(in: store, at: t)
        WidgetDiagnostics.recordBuild(.init(builtAt: t.addingTimeInterval(1.5), family: "small"), in: store)
        XCTAssertEqual(WidgetDiagnostics.requests(in: store), [t], "sub-second precision is kept")
        let latency = WidgetDiagnostics.samples(requests: WidgetDiagnostics.requests(in: store),
                                                builds: WidgetDiagnostics.builds(in: store)).first?.latency ?? 0
        XCTAssertEqual(latency, 1.5, accuracy: 0.001)
        for _ in 0..<60 { WidgetDiagnostics.recordReloadRequest(in: store) }
        XCTAssertEqual(WidgetDiagnostics.requests(in: store).count, WidgetDiagnostics.keep)
        WidgetDiagnostics.clear(in: store)
        XCTAssertTrue(WidgetDiagnostics.builds(in: store).isEmpty)
    }

    func testWidgetStateCarriesTheIndicatorAndPing() throws {
        var state = WidgetState()
        state.screen = ScreenState(kind: .together, channelLabel: "You + Alex", title: "Song")
        state.screen.sharedListening = SharedListeningBadge(text: "Same frequency ♡", style: .outline)
        state.diagnosticPing = Date(timeIntervalSince1970: 1_800_000_000)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(WidgetState.self, from: encoder.encode(state))
        XCTAssertEqual(back.screen.sharedListening, state.screen.sharedListening)
        XCTAssertEqual(back.diagnosticPing, state.diagnosticPing)
        // Files written before this version have neither key.
        let plain = try encoder.encode(WidgetState())
        let old = try decoder.decode(WidgetState.self, from: plain)
        XCTAssertNil(old.screen.sharedListening)
        XCTAssertNil(old.diagnosticPing)
    }
}
