import Foundation
import os

/// A small, exportable log of everything the Spotify integration does, for
/// testing on a real iPhone (Settings → Diagnostics → Spotify log).
///
/// Never log tokens, codes, verifiers or Authorization headers: only
/// endpoints, HTTP status codes, Spotify IDs and our own decisions.
final class SpotifyLog: @unchecked Sendable {
    static let shared = SpotifyLog()

    struct Entry: Codable, Hashable, Identifiable {
        var id = UUID()
        var at: Date
        var category: String
        var message: String

        var line: String {
            "\(Self.formatter.string(from: at)) [\(category)] \(message)"
        }

        static let formatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
            return f
        }()
    }

    static let capacity = 400

    private let lock = NSLock()
    private let writeQueue = DispatchQueue(label: "spotify-log.write", qos: .utility)
    private var buffer: [Entry]
    private let fileURL: URL?
    private let logger = Logger(subsystem: "com.studiorealhese.retrotv", category: "spotify")

    init(fileURL: URL? = SpotifyLog.defaultFileURL) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            buffer = Array(saved.suffix(Self.capacity))
        } else {
            buffer = []
        }
    }

    static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("spotify-log.json")
    }

    /// Adds a line. `category` is a short tag: auth, api, poll, remote, gift…
    func add(_ category: String, _ message: String) {
        let entry = Entry(at: .now, category: category, message: Self.redact(message))
        logger.info("[\(category, privacy: .public)] \(entry.message, privacy: .public)")
        lock.lock()
        buffer.append(entry)
        if buffer.count > Self.capacity { buffer.removeFirst(buffer.count - Self.capacity) }
        let snapshot = buffer
        lock.unlock()
        persist(snapshot)
    }

    var entries: [Entry] {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }

    /// Plain text for sharing (newest last).
    var exportText: String {
        let header = "Something Stupid · Spotify log · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))\n"
        return header + entries.map(\.line).joined(separator: "\n")
    }

    func clear() {
        lock.lock(); buffer = []; lock.unlock()
        persist([])
    }

    /// Belt and braces: strips anything that looks like a bearer token or an
    /// OAuth parameter, in case a caller logs a URL or a response body.
    static func redact(_ text: String) -> String {
        var out = text
        let patterns = [
            #"(?i)(bearer)\s+[A-Za-z0-9\-\._~\+/]+=*"#,
            #"(?i)(access_token|refresh_token|code|code_verifier)=[^&\s#]+"#,
            #"(?i)"(access_token|refresh_token)"\s*:\s*"[^"]*""#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1=<redacted>")
        }
        return out
    }

    private func persist(_ entries: [Entry]) {
        guard let fileURL else { return }
        writeQueue.async {
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(entries) {
                try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }
}
