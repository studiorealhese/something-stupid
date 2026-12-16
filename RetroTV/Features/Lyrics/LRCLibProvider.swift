import Foundation

/// TEST-ONLY lyrics source: LRCLIB (lrclib.net), a free, community-run
/// database of synced lyrics. Its licensing for commercial display is unclear,
/// so it must be replaced by a licensed provider (Musixmatch / LyricFind)
/// before a public release. Only the song title, artist, album and duration
/// are sent; nothing about the user.
struct LRCLibProvider: LyricsProvider {
    let id = "lrclib"
    let displayName = "LRCLIB (test only)"
    var session: URLSession = .shared

    static let enabledKey = "lyrics.lrclibEnabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    func lyrics(for track: TrackInfo) async throws -> Lyrics? {
        guard Self.isEnabled, !track.id.hasPrefix("demo-") else { return nil }
        let artist = track.artist.components(separatedBy: ", ").first ?? track.artist
        let seconds = Int((Double(track.durationMs) / 1000).rounded())

        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [
            .init(name: "track_name", value: track.title),
            .init(name: "artist_name", value: artist),
            .init(name: "album_name", value: track.album),
            .init(name: "duration", value: String(seconds)),
        ]
        if let data = try await fetch(exact.url!), let record = try? JSONDecoder().decode(Record.self, from: data),
           let lyrics = Self.lyrics(from: record) {
            return lyrics
        }

        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [.init(name: "track_name", value: track.title), .init(name: "artist_name", value: artist)]
        guard let data = try await fetch(search.url!),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return nil }
        return Self.best(records, durationSeconds: Double(seconds)).flatMap(Self.lyrics(from:))
    }

    /// Prefers synced lyrics whose duration is within 3 s of the track.
    static func best(_ records: [Record], durationSeconds: Double) -> Record? {
        let close = records.filter { abs(($0.duration ?? -100) - durationSeconds) <= 3 && $0.instrumental != true }
        return close.first { !($0.syncedLyrics ?? "").isEmpty } ?? close.first { !($0.plainLyrics ?? "").isEmpty }
    }

    static func lyrics(from record: Record) -> Lyrics? {
        if record.instrumental == true { return nil }
        if let synced = record.syncedLyrics, !synced.isEmpty {
            let lines = LyricsEngine.parseLRC(synced)
            if !lines.isEmpty {
                return Lyrics(lines: lines, isSynced: true, attribution: "Lyrics: LRCLIB (test)", providerID: "lrclib")
            }
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            let lines = plain.components(separatedBy: .newlines).map { LyricLine(timeMs: nil, text: $0) }
            return Lyrics(lines: lines, isSynced: false, attribution: "Lyrics: LRCLIB (test)", providerID: "lrclib")
        }
        return nil
    }

    private func fetch(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("SomethingStupid-TestBuild/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        return http.statusCode == 200 ? data : nil
    }
}
