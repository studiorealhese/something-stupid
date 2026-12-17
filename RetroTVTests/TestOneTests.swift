import CryptoKit
import XCTest
@testable import RetroTV

// MARK: - Spotify

final class SpotifyTests: XCTestCase {
    func testPKCEChallengeMatchesRFC7636Example() {
        // RFC 7636, appendix B.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(PKCEPair.challenge(for: verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testGeneratedVerifierIsValid() {
        let pair = PKCEPair.generate()
        XCTAssertTrue((43...128).contains(pair.verifier.count))
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(pair.verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
        XCTAssertEqual(pair.challenge, PKCEPair.challenge(for: pair.verifier))
        XCTAssertNotEqual(PKCEPair.generate().verifier, pair.verifier)
    }

    func testCallbackValidatesState() throws {
        let ok = URL(string: "retrotv-spotify://callback?code=abc&state=s1")!
        XCTAssertEqual(try SpotifyAuth.code(from: ok, expectedState: "s1"), "abc")
        XCTAssertThrowsError(try SpotifyAuth.code(from: ok, expectedState: "other"))
        let denied = URL(string: "retrotv-spotify://callback?error=access_denied&state=s1")!
        XCTAssertThrowsError(try SpotifyAuth.code(from: denied, expectedState: "s1"))
    }

    func testRefreshKeepsPreviousRefreshTokenWhenNoneReturned() throws {
        let json = #"{"access_token":"new","token_type":"Bearer","expires_in":3600,"scope":"user-read-currently-playing"}"#
        let tokens = try SpotifyAuth.parseTokens(Data(json.utf8), previousRefreshToken: "old-refresh")
        XCTAssertEqual(tokens.accessToken, "new")
        XCTAssertEqual(tokens.refreshToken, "old-refresh")
    }

    func testParseCurrentlyPlayingTrack() throws {
        let json = """
        {"is_playing":true,"progress_ms":42000,"currently_playing_type":"track",
         "item":{"id":"t1","name":"Song","duration_ms":200000,
                 "artists":[{"name":"A"},{"name":"B"}],
                 "album":{"name":"Album","images":[{"url":"https://i/640","width":640},{"url":"https://i/300","width":300},{"url":"https://i/64","width":64}]},
                 "external_urls":{"spotify":"https://open.spotify.com/track/t1"}}}
        """
        let now = Date(timeIntervalSince1970: 1000)
        let snap = try SpotifyAPI.parseCurrentlyPlaying(Data(json.utf8), now: now)
        XCTAssertEqual(snap.track?.title, "Song")
        XCTAssertEqual(snap.track?.artist, "A, B")
        XCTAssertEqual(snap.track?.artworkURL?.absoluteString, "https://i/300")
        XCTAssertTrue(snap.isPlaying)
        XCTAssertEqual(snap.progress(at: now.addingTimeInterval(3)), 45000)
        XCTAssertEqual(snap.source, .spotify)
    }

    func testParsePodcastHasNoTrack() throws {
        let json = #"{"is_playing":true,"progress_ms":1,"currently_playing_type":"episode","item":null}"#
        let snap = try SpotifyAPI.parseCurrentlyPlaying(Data(json.utf8))
        XCTAssertNil(snap.track)
        XCTAssertFalse(snap.isPlaying)
    }
}

// MARK: - Lyrics

final class LyricsEngineTests: XCTestCase {
    private let lyrics = Lyrics(lines: [LyricLine(timeMs: 1000, text: "one"), LyricLine(timeMs: 3000, text: "two"), LyricLine(timeMs: 5000, text: "three")],
                                isSynced: true, attribution: "", providerID: "test")

    func testParseLRC() {
        let lines = LyricsEngine.parseLRC("[00:01.50]hello\n[01:02.00][00:00.25]twice\nno tag")
        XCTAssertEqual(lines.map(\.timeMs), [250, 1500, 62000])
        XCTAssertEqual(lines.map(\.text), ["twice", "hello", "twice"])
    }

    func testPositionFindsCurrentLine() {
        XCTAssertNil(LyricsEngine.position(in: lyrics, atMs: 500, durationMs: 8000).line)
        let p = LyricsEngine.position(in: lyrics, atMs: 4000, durationMs: 8000)
        XCTAssertEqual(p.line, "two")
        XCTAssertEqual(p.next, "three")
        XCTAssertEqual(p.lineProgress, 0.5, accuracy: 0.001)
        XCTAssertEqual(LyricsEngine.position(in: lyrics, atMs: 7000, durationMs: 8000).line, "three")
    }

    func testScheduleIsInWallClockOrder() {
        let track = TrackInfo(id: "x", title: "t", artist: "a", album: "", artworkURL: nil, durationMs: 8000, spotifyURL: nil)
        let now = Date(timeIntervalSince1970: 100)
        let snap = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 2000, capturedAt: now, source: .simulated)
        let schedule = LyricsEngine.schedule(lyrics: lyrics, snapshot: snap, now: now)
        XCTAssertEqual(schedule.map(\.line), ["one", "two", "three"])
        XCTAssertEqual(schedule[0].date, now)
        XCTAssertEqual(schedule[1].date.timeIntervalSince(now), 1, accuracy: 0.001)
        XCTAssertEqual(schedule[2].date.timeIntervalSince(now), 3, accuracy: 0.001)
    }

    func testPausedPlaybackHasNoSchedule() {
        let track = TrackInfo(id: "x", title: "t", artist: "a", album: "", artworkURL: nil, durationMs: 8000, spotifyURL: nil)
        let snap = PlaybackSnapshot(track: track, isPlaying: false, progressMs: 2000, capturedAt: .now, source: .simulated)
        XCTAssertTrue(LyricsEngine.schedule(lyrics: lyrics, snapshot: snap).isEmpty)
    }

    func testDemoCatalogHasSyncedSampleLyrics() async throws {
        for track in DemoCatalog.tracks {
            let found = try await SampleLyricsProvider().lyrics(for: track)
            XCTAssertNotNil(found, track.id)
            XCTAssertTrue(found?.isSynced ?? false)
            let times = found?.lines.compactMap(\.timeMs) ?? []
            XCTAssertEqual(times, times.sorted())
            XCTAssertLessThanOrEqual(times.last ?? 0, track.durationMs)
        }
        let real = TrackInfo(id: "spotify-id", title: "Real", artist: "R", album: "", artworkURL: nil, durationMs: 1000, spotifyURL: nil)
        let none = try await SampleLyricsProvider().lyrics(for: real)
        XCTAssertNil(none, "real songs never get made-up lyrics")
    }
}

// MARK: - Screen state

@MainActor
final class ScreenStateBuilderTests: XCTestCase {
    private let track = TrackInfo(id: "t", title: "Song", artist: "Artist", album: "", artworkURL: nil, durationMs: 100_000, spotifyURL: nil)
    private let jules = Profile(id: "j", displayName: "Jules")

    private func builder(channel: String = CustomizationModel.myChannel, mine: PlaybackSnapshot? = nil,
                         friends: [String: PlaybackSnapshot] = [:], power: Bool = true, needsConnection: Bool = false,
                         sameFrequency: [String: SameFrequencyConfidence] = [:],
                         settings: SameFrequencySettings = SameFrequencySettings()) -> ScreenStateBuilder {
        ScreenStateBuilder(isPowerOn: power, channelID: channel, displayMode: .song, myName: "Me", mySnapshot: mine,
                           needsConnection: needsConnection, connections: [Connection(friend: jules, since: .now)],
                           friendListening: friends, lyrics: nil, artworkFileName: nil,
                           sameFrequency: sameFrequency, sameFrequencySettings: settings)
    }

    func testOffConnectAndIdle() {
        XCTAssertEqual(builder(power: false).state(at: .now).kind, .off)
        XCTAssertEqual(builder(needsConnection: true).state(at: .now).kind, .connect)
        XCTAssertEqual(builder().state(at: .now).kind, .idle)
    }

    func testChannelsListMeThenFriends() {
        let channels = builder().channels
        XCTAssertEqual(channels.map(\.label), ["01", "02"])
        XCTAssertTrue(channels[0].isMe)
        XCTAssertEqual(channels[1].name, "Jules")
    }

    func testFriendChannelAndTogether() {
        let now = Date.now
        let theirs = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 1000, capturedAt: now, source: .spotify)
        let friend = builder(channel: "j", friends: ["j": theirs]).state(at: now)
        XCTAssertEqual(friend.kind, .song)
        XCTAssertTrue(friend.channelLabel.contains("Jules"))
        XCTAssertFalse(friend.isSimulated)

        // The same song at the same moment is only a hint until the detector confirms it.
        let hint = builder(channel: "j", mine: theirs, friends: ["j": theirs]).state(at: now)
        XCTAssertEqual(hint.kind, .song)
        XCTAssertNil(hint.sharedListening)
        let together = builder(channel: "j", mine: theirs, friends: ["j": theirs], sameFrequency: ["j": .confirmed]).state(at: now)
        XCTAssertEqual(together.kind, .together)
        XCTAssertEqual(together.sharedListening?.text, "Same frequency ♡")
    }

    func testSameFrequencyShowsOnlyWhenConfirmed() {
        let now = Date.now
        let mine = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 30_000, capturedAt: now, source: .spotify)
        let close = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 33_000, capturedAt: now, source: .spotify)
        let far = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 80_000, capturedAt: now, source: .spotify)
        let slightlyOff = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 36_000, capturedAt: now, source: .spotify)
        XCTAssertEqual(ScreenStateBuilder.togetherness(mine: mine, theirs: slightlyOff, at: now), .sameSong, "6 s apart is outside the 5 s window")
        XCTAssertEqual(ScreenStateBuilder.togetherness(mine: mine, theirs: close, at: now), .inSync)
        XCTAssertEqual(ScreenStateBuilder.togetherness(mine: mine, theirs: far, at: now), .sameSong)
        XCTAssertEqual(ScreenStateBuilder.togetherness(mine: nil, theirs: close, at: now), .apart)
        var paused = close
        paused.isPlaying = false
        XCTAssertEqual(ScreenStateBuilder.togetherness(mine: mine, theirs: paused, at: now), .apart)

        let confirmed: [String: SameFrequencyConfidence] = ["j": .confirmed]
        let friendChannel = builder(channel: "j", mine: mine, friends: ["j": close], sameFrequency: confirmed).state(at: now)
        XCTAssertEqual(friendChannel.kind, .together)
        XCTAssertEqual(friendChannel.channelLabel, "You + Jules")
        let myChannel = builder(mine: mine, friends: ["j": close], sameFrequency: confirmed).state(at: now)
        XCTAssertEqual(myChannel.kind, .together)
        XCTAssertEqual(myChannel.channelLabel, "My channel · with Jules")
        XCTAssertEqual(myChannel.sharedListening, SharedListeningBadge(text: "Same frequency ♡", style: .pill))
        XCTAssertEqual(builder(mine: mine, friends: ["j": close], sameFrequency: confirmed).channels[1].status, "Same frequency ♡")
        XCTAssertEqual(builder(mine: mine, friends: ["j": close]).channels[1].status, "Same song as you")
        XCTAssertEqual(builder(channel: "j", mine: mine, friends: ["j": far]).state(at: now).channelLabel, "Jules • same song")
        // Nothing on screen ever claims an official Spotify Jam.
        for state in [friendChannel, myChannel] {
            XCTAssertFalse(state.channelLabel.contains("Jam"))
            XCTAssertFalse(state.sharedListening?.text.contains("Jam") ?? false)
        }
        // The indicator follows the user's words and style, or hides.
        var custom = SameFrequencySettings()
        custom.label = "  us two ♡  "
        custom.style = .outline
        XCTAssertEqual(builder(mine: mine, friends: ["j": close], sameFrequency: confirmed, settings: custom).state(at: now).sharedListening,
                       SharedListeningBadge(text: "us two ♡", style: .outline))
        custom.showIndicator = false
        XCTAssertNil(builder(mine: mine, friends: ["j": close], sameFrequency: confirmed, settings: custom).state(at: now).sharedListening)
        XCTAssertEqual(ScreenStateBuilder.names(["Jules", "Alex"]), "Jules & Alex")
        XCTAssertEqual(ScreenStateBuilder.names(["A", "B", "C", "D"]), "A, B & 2 more")
    }

    func testStaleFriendStatusShowsOffline() {
        let old = PlaybackSnapshot(track: track, isPlaying: true, progressMs: 0, capturedAt: Date.now.addingTimeInterval(-3600), source: .spotify)
        let state = builder(channel: "j", friends: ["j": old]).state(at: .now)
        XCTAssertEqual(state.kind, .idle)
    }

    func testUnknownChannelFallsBackToMine() {
        XCTAssertEqual(builder(channel: "removed-friend").resolvedChannelID, CustomizationModel.myChannel)
    }

    func testDemoRadioIsMarkedSimulatedAndLoops() {
        let epoch = Date(timeIntervalSince1970: 0)
        let a = MusicModel.demoSnapshot(at: epoch.addingTimeInterval(10), epoch: epoch)
        XCTAssertEqual(a.source, .simulated)
        XCTAssertNotNil(a.track)
        let total = DemoCatalog.tracks.reduce(0) { $0 + Double($1.durationMs) / 1000 }
        let b = MusicModel.demoSnapshot(at: epoch.addingTimeInterval(10 + total), epoch: epoch)
        XCTAssertEqual(a.track?.id, b.track?.id)
        XCTAssertEqual(Double(a.progressMs), Double(b.progressMs), accuracy: 5)
    }
}

// MARK: - Social

final class InviteLinkTests: XCTestCase {
    func testCodesRoundTrip() {
        for _ in 0..<50 {
            let code = InviteLink.makeCode()
            XCTAssertEqual(code.count, 8)
            XCTAssertEqual(InviteLink.code(from: code), code)
            XCTAssertEqual(InviteLink.code(from: InviteLink.display(code).lowercased()), code)
            XCTAssertEqual(InviteLink.code(from: InviteLink.url(code: code).absoluteString), code)
            XCTAssertEqual(InviteLink.code(from: "Join me! \(InviteLink.url(code: code).absoluteString)"), code)
        }
    }

    func testRejectsLookAlikesAndWrongLength() {
        XCTAssertNil(InviteLink.code(from: "ABCD-EFG0"), "0 is not in the alphabet")
        XCTAssertNil(InviteLink.code(from: "ABC"))
        XCTAssertNil(InviteLink.code(from: ""))
    }

    func testRules() {
        XCTAssertThrowsError(try SocialRules.validateNote("   "))
        XCTAssertThrowsError(try SocialRules.validateNote(String(repeating: "a", count: Note.maxLength + 1)))
        XCTAssertEqual(try SocialRules.validateNote("  hi  "), "hi")
        XCTAssertNil(SocialRules.validateDisplayName(""))
        XCTAssertNil(SocialRules.validateDisplayName(String(repeating: "x", count: 31)))
        XCTAssertEqual(SocialRules.validateGiftMessage(String(repeating: "m", count: 200)).count, 140)
    }

    func testPostgresDates() {
        XCTAssertNotNil(PostgresDate.parse("2026-12-16T10:00:00.123456+00:00"))
        XCTAssertNotNil(PostgresDate.parse("2026-12-16T10:00:00+00:00"))
        XCTAssertNotNil(PostgresDate.parse("2026-12-16 10:00:00.5+00:00"))
        let a = PostgresDate.parse("2026-12-16T10:00:00.123999+00:00")!
        XCTAssertEqual(a.timeIntervalSince1970.truncatingRemainder(dividingBy: 1), 0.123, accuracy: 0.0011)
    }
}

@MainActor
final class LocalDemoBackendTests: XCTestCase {
    private func signedIn() async throws -> LocalDemoBackend {
        let backend = LocalDemoBackend(store: nil)
        _ = try await backend.signUp(displayName: "Sam")
        return backend
    }

    func testSignUpGivesStarterPackFriendsAndWelcome() async throws {
        let backend = try await signedIn()
        let inventory = try await backend.inventory()
        XCTAssertEqual(inventory.count, StickerDefinition.catalog.filter { !$0.isPremium }.count)
        let connections = try await backend.connections()
        XCTAssertEqual(connections.count, 2)
        XCTAssertTrue(connections.allSatisfy(\.friend.isDemo))
        let notes = try await backend.notes()
        XCTAssertEqual(notes.count, 1)
        let gifts = try await backend.gifts()
        XCTAssertEqual(gifts.count, 1)
    }

    func testGiftSendIsIdempotent() async throws {
        let backend = try await signedIn()
        let friend = try await backend.connections()[0].friend
        let a = try await backend.sendGift(stickerID: "heart", to: friend.id, message: "hi", wrapping: .box, idempotencyKey: "k1")
        let b = try await backend.sendGift(stickerID: "heart", to: friend.id, message: "hi", wrapping: .box, idempotencyKey: "k1")
        XCTAssertEqual(a.id, b.id)
        let c = try await backend.sendGift(stickerID: "heart", to: friend.id, message: "hi", wrapping: .box, idempotencyKey: "k2")
        XCTAssertNotEqual(a.id, c.id)
    }

    func testOpeningAGiftTwiceGivesOneSticker() async throws {
        let backend = try await signedIn()
        let gift = try await backend.gifts()[0]
        let before = try await backend.inventory().count
        let first = try await backend.openGift(gift.id)
        let second = try await backend.openGift(gift.id)
        XCTAssertEqual(first.id, second.id)
        let after = try await backend.inventory().count
        XCTAssertEqual(after, before + 1)
        let opened = try await backend.gifts()[0]
        XCTAssertTrue(opened.isOpened)
    }

    func testNotesOnlyToConnections() async throws {
        let backend = try await signedIn()
        do {
            _ = try await backend.sendNote(to: "stranger", body: "hi", paper: .plain)
            XCTFail("notes to strangers must fail")
        } catch {}
        let friend = try await backend.connections()[0].friend
        let note = try await backend.sendNote(to: friend.id, body: "hello", paper: .lined)
        XCTAssertEqual(note.body, "hello")
    }

    func testInvitationCannotBeAcceptedByItsCreator() async throws {
        let backend = try await signedIn()
        let invite = try await backend.createInvitation()
        do {
            _ = try await backend.acceptInvitation(code: invite.code)
            XCTFail("own invitation")
        } catch {}
    }

    func testBlockRemovesConnection() async throws {
        let backend = try await signedIn()
        let friend = try await backend.connections()[0].friend
        try await backend.block(userID: friend.id)
        let connections = try await backend.connections()
        XCTAssertFalse(connections.contains { $0.friend.id == friend.id })
        let blocked = try await backend.blockedUsers()
        XCTAssertTrue(blocked.contains { $0.id == friend.id })
    }

    func testDeleteAccountClearsEverything() async throws {
        let backend = try await signedIn()
        try await backend.deleteAccount()
        let restored = await backend.restoreSession()
        XCTAssertNil(restored)
        do {
            _ = try await backend.notes()
            XCTFail("signed out")
        } catch {}
    }
}

// MARK: - Media, appearance and widget state

final class CropMathTests: XCTestCase {
    func testCropRoundTripsThroughTransform() {
        let image = CGSize(width: 4000, height: 3000)
        let frame = CGSize(width: 370, height: 287)
        let crop = CropMath.crop(image: image, frame: frame, zoom: 2, offset: CGSize(width: 40, height: -30))
        let t = CropMath.transform(for: crop, image: image, frame: frame)
        XCTAssertEqual(t.zoom, 2, accuracy: 0.001)
        XCTAssertEqual(t.offset.width, 40, accuracy: 0.5)
        XCTAssertEqual(t.offset.height, -30, accuracy: 0.5)
        let pixelAspect = (crop.width * image.width) / (crop.height * image.height)
        XCTAssertEqual(pixelAspect, frame.width / frame.height, accuracy: 0.01)
    }

    func testOffsetIsClampedInsideImage() {
        let image = CGSize(width: 1000, height: 1000)
        let frame = CGSize(width: 370, height: 287)
        let crop = CropMath.crop(image: image, frame: frame, zoom: 1, offset: CGSize(width: 10_000, height: 10_000))
        XCTAssertGreaterThanOrEqual(crop.x, 0)
        XCTAssertGreaterThanOrEqual(crop.y, 0)
        XCTAssertLessThanOrEqual(crop.x + crop.width, 1.0001)
        XCTAssertLessThanOrEqual(crop.y + crop.height, 1.0001)
    }

    func testRenderProducesRequestedSize() throws {
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let image = ctx.makeImage()!
        let out = CropMath.render(image, crop: CropMath.centered(image: CGSize(width: 400, height: 300), aspect: CropMath.screenAspect), outputSize: MediaLibrary.screenRenderSize)
        XCTAssertEqual(out?.width, 740)
        XCTAssertEqual(out?.height, 574)
    }
}

@MainActor
final class SharedModelTests: XCTestCase {
    func testAppearanceDecodesOldDocuments() throws {
        // v0.1 stored only decorations and a theme id.
        let old = #"{"decorations":[],"themeID":"grayscale"}"#
        let appearance = try JSONDecoder().decode(TVAppearance.self, from: Data(old.utf8))
        XCTAssertEqual(appearance.bodyColor, .white)
        XCTAssertNil(appearance.bodyPattern)
    }

    func testDecorationSanitizing() {
        var d = TVDecoration(kind: .sticker, assetName: "sticker_heart", center: CGPoint(x: 5000, y: -50), size: CGSize(width: 90, height: 90))
        d.scale = 50
        d.rotationDegrees = .nan
        let s = d.sanitized()
        XCTAssertLessThanOrEqual(s.scale, TVDecoration.scaleRange.upperBound)
        XCTAssertTrue(s.rotationDegrees.isFinite)
        XCTAssertEqual(s.center.x, TVCanvasSpec.canvasSize.width)
        XCTAssertEqual(s.center.y, 0)
    }

    func testWidgetStateRoundTrips() throws {
        var state = WidgetState()
        state.mode = .classic
        state.classicBackground.kind = .pattern
        state.lyricsStyle = .defaults(for: .typewriter)
        state.screen = ScreenState(kind: .song, channelLabel: "My channel", title: "T", subtitle: "A")
        state.lyricSchedule = [WidgetLyricEntry(date: Date(timeIntervalSince1970: 5), line: "x", next: nil)]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(WidgetState.self, from: encoder.encode(state))
        XCTAssertEqual(back.mode, .classic)
        XCTAssertEqual(back.lyricsStyle.preset, .typewriter)
        XCTAssertEqual(back.screen.title, "T")
    }

    func testEveryLyricsPresetHasDistinctDefaults() {
        let styles = LyricsPreset.allCases.map(LyricsStyle.defaults(for:))
        XCTAssertEqual(Set(styles).count, LyricsPreset.allCases.count)
        XCTAssertEqual(LyricsPreset.allCases.count, 11)
    }

    func testWidgetRegionsMatchArtworkAspect() {
        let small = TVCanvasSpec.widgetRegion(for: .small)
        let large = TVCanvasSpec.widgetRegion(for: .large)
        XCTAssertEqual(small.width / small.height, 820.0 / 730.0, accuracy: 0.01)
        XCTAssertEqual(large.width / large.height, 1024.0 / 1050.0, accuracy: 0.01)
        XCTAssertEqual(small.width / small.height, TVWidgetSize.small.tvAssetAspect, accuracy: 1e-9)
        XCTAssertEqual(large.width / large.height, TVWidgetSize.large.tvAssetAspect, accuracy: 1e-9)
    }

    func testCustomizationSurvivesWidgetModeSwitch() {
        let store = JSONFileStore.temporary()
        let model = CustomizationModel(store: store)
        model.appearance.bodyColor = TVColor(hex: 0xFFCC00)
        model.lyricsStyle = .defaults(for: .handwritten)
        model.widgetMode = .classic
        model.widgetMode = .floating
        let reloaded = CustomizationModel(store: store)
        XCTAssertEqual(reloaded.appearance.bodyColor, TVColor(hex: 0xFFCC00))
        XCTAssertEqual(reloaded.lyricsStyle.preset, .handwritten)
        XCTAssertEqual(reloaded.widgetMode, .floating)
    }
}

final class LRCLibProviderTests: XCTestCase {
    private func record(_ json: String) throws -> LRCLibProvider.Record {
        try JSONDecoder().decode(LRCLibProvider.Record.self, from: Data(json.utf8))
    }

    func testSyncedLyricsAreParsed() throws {
        let r = try record(#"{"trackName":"S","artistName":"A","duration":200,"instrumental":false,"plainLyrics":"one\ntwo","syncedLyrics":"[00:01.00] one\n[00:03.50] two"}"#)
        let lyrics = try XCTUnwrap(LRCLibProvider.lyrics(from: r))
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertEqual(lyrics.lines.map(\.timeMs), [1000, 3500])
        XCTAssertEqual(lyrics.lines.map(\.text), ["one", "two"])
    }

    func testPlainFallbackAndInstrumental() throws {
        let plain = try record(#"{"duration":200,"instrumental":false,"plainLyrics":"a\nb","syncedLyrics":null}"#)
        XCTAssertEqual(LRCLibProvider.lyrics(from: plain)?.isSynced, false)
        let inst = try record(#"{"duration":200,"instrumental":true,"plainLyrics":null,"syncedLyrics":null}"#)
        XCTAssertNil(LRCLibProvider.lyrics(from: inst))
    }

    func testBestPrefersSyncedWithMatchingDuration() throws {
        let far = try record(#"{"duration":150,"syncedLyrics":"[00:01.00] far"}"#)
        let plain = try record(#"{"duration":201,"plainLyrics":"plain"}"#)
        let synced = try record(#"{"duration":199,"syncedLyrics":"[00:01.00] synced"}"#)
        let best = LRCLibProvider.best([far, plain, synced], durationSeconds: 200)
        XCTAssertEqual(best?.syncedLyrics, "[00:01.00] synced")
    }

    func testDemoTracksAreNeverLookedUp() async throws {
        let demo = DemoCatalog.tracks[0]
        let found = try await LRCLibProvider().lyrics(for: demo)
        XCTAssertNil(found)
    }
}


// MARK: - v2 artwork, accessories, Listen along

final class ArtworkV2Tests: XCTestCase {
    func testOldStickerPositionsMoveWithTheScreen() throws {
        // A v1 sticker in the middle of the old screen lands in the middle of the new one.
        let old = #"{"decorations":[{"id":"9F1D3C55-1B67-4C1B-9B7E-2D0F1A2B3C4D","kind":"sticker","assetName":"sticker_heart","center":[358,388.5],"size":[100,100],"rotationDegrees":0,"scale":1,"zIndex":0,"clipsToScreen":false}]}"#
        let appearance = try JSONDecoder().decode(TVAppearance.self, from: Data(old.utf8))
        let d = try XCTUnwrap(appearance.decorations.first)
        XCTAssertEqual(d.center.x, TVCanvasSpec.screenBounds.midX, accuracy: 0.5)
        XCTAssertEqual(d.center.y, TVCanvasSpec.screenBounds.midY, accuracy: 0.5)
        XCTAssertEqual(d.size.width, 145, accuracy: 0.5)
        XCTAssertEqual(appearance.shape, .classic)
        XCTAssertEqual(appearance.canvasVersion, 2)
        // Re-decoding a v2 document must not move it again.
        let again = try JSONDecoder().decode(TVAppearance.self, from: JSONEncoder().encode(appearance))
        XCTAssertEqual(again.decorations.first?.center, d.center)
    }

    func testEveryShapeHasDistinctAssets() {
        XCTAssertEqual(Set(TVShapeID.allCases.map(\.shellAssetName)).count, 5)
        XCTAssertEqual(TVShapeID.classic.shellAssetName, "shell_classic")
    }

    func testStickerCatalogIncludesV2Stickers() {
        let ids = Set(StickerDefinition.catalog.map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["fish", "cherries", "butterfly", "cat_star", "star_boots"]))
        XCTAssertEqual(ids.count, StickerDefinition.catalog.count, "ids are unique")
    }

    @MainActor
    func testAccessoriesToggleOnce() {
        let model = CustomizationModel(store: .temporary())
        let lamp = AccessoryDefinition.catalog[0]
        model.addAccessory(lamp)
        model.addAccessory(lamp)
        XCTAssertEqual(model.appearance.decorations.filter { $0.kind == .accessory }.count, 1)
        XCTAssertTrue(model.hasAccessory(lamp))
        model.pruneDecorations(owned: [])
        XCTAssertTrue(model.hasAccessory(lamp), "accessories aren't inventory and survive pruning")
        model.removeAccessory(lamp)
        XCTAssertFalse(model.hasAccessory(lamp))
    }

    func testPlayRequestBodyAndErrors() throws {
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: SpotifyAPI.playBody(trackID: "abc", positionMs: 4200)) as? [String: Any])
        XCTAssertEqual(body["uris"] as? [String], ["spotify:track:abc"])
        XCTAssertEqual(body["position_ms"] as? Int, 4200)
        XCTAssertNoThrow(try SpotifyAPI.checkPlayResponse(status: 204, body: Data(), retryAfter: nil))
        XCTAssertThrowsError(try SpotifyAPI.checkPlayResponse(status: 404, body: Data(), retryAfter: nil)) {
            XCTAssertEqual($0 as? SpotifyError, .noActiveDevice)
        }
        let premium = Data(#"{"error":{"status":403,"message":"Player command failed: Premium required","reason":"PREMIUM_REQUIRED"}}"#.utf8)
        XCTAssertThrowsError(try SpotifyAPI.checkPlayResponse(status: 403, body: premium, retryAfter: nil)) {
            XCTAssertEqual($0 as? SpotifyError, .premiumRequired)
        }
        XCTAssertTrue(SpotifyConfig.scopes.contains(SpotifyConfig.playbackControlScope))
    }

    func testNoteLinksBecomeTappable() {
        let text = linkified("Join my Jam ♡ https://spotify.link/AbC123 see you")
        let links = text.runs.compactMap { $0.link }
        XCTAssertEqual(links, [URL(string: "https://spotify.link/AbC123")!])
    }
}
