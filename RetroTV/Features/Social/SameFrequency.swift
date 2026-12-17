import Foundation

// MARK: - Same Frequency
//
// Spotify has no public API for Jams or for "who is listening with whom", so
// Same Frequency is our own estimate: two authorised friends who both share
// their listening are compared on track ID, play state and estimated position.
// It never claims that an official Spotify Jam exists; it only says you are
// listening to the same thing at the same moment.
//
// How a session forms and ends (all numbers live in `SameFrequencyRules`):
//  1. A *reading* compares my latest snapshot with a friend's. Both must be
//     playing, on the same track ID, with estimated positions ≤ 5 s apart.
//  2. Readings only count as *observations* when both sides are fresh
//     (mine ≤ 30 s old, theirs ≤ 60 s old) and at least 3 s apart.
//  3. A session is *confirmed* after 3 matching observations spanning ≥ 10 s
//     that include ≥ 2 different reports from the friend, so one stale
//     extrapolated sample can never confirm on its own.
//  4. Confidence becomes *strong* once the session survives a track change
//     (you both moved on to the next song together).
//  5. Two diverging observations in a row end a confirmed session. Different
//     songs right around a song change don't count (one side just hasn't
//     reported the new song yet). A candidate ends on the first divergence.
//  6. With no usable observation for 90 s (stale data, rate limits, the
//     friend closed the app) the session is lost.

struct SameFrequencyRules: Equatable {
    /// Largest difference between the two estimated positions.
    var toleranceMs: Int = 5_000
    var minObservations: Int = 3
    var minFriendReports: Int = 2
    var minSpan: TimeInterval = 10
    /// Readings closer together than this are not separate observations.
    var minGap: TimeInterval = 3
    /// My own snapshot must be newer than this (Spotify polls every 5–15 s).
    var maxMyAge: TimeInterval = 30
    /// A friend's report must be newer than this (they republish every 8–30 s
    /// and we fetch every 5–20 s).
    var maxFriendAge: TimeInterval = 60
    /// With no usable observation for this long, a session is dropped.
    var lostAfter: TimeInterval = 90
    /// Consecutive diverging observations that end a confirmed session.
    var missesToEnd: Int = 2

    static let standard = SameFrequencyRules()
}

enum SameFrequencyConfidence: Int, Codable, Comparable {
    /// Matching, not yet confirmed. Never shown to the user.
    case candidate
    /// Confirmed by repeated fresh observations.
    case confirmed
    /// Confirmed across at least one track change.
    case strong

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var isConfirmed: Bool { self >= .confirmed }

    var displayName: String {
        switch self {
        case .candidate: return "Checking…"
        case .confirmed: return "Confirmed"
        case .strong: return "Strong (matched across songs)"
        }
    }
}

struct SameFrequencySession: Equatable {
    var friendID: String
    var startedAt: Date
    var lastMatchAt: Date
    var observations: Int
    var friendReports: Int
    var lastFriendReport: Date
    /// Distinct tracks matched in this session, in order.
    var trackIDs: [String]
    var misses: Int
    var lastDifferenceMs: Int
    var confidence: SameFrequencyConfidence
}

enum SameFrequencyEvent: Equatable {
    case started(friendID: String)
    case ended(friendID: String)
}

/// One comparison of two snapshots, before freshness rules.
enum SameFrequencyReading: Equatable {
    case match(differenceMs: Int, trackID: String)
    case notPlaying
    case differentTrack
    case drift(differenceMs: Int)
    case noData

    var isMatch: Bool {
        if case .match = self { return true }
        return false
    }
}

struct SameFrequencyDetector: Equatable {
    var rules: SameFrequencyRules = .standard
    private(set) var sessions: [String: SameFrequencySession] = [:]
    private(set) var lastObservation: [String: Date] = [:]
    /// Last reading per friend (for diagnostics).
    private(set) var lastReading: [String: SameFrequencyReading] = [:]

    init(rules: SameFrequencyRules = .standard) {
        self.rules = rules
    }

    /// Instant comparison: same track, both playing, positions within tolerance.
    static func compare(mine: PlaybackSnapshot?, theirs: PlaybackSnapshot?, at date: Date,
                        rules: SameFrequencyRules = .standard) -> SameFrequencyReading {
        guard let mine, let theirs, let a = mine.track?.id, let b = theirs.track?.id else { return .noData }
        guard mine.isPlaying, theirs.isPlaying else { return .notPlaying }
        guard a == b else { return .differentTrack }
        let difference = abs(mine.progress(at: date) - theirs.progress(at: date))
        return difference <= rules.toleranceMs ? .match(differenceMs: difference, trackID: a) : .drift(differenceMs: difference)
    }

    /// Friends with a confirmed session, longest-running first.
    var confirmedFriendIDs: [String] {
        sessions.values.filter { $0.confidence.isConfirmed }
            .sorted { ($0.startedAt, $0.friendID) < ($1.startedAt, $1.friendID) }
            .map(\.friendID)
    }

    /// Confirmed confidence per friend (candidates left out).
    var confirmed: [String: SameFrequencyConfidence] {
        sessions.compactMapValues { $0.confidence.isConfirmed ? $0.confidence : nil }
    }

    /// True while something is being checked or is live: poll friends faster.
    var hasCandidates: Bool { sessions.values.contains { !$0.confidence.isConfirmed } }
    var isActive: Bool { !sessions.isEmpty }

    func session(for friendID: String) -> SameFrequencySession? { sessions[friendID] }

    mutating func reset() {
        sessions = [:]
        lastObservation = [:]
        lastReading = [:]
    }

    /// Feeds the latest snapshots. Returns sessions that became confirmed or
    /// ended (confirmed ones only; candidates come and go silently).
    mutating func observe(mine: PlaybackSnapshot?, friends: [String: PlaybackSnapshot], at date: Date) -> [SameFrequencyEvent] {
        var events: [SameFrequencyEvent] = []
        let ids = Set(friends.keys).union(sessions.keys).sorted()
        for id in ids {
            let theirs = friends[id]
            let reading = Self.compare(mine: mine, theirs: theirs, at: date, rules: rules)
            lastReading[id] = reading

            // Stale or missing data: no observation, but a session expires.
            let myAge = mine.map { date.timeIntervalSince($0.capturedAt) } ?? .infinity
            let theirAge = theirs.map { date.timeIntervalSince($0.capturedAt) } ?? .infinity
            if reading == .noData || myAge > rules.maxMyAge || theirAge > rules.maxFriendAge {
                if let session = sessions[id], date.timeIntervalSince(session.lastMatchAt) > rules.lostAfter {
                    end(id, &events)
                }
                continue
            }
            if let last = lastObservation[id], date.timeIntervalSince(last) < rules.minGap { continue }
            lastObservation[id] = date

            switch reading {
            case .match(let difference, let trackID):
                let report = theirs?.capturedAt ?? date
                if var session = sessions[id] {
                    session.observations += 1
                    if report != session.lastFriendReport {
                        session.friendReports += 1
                        session.lastFriendReport = report
                    }
                    if session.trackIDs.last != trackID { session.trackIDs.append(trackID) }
                    session.misses = 0
                    session.lastMatchAt = date
                    session.lastDifferenceMs = difference
                    let before = session.confidence
                    session.confidence = confidence(of: session, at: date)
                    sessions[id] = session
                    if !before.isConfirmed && session.confidence.isConfirmed { events.append(.started(friendID: id)) }
                } else {
                    sessions[id] = SameFrequencySession(friendID: id, startedAt: date, lastMatchAt: date, observations: 1,
                                                        friendReports: 1, lastFriendReport: report, trackIDs: [trackID],
                                                        misses: 0, lastDifferenceMs: difference, confidence: .candidate)
                }
            default:
                guard var session = sessions[id] else { continue }
                // Around a song change one side's report may predate the
                // change: that's "can't tell yet", not a divergence.
                if reading == .differentTrack, Self.isTrackChange(mine: mine, theirs: theirs, at: date, rules: rules) { continue }
                session.misses += 1
                if !session.confidence.isConfirmed || session.misses >= rules.missesToEnd {
                    end(id, &events)
                } else {
                    sessions[id] = session
                }
            }
        }
        return events
    }

    /// True when two different tracks are explained by a song change that one
    /// side hasn't reported yet: the friend's song should be ending, or one
    /// of us started the new song after the other's last report.
    static func isTrackChange(mine: PlaybackSnapshot?, theirs: PlaybackSnapshot?, at date: Date, rules: SameFrequencyRules = .standard) -> Bool {
        guard let mine, let theirs, let theirTrack = theirs.track, mine.track != nil else { return false }
        let slack = Double(rules.toleranceMs)
        let theirRemaining = Double(theirTrack.durationMs - theirs.progress(at: date))
        if theirRemaining <= slack { return true }
        let myRemaining = Double((mine.track?.durationMs ?? 0) - mine.progress(at: date))
        if myRemaining <= slack { return true }
        let theirAgeMs = max(date.timeIntervalSince(theirs.capturedAt), 0) * 1000
        let myAgeMs = max(date.timeIntervalSince(mine.capturedAt), 0) * 1000
        if Double(mine.progress(at: date)) <= theirAgeMs + slack { return true }
        if Double(theirs.progress(at: date)) <= myAgeMs + slack { return true }
        return false
    }

    private func confidence(of session: SameFrequencySession, at date: Date) -> SameFrequencyConfidence {
        let confirmed = session.observations >= rules.minObservations
            && session.friendReports >= rules.minFriendReports
            && date.timeIntervalSince(session.startedAt) >= rules.minSpan
        guard confirmed || session.confidence.isConfirmed else { return .candidate }
        return session.trackIDs.count >= 2 ? .strong : .confirmed
    }

    private mutating func end(_ id: String, _ events: inout [SameFrequencyEvent]) {
        if let session = sessions.removeValue(forKey: id), session.confidence.isConfirmed {
            events.append(.ended(friendID: id))
        }
        lastObservation[id] = nil
    }
}

// MARK: - Settings

/// The user's choices for Same Frequency. Stored on this iPhone only.
struct SameFrequencySettings: Codable, Equatable {
    /// Compare my listening with friends' at all.
    var detectionEnabled = true
    /// Show the indicator on the TV screen and the widget.
    var showIndicator = true
    /// In-app banner and notification when a session starts.
    var alertsEnabled = true
    var label: String = SameFrequencySettings.presets[0]
    var style: SharedListeningBadge.Style = .pill

    static let presets = ["Same frequency ♡", "Listening together", "On the same wave", "Tuned in together"]
    static let maxLabelLength = 24

    var displayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.presets[0] : String(trimmed.prefix(Self.maxLabelLength))
    }

    private enum CodingKeys: String, CodingKey { case detectionEnabled, showIndicator, alertsEnabled, label, style }

    init() {}

    /// Tolerates missing keys so future settings never reset the user's choices.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        detectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .detectionEnabled) ?? true
        showIndicator = try c.decodeIfPresent(Bool.self, forKey: .showIndicator) ?? true
        alertsEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertsEnabled) ?? true
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? Self.presets[0]
        style = (try? c.decodeIfPresent(SharedListeningBadge.Style.self, forKey: .style)) ?? .pill
    }

    static func load(from defaults: UserDefaults) -> SameFrequencySettings {
        guard let data = defaults.data(forKey: "sameFrequency.settings"),
              let value = try? JSONDecoder().decode(SameFrequencySettings.self, from: data) else { return SameFrequencySettings() }
        return value
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "sameFrequency.settings") }
    }
}

/// A banner shown in the app when a Same Frequency session starts.
struct SameFrequencyBanner: Identifiable, Equatable {
    let id = UUID()
    var text: String
}
