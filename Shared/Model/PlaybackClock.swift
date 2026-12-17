import Foundation

/// Local playback clock for lyrics. Spotify only reports the position now and
/// then (App Remote pushes on changes, polling every few seconds), so between
/// readings the position is counted forward here.
///
/// - Small differences between our count and a new reading (normal drift,
///   network delay) are corrected smoothly: the clock runs slightly faster or
///   slower for a moment instead of jumping, and never goes backwards.
/// - Seeks, pauses, resumes and track changes resynchronize immediately.
/// - Readings older than the one we have are ignored (out-of-order replies).
struct PlaybackClock: Equatable {
    enum Event: Equatable {
        case none
        case start
        case trackChange
        case pause
        case resume
        /// A jump bigger than `seekThresholdMs` (seek, scrub, or a long gap).
        case seek(deltaMs: Int)
        /// Small drift, corrected over `slewSeconds`.
        case drift(deltaMs: Int)
        case stopped
        case ignoredOutOfOrder
    }

    /// Larger differences are treated as a seek and applied at once.
    static let seekThresholdMs = 1_500
    /// Smooth correction speed: at most this many ms of correction per second
    /// of playback (the line moves at 0.75×–1.25× speed while correcting).
    static let maxCorrectionPerSecondMs = 250.0
    static let minSlewSeconds: TimeInterval = 0.3

    private(set) var trackID: String?
    private(set) var isPlaying = false
    private(set) var durationMs = 0
    /// Spotify's reported position and the time it was valid.
    private(set) var anchorMs = 0
    private(set) var anchorDate = Date.distantPast
    /// Our displayed position minus the reported one at `anchorDate`; fades to 0.
    private(set) var correctionMs = 0.0
    private(set) var slewSeconds: TimeInterval = minSlewSeconds
    private(set) var lastEvent: Event = .none

    init() {}

    /// Feeds a new reading. `snapshot.capturedAt` is when it was valid.
    mutating func ingest(_ snapshot: PlaybackSnapshot?) {
        guard let snapshot, let track = snapshot.track else {
            if trackID != nil { self = PlaybackClock(); lastEvent = .stopped }
            return
        }
        let reported = min(max(snapshot.progressMs, 0), track.durationMs)

        if trackID == nil {
            hardSync(snapshot, reported, event: .start); return
        }
        if track.id != trackID {
            hardSync(snapshot, reported, event: .trackChange); return
        }
        if snapshot.capturedAt < anchorDate {
            lastEvent = .ignoredOutOfOrder; return
        }
        if snapshot.isPlaying != isPlaying {
            hardSync(snapshot, reported, event: snapshot.isPlaying ? .resume : .pause); return
        }
        let shown = positionMs(at: snapshot.capturedAt)
        let delta = shown - reported
        if !snapshot.isPlaying {
            // Paused: a moved position while paused is a seek; show it as is.
            hardSync(snapshot, reported, event: delta == 0 ? .none : .seek(deltaMs: -delta)); return
        }
        if abs(delta) > Self.seekThresholdMs {
            hardSync(snapshot, reported, event: .seek(deltaMs: -delta)); return
        }
        anchorMs = reported
        anchorDate = snapshot.capturedAt
        durationMs = track.durationMs
        correctionMs = Double(delta)
        slewSeconds = max(Self.minSlewSeconds, abs(correctionMs) / Self.maxCorrectionPerSecondMs)
        lastEvent = delta == 0 ? .none : .drift(deltaMs: -delta)
    }

    private mutating func hardSync(_ s: PlaybackSnapshot, _ reported: Int, event: Event) {
        trackID = s.track?.id
        isPlaying = s.isPlaying
        durationMs = s.track?.durationMs ?? 0
        anchorMs = reported
        anchorDate = s.capturedAt
        correctionMs = 0
        slewSeconds = Self.minSlewSeconds
        lastEvent = event
    }

    /// Position to show at `date`, in ms.
    func positionMs(at date: Date) -> Int {
        guard trackID != nil else { return 0 }
        guard isPlaying else { return anchorMs }
        let elapsed = max(0, date.timeIntervalSince(anchorDate))
        let remaining = correctionMs * max(0, 1 - elapsed / slewSeconds)
        let value = Double(anchorMs) + elapsed * 1000 + remaining
        return Int(min(max(value, 0), Double(durationMs)).rounded())
    }

    /// True when this clock describes `snapshot`'s track (so it can be used
    /// instead of the snapshot's own linear estimate).
    func follows(_ snapshot: PlaybackSnapshot?) -> Bool {
        guard let id = snapshot?.track?.id else { return false }
        return id == trackID
    }
}

/// Manual lyrics offset, chosen by the user when lyrics feel early or late.
enum LyricsOffset {
    static let range = -5_000...5_000
    static let step = 100

    static func clamp(_ ms: Int) -> Int { min(max(ms, range.lowerBound), range.upperBound) }

    /// Positive = lyrics appear later; negative = earlier.
    static func lyricTime(positionMs: Int, offsetMs: Int) -> Int { positionMs - clamp(offsetMs) }

    static func label(_ ms: Int) -> String {
        let v = Double(clamp(ms)) / 1000
        if ms == 0 { return "In time" }
        return String(format: "%@%.1f s (%@)", v > 0 ? "+" : "−", abs(v), v > 0 ? "later" : "earlier")
    }
}
