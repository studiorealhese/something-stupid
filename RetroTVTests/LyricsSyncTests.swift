import AVFoundation
import XCTest
@testable import RetroTV

/// Lyrics timing: local interpolation, smooth drift correction, immediate
/// resync on pause / resume / seek / track change, the manual offset, and a
/// check against real audio playback.
final class LyricsSyncTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let songA = TrackInfo(id: "a", title: "A", artist: "X", album: "", artworkURL: nil, durationMs: 180_000, spotifyURL: nil)
    private let songB = TrackInfo(id: "b", title: "B", artist: "X", album: "", artworkURL: nil, durationMs: 120_000, spotifyURL: nil)

    private func reading(_ track: TrackInfo, _ ms: Int, at seconds: Double, playing: Bool = true) -> PlaybackSnapshot {
        PlaybackSnapshot(track: track, isPlaying: playing, progressMs: ms, capturedAt: t0.addingTimeInterval(seconds), source: .spotify)
    }

    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    // MARK: Interpolation

    func testCountsForwardBetweenReadings() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        XCTAssertEqual(clock.lastEvent, .start)
        XCTAssertEqual(clock.positionMs(at: at(0)), 10_000)
        XCTAssertEqual(clock.positionMs(at: at(2.5)), 12_500)
        XCTAssertEqual(clock.positionMs(at: at(9.999)), 19_999)
        XCTAssertEqual(clock.positionMs(at: at(500)), 180_000, "never past the end")
    }

    // MARK: Drift

    func testSmallDriftIsCorrectedSmoothlyNeverBackwards() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        // 5 s later Spotify says we're 400 ms behind what we counted.
        clock.ingest(reading(songA, 14_600, at: 5))
        XCTAssertEqual(clock.lastEvent, .drift(deltaMs: -400))
        XCTAssertEqual(clock.positionMs(at: at(5)), 15_000, "no jump at the moment of the reading")
        var last = clock.positionMs(at: at(5))
        for step in 1...60 {
            let now = at(5 + Double(step) * 0.05)
            let p = clock.positionMs(at: now)
            let rate = Double(p - last) / 50
            XCTAssertGreaterThanOrEqual(rate, 0.74, "slowed down too much (\(rate))")
            XCTAssertLessThanOrEqual(rate, 1.26, "sped up too much (\(rate))")
            last = p
        }
        XCTAssertEqual(clock.positionMs(at: at(8)), 17_600, "converged on Spotify's position")
    }

    func testDriftAheadIsCorrectedToo() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        clock.ingest(reading(songA, 15_300, at: 5))
        XCTAssertEqual(clock.lastEvent, .drift(deltaMs: 300))
        XCTAssertEqual(clock.positionMs(at: at(5)), 15_000)
        XCTAssertEqual(clock.positionMs(at: at(7)), 17_300)
    }

    // MARK: Immediate resync

    func testSeekResyncsImmediately() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        clock.ingest(reading(songA, 90_000, at: 3))
        XCTAssertEqual(clock.lastEvent, .seek(deltaMs: 77_000))
        XCTAssertEqual(clock.positionMs(at: at(3)), 90_000)
        clock.ingest(reading(songA, 20_000, at: 4))
        XCTAssertEqual(clock.lastEvent, .seek(deltaMs: -71_000), "backwards seek")
        XCTAssertEqual(clock.positionMs(at: at(4.5)), 20_500)
    }

    func testPauseFreezesAndResumeResyncs() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        clock.ingest(reading(songA, 12_000, at: 2, playing: false))
        XCTAssertEqual(clock.lastEvent, .pause)
        XCTAssertEqual(clock.positionMs(at: at(30)), 12_000, "frozen while paused")
        clock.ingest(reading(songA, 12_000, at: 40, playing: true))
        XCTAssertEqual(clock.lastEvent, .resume)
        XCTAssertEqual(clock.positionMs(at: at(41)), 13_000)
    }

    func testSeekWhilePaused() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 12_000, at: 0, playing: false))
        clock.ingest(reading(songA, 50_000, at: 5, playing: false))
        XCTAssertEqual(clock.lastEvent, .seek(deltaMs: 38_000))
        XCTAssertEqual(clock.positionMs(at: at(9)), 50_000)
    }

    func testTrackChangeResets() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 170_000, at: 0))
        clock.ingest(reading(songB, 200, at: 10.2))
        XCTAssertEqual(clock.lastEvent, .trackChange)
        XCTAssertEqual(clock.positionMs(at: at(11)), 1_000)
        XCTAssertTrue(clock.follows(reading(songB, 0, at: 11)))
        XCTAssertFalse(clock.follows(reading(songA, 0, at: 11)))
    }

    func testOutOfOrderReadingIsIgnored() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 5))
        clock.ingest(reading(songA, 4_000, at: 1))
        XCTAssertEqual(clock.lastEvent, .ignoredOutOfOrder)
        XCTAssertEqual(clock.positionMs(at: at(6)), 11_000)
    }

    func testStopClears() {
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 10_000, at: 0))
        clock.ingest(nil)
        XCTAssertEqual(clock.lastEvent, .stopped)
        XCTAssertEqual(clock.positionMs(at: at(1)), 0)
    }

    // MARK: Simulated Spotify session

    /// A 3-minute session against a "true" player: readings every ~5 s with
    /// ±40 ms timestamp error, a player clock running 0.4 % fast, a pause,
    /// a seek and a track change. The lyric line shown must match the true
    /// line almost always, and be right straight after every event.
    func testSimulatedSpotifySessionKeepsTheRightLine() {
        let lines = (0..<60).map { LyricLine(timeMs: $0 * 3_000, text: "line \($0)") }
        let lyrics = Lyrics(lines: lines, isSynced: true, attribution: "test", providerID: "test")
        var rng = SeededRandom(seed: 7)

        // True timeline: (start second, track, position at start, playing).
        struct Segment { var start: Double; var track: TrackInfo; var position: Double; var playing: Bool }
        let segments = [
            Segment(start: 0, track: songA, position: 0, playing: true),
            Segment(start: 47, track: songA, position: 47.188, playing: false),   // pause
            Segment(start: 55, track: songA, position: 47.188, playing: true),    // resume
            Segment(start: 80, track: songA, position: 120, playing: true),       // seek forward
            Segment(start: 110, track: songB, position: 0, playing: true),        // next song
        ]
        let skew = 1.004
        func truth(_ s: Double) -> (TrackInfo, Int, Bool) {
            let seg = segments.last { $0.start <= s }!
            let pos = seg.playing ? seg.position + (s - seg.start) * skew : seg.position
            return (seg.track, Int(pos * 1000), seg.playing)
        }

        var clock = PlaybackClock()
        var nextReading = 0.0
        var correct = 0, total = 0
        var eventTimes = Set(segments.dropFirst().map(\.start))
        var tick = 0.0
        while tick < 170 {
            // Spotify readings: every ~5 s, plus right after each event (App Remote push).
            let pushNow = eventTimes.contains { abs($0 - tick) < 0.001 }
            if tick >= nextReading || pushNow {
                // Spotify timestamps its readings; allow ±40 ms error in that stamp.
                let stampError = Double.random(in: -0.04...0.04, using: &rng)
                let (track, ms, playing) = truth(tick)
                clock.ingest(PlaybackSnapshot(track: track, isPlaying: playing, progressMs: ms,
                                              capturedAt: at(tick + stampError), source: .spotify))
                nextReading = tick + 5 + Double.random(in: -0.5...0.5, using: &rng)
                if pushNow { eventTimes = eventTimes.filter { abs($0 - tick) >= 0.001 } }
            }
            let (_, trueMs, _) = truth(tick)
            let shown = clock.positionMs(at: at(tick))
            let trueLine = LyricsEngine.position(in: lyrics, atMs: trueMs, durationMs: 180_000).index
            let shownLine = LyricsEngine.position(in: lyrics, atMs: shown, durationMs: 180_000).index
            total += 1
            if trueLine == shownLine { correct += 1 }
            XCTAssertLessThan(abs(shown - trueMs), 400, "off by \(shown - trueMs) ms at \(tick) s")
            tick = (tick + 0.05).rounded(toPlaces: 3)
        }
        XCTAssertGreaterThan(Double(correct) / Double(total), 0.97, "right line only \(correct)/\(total)")
    }

    // MARK: Offset

    func testOffsetShiftsLyricsAndIsClamped() {
        XCTAssertEqual(LyricsOffset.lyricTime(positionMs: 10_000, offsetMs: 1_500), 8_500, "positive = later")
        XCTAssertEqual(LyricsOffset.lyricTime(positionMs: 10_000, offsetMs: -2_000), 12_000, "negative = earlier")
        XCTAssertEqual(LyricsOffset.lyricTime(positionMs: 10_000, offsetMs: 9_000), 5_000, "clamped to 5 s")
        XCTAssertEqual(LyricsOffset.clamp(-7_000), -5_000)
        XCTAssertEqual(LyricsOffset.label(0), "In time")
        XCTAssertTrue(LyricsOffset.label(1_500).contains("later"))
        XCTAssertTrue(LyricsOffset.label(-300).contains("earlier"))
    }

    func testOffsetMovesTheWidgetScheduleToo() {
        let lyrics = Lyrics(lines: [LyricLine(timeMs: 10_000, text: "one"), LyricLine(timeMs: 20_000, text: "two")],
                            isSynced: true, attribution: "t", providerID: "t")
        let snap = reading(songA, 5_000, at: 0)
        let plain = LyricsEngine.schedule(lyrics: lyrics, snapshot: snap, now: at(0))
        let later = LyricsEngine.schedule(lyrics: lyrics, snapshot: snap, now: at(0), offsetMs: 2_000)
        XCTAssertEqual(plain.first { $0.line == "one" }?.date, at(5))
        XCTAssertEqual(later.first { $0.line == "one" }?.date, at(7))
    }

    func testBuilderUsesTheClockForMyLyricsAndTheOffset() {
        let lyrics = Lyrics(lines: [LyricLine(timeMs: 0, text: "zero"), LyricLine(timeMs: 10_000, text: "ten"),
                                    LyricLine(timeMs: 12_000, text: "twelve")],
                            isSynced: true, attribution: "t", providerID: "t")
        let snap = reading(songA, 9_000, at: 0)
        var clock = PlaybackClock()
        clock.ingest(reading(songA, 8_000, at: -2))   // earlier reading
        clock.ingest(snap)                             // in time: tiny drift
        var builder = ScreenStateBuilder(isPowerOn: true, channelID: CustomizationModel.myChannel, displayMode: .lyrics,
                                         myName: "Me", mySnapshot: snap, needsConnection: false, connections: [],
                                         friendListening: [:], lyrics: lyrics, artworkFileName: nil,
                                         clock: clock, lyricsOffsetMs: 0)
        XCTAssertEqual(builder.state(at: at(1.5)).lyricLine, "ten")
        builder.lyricsOffsetMs = 2_000
        XCTAssertEqual(builder.state(at: at(1.5)).lyricLine, "zero", "2 s later: still on the first line")
        builder.lyricsOffsetMs = -2_000
        XCTAssertEqual(builder.state(at: at(1.5)).lyricLine, "twelve")
    }

    // MARK: Real audio

    /// Plays a tone track generated here (no third-party audio, so no rights
    /// issue), feeds the player's position to the clock as Spotify-style
    /// readings once a second, and checks the clock against the real audio
    /// position in between.
    func testClockFollowsRealAudioPlayback() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sync-test-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeToneTrack(to: url, seconds: 5)
        let player = try AVAudioPlayer(contentsOf: url)
        player.volume = 0
        guard player.prepareToPlay(), player.play() else {
            throw XCTSkip("Audio output isn't available on this simulator")
        }
        defer { player.stop() }
        let track = TrackInfo(id: "tone", title: "Tone", artist: "Test", album: "", artworkURL: nil,
                              durationMs: Int(player.duration * 1000), spotifyURL: nil)
        var clock = PlaybackClock()
        var lastReading = Date.distantPast
        var worst = 0
        let end = Date().addingTimeInterval(3.5)
        while Date() < end {
            let now = Date()
            let audioMs = Int(player.currentTime * 1000)
            if now.timeIntervalSince(lastReading) >= 1 {
                clock.ingest(PlaybackSnapshot(track: track, isPlaying: true, progressMs: audioMs, capturedAt: now, source: .spotify))
                lastReading = now
            } else if clock.trackID != nil {
                worst = max(worst, abs(clock.positionMs(at: now) - audioMs))
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        XCTAssertNotNil(clock.trackID)
        XCTAssertLessThan(worst, 120, "clock drifted \(worst) ms from the real audio")
    }

    /// 44.1 kHz mono WAV: a short beep at the start of every second.
    static func writeToneTrack(to url: URL, seconds: Int) throws {
        let rate = 44_100
        var samples = [Int16](repeating: 0, count: rate * seconds)
        for second in 0..<seconds {
            for i in 0..<(rate / 10) {
                let t = Double(i) / Double(rate)
                samples[second * rate + i] = Int16(sin(2 * .pi * 880 * t) * 8_000)
            }
        }
        var data = Data()
        func append<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(bytes))
        for s in samples { append(s) }
        try data.write(to: url)
    }
}

/// Deterministic random numbers for repeatable simulations.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let f = pow(10, Double(places))
        return (self * f).rounded() / f
    }
}

/// A licensed provider plugs in through `LyricsProvider` alone: no change to
/// the engine, styles, sync or rendering.
final class LyricsProviderPlugInTests: XCTestCase {
    struct StandInLicensedProvider: LyricsProvider {
        let id = "licensed-stand-in"
        let displayName = "Licensed provider (test stand-in)"
        func lyrics(for track: TrackInfo) async throws -> Lyrics? {
            guard track.id == "spotify:track:arabic" else { return nil }
            // Original text written for this test (not a real song's lyrics).
            let lrc = "[00:01.00]أدر القرص وابحث عني\n[00:05.50]أغنية صغيرة في هواء المساء"
            return Lyrics(lines: LyricsEngine.parseLRC(lrc), isSynced: true,
                          attribution: "Lyrics licensed from a provider", providerID: id, language: "ar")
        }
    }

    func testAuthorizedProviderFlowsThroughTheExistingEngine() async throws {
        let service = LyricsService(providers: [SampleLyricsProvider(), StandInLicensedProvider()])
        let track = TrackInfo(id: "spotify:track:arabic", title: "T", artist: "A", album: "", artworkURL: nil,
                              durationMs: 200_000, spotifyURL: nil)
        let found = await service.lyrics(for: track)
        let lyrics = try XCTUnwrap(found)
        XCTAssertEqual(lyrics.providerID, "licensed-stand-in")
        XCTAssertEqual(lyrics.language, "ar")
        let p = LyricsEngine.position(in: lyrics, atMs: 6_000, durationMs: 200_000)
        XCTAssertEqual(p.line, "أغنية صغيرة في هواء المساء")
        XCTAssertEqual(LyricText.direction(of: p.line ?? ""), .rightToLeft)
        let demoFound = await service.lyrics(for: DemoCatalog.tracks[0])
        let demo = try XCTUnwrap(demoFound)
        XCTAssertEqual(demo.providerID, "sample", "earlier providers still win for their songs")
    }

    func testDistributedBuildsHaveNoUnauthorizedProvider() {
        let ids = LyricsService.defaultProviderIDs
        XCTAssertEqual(ids, ["sample"], "only the original sample lyrics ship until a licensed provider is added")
        XCTAssertFalse(ids.contains("lrclib"))
    }

    func testPrivateBuildsAddTestLyricsAfterTheSamples() {
        XCTAssertEqual(LyricsService.makeDefaultProviders(privateBuild: true).map(\.id), ["sample", "lrclib"])
        XCTAssertEqual(LyricsService.makeDefaultProviders(privateBuild: false).map(\.id), ["sample"])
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
