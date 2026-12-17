import Foundation

/// PRIVATE TESTING ONLY. Real-song lyrics from LRCLIB (lrclib.net), a free
/// community database of synced lyrics, restored from commit 34e1875 at the
/// owner's request so the lyrics engine can be tried with real songs.
///
/// LRCLIB lyrics are not licensed, so this source is locked to development
/// and TestFlight builds: in an App Store build `TestLyrics.isPrivateBuild`
/// is false, the provider is never created and nothing is looked up. A
/// licensed provider (Musixmatch / LyricFind) must replace it before any
/// public release. Only the song title, artist, album and length are sent;
/// nothing about the user.
enum TestLyrics {
    static let enabledKey = "lyrics.lrclibEnabled"

    /// Debug builds, and TestFlight builds (sandbox receipt). Never the App Store.
    static var isPrivateBuild: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }

    /// On by default in private builds; can be switched off in Settings.
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var isActive: Bool { isPrivateBuild && isEnabled }
}

struct LRCLibProvider: LyricsProvider {
    let id = "lrclib"
    let displayName = "LRCLIB (private testing)"
    var session: URLSession = .shared

    struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    func lyrics(for track: TrackInfo) async throws -> Lyrics? {
        guard TestLyrics.isActive, !track.id.hasPrefix("demo-") else { return nil }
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
        request.setValue("SomethingStupid-TestBuild/0.2", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        return http.statusCode == 200 ? data : nil
    }
}
