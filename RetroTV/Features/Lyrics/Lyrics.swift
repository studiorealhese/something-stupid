import Foundation

/// One line of lyrics. `timeMs` is nil for unsynced lyrics.
struct LyricLine: Codable, Hashable {
    var timeMs: Int?
    var text: String
}

struct Lyrics: Codable, Hashable {
    var lines: [LyricLine]
    var isSynced: Bool
    /// Shown under the lyrics, as licences usually require.
    var attribution: String
    var providerID: String
}

/// A source of lyrics. Real providers must be licensed for display (e.g. a
/// Musixmatch or LyricFind commercial agreement). The Spotify Web API offers
/// no lyrics, and scraping Spotify's in-app lyrics is not allowed.
protocol LyricsProvider {
    var id: String { get }
    var displayName: String { get }
    func lyrics(for track: TrackInfo) async throws -> Lyrics?
}

/// Original placeholder lyrics written for this app, used with the demo tracks.
struct SampleLyricsProvider: LyricsProvider {
    let id = "sample"
    let displayName = "Sample lyrics (original text)"

    func lyrics(for track: TrackInfo) async throws -> Lyrics? {
        DemoCatalog.lyrics[track.id]
    }
}

/// Tries providers in order and caches results per track.
actor LyricsService {
    private let providers: [LyricsProvider]
    private var cache: [String: Lyrics?] = [:]

    /// Only the original sample lyrics for the demo songs. Spotify's Developer
    /// Policy forbids combining Spotify content with lyrics from another
    /// service (III.5) and syncing Spotify audio with visuals (III.6), so
    /// real Spotify songs show no lyrics. The LRCLIB test source was removed.
    init(providers: [LyricsProvider] = [SampleLyricsProvider()]) {
        self.providers = providers
    }

    func lyrics(for track: TrackInfo) async -> Lyrics? {
        if let cached = cache[track.id] { return cached }
        var found: Lyrics?
        for provider in providers {
            if let lyrics = try? await provider.lyrics(for: track), !lyrics.lines.isEmpty {
                found = lyrics
                break
            }
        }
        // Only successes are cached, so a song missed while offline is retried later.
        if let found { cache[track.id] = found }
        return found
    }
}

/// Pure timing math for synced lyrics, shared by the screen and the widget schedule.
enum LyricsEngine {
    struct Position: Equatable {
        var index: Int?
        var line: String?
        var next: String?
        /// 0…1 through the current line.
        var lineProgress: Double
    }

    static func position(in lyrics: Lyrics, atMs ms: Int, durationMs: Int) -> Position {
        guard lyrics.isSynced else {
            // Unsynced: show the first two lines; no pretend timing.
            return Position(index: lyrics.lines.isEmpty ? nil : 0, line: lyrics.lines.first?.text,
                            next: lyrics.lines.dropFirst().first?.text, lineProgress: 0)
        }
        let timed = lyrics.lines.filter { $0.timeMs != nil }
        guard let index = timed.lastIndex(where: { ($0.timeMs ?? 0) <= ms }) else {
            return Position(index: nil, line: nil, next: timed.first?.text, lineProgress: 0)
        }
        let start = timed[index].timeMs ?? 0
        let end = index + 1 < timed.count ? (timed[index + 1].timeMs ?? durationMs) : max(durationMs, start + 1)
        let progress = Double(ms - start) / Double(max(end - start, 1))
        return Position(index: index, line: timed[index].text,
                        next: index + 1 < timed.count ? timed[index + 1].text : nil,
                        lineProgress: min(max(progress, 0), 1))
    }

    /// Upcoming lines as wall-clock dates, for widget timeline entries.
    static func schedule(lyrics: Lyrics, snapshot: PlaybackSnapshot, now: Date = .now, horizon: TimeInterval = 10 * 60, limit: Int = 36) -> [WidgetLyricEntry] {
        guard lyrics.isSynced, snapshot.isPlaying, let track = snapshot.track else { return [] }
        let nowMs = snapshot.progress(at: now)
        let timed = lyrics.lines.filter { $0.timeMs != nil && !$0.text.isEmpty }
        var result: [WidgetLyricEntry] = []
        // The line already showing, pinned to "now".
        if let current = timed.lastIndex(where: { ($0.timeMs ?? 0) <= nowMs }) {
            result.append(WidgetLyricEntry(date: now, line: timed[current].text,
                                           next: current + 1 < timed.count ? timed[current + 1].text : nil))
        }
        for (i, line) in timed.enumerated() {
            guard let t = line.timeMs, t > nowMs, t <= track.durationMs else { continue }
            let date = now.addingTimeInterval(Double(t - nowMs) / 1000)
            guard date.timeIntervalSince(now) <= horizon else { break }
            result.append(WidgetLyricEntry(date: date, line: line.text, next: i + 1 < timed.count ? timed[i + 1].text : nil))
            if result.count >= limit { break }
        }
        return result
    }

    /// Parses LRC text ("[mm:ss.xx] line"), the common synced-lyrics format.
    static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw)
            var times: [Int] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let ms = parseTimestamp(String(tag)) { times.append(ms) }
                rest = rest[rest.index(after: close)...]
            }
            let body = rest.trimmingCharacters(in: .whitespaces)
            for t in times { lines.append(LyricLine(timeMs: t, text: body)) }
        }
        return lines.sorted { ($0.timeMs ?? 0) < ($1.timeMs ?? 0) }
    }

    static func parseTimestamp(_ tag: String) -> Int? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Double(parts[1]) else { return nil }
        return minutes * 60_000 + Int((seconds * 1000).rounded())
    }
}

/// Fictional demo tracks with original lyrics, so every screen state can be
/// tried without Spotify. Everything from here is labelled "Demo" in the UI.
enum DemoCatalog {
    static let tracks: [TrackInfo] = [
        TrackInfo(id: "demo-little-song", title: "A little song", artist: "Sample artist", album: "Something Stupid Demos",
                  artworkURL: nil, durationMs: 96_000, spotifyURL: nil),
        TrackInfo(id: "demo-night-is-ours", title: "The night is ours", artist: "The Placeholders", album: "Test Pattern",
                  artworkURL: nil, durationMs: 84_000, spotifyURL: nil),
        TrackInfo(id: "demo-static", title: "Static on channel three", artist: "Rabbit Ears", album: "Test Pattern",
                  artworkURL: nil, durationMs: 72_000, spotifyURL: nil),
    ]

    static let lyrics: [String: Lyrics] = [
        "demo-little-song": synced([
            (2_000, "Turn the dial, find me there"),
            (8_000, "A little song in the evening air"),
            (14_000, "Static hum and a paper heart"),
            (20_000, "Every channel's a place to start"),
            (27_000, "Leave a note in the drawer for me"),
            (33_000, "Folded twice so no one sees"),
            (40_000, "Turn the dial, find me there"),
            (46_000, "A little song in the evening air"),
            (53_000, "Antenna up, the picture's clear"),
            (60_000, "Every word says you were here"),
            (67_000, "Stickers on the TV glass"),
            (74_000, "Little moments made to last"),
            (81_000, "Turn the dial, find me there"),
            (88_000, "A little song, a little song"),
        ]),
        "demo-night-is-ours": synced([
            (1_500, "The night is ours"),
            (6_000, "to remember"),
            (11_000, "Porch light low and the radio on"),
            (17_000, "Humming the parts of a half-learned song"),
            (23_000, "The night is ours"),
            (28_000, "to remember"),
            (34_000, "Fold it up like a letter"),
            (40_000, "Keep it somewhere warm"),
            (46_000, "Out of the rain and the static"),
            (52_000, "Safe from the morning storm"),
            (59_000, "The night is ours"),
            (65_000, "to remember"),
            (72_000, "to remember"),
        ]),
        "demo-static": synced([
            (2_000, "Static on channel three"),
            (8_000, "Snow on the screen, it's only me"),
            (14_000, "Wiggle the wire, tap the side"),
            (20_000, "Hold it still and the picture's right"),
            (28_000, "Static on channel three"),
            (34_000, "Waiting for you to tune to me"),
            (42_000, "Rabbit ears and a lamp on low"),
            (48_000, "Every station I used to know"),
            (56_000, "Static on channel three"),
            (63_000, "Static, static, you and me"),
        ]),
    ]

    private static func synced(_ lines: [(Int, String)]) -> Lyrics {
        Lyrics(lines: lines.map { LyricLine(timeMs: $0.0, text: $0.1) }, isSynced: true,
               attribution: "Original sample text, written for Something Stupid", providerID: "sample")
    }
}
