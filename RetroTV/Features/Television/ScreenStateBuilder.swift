import CoreGraphics
import Foundation
import ImageIO

/// A channel on the TV: "01 Me", then one per connected friend.
struct Channel: Identifiable, Hashable {
    var id: String
    var number: Int
    var name: String
    var isMe: Bool
    var isDemo: Bool
    var status: String

    var label: String { String(format: "%02d", number) }
}

/// Pure function from app state to what the screen shows. Used for the live
/// screen (every tick), the widget state and the unit tests.
struct ScreenStateBuilder {
    var isPowerOn: Bool
    var channelID: String
    var displayMode: ScreenDisplayMode
    var myName: String
    var mySnapshot: PlaybackSnapshot?
    var needsConnection: Bool
    var connections: [Connection]
    var friendListening: [String: PlaybackSnapshot]
    /// Lyrics for the track on the selected channel.
    var lyrics: Lyrics?
    var artworkFileName: String?
    /// Friends confirmed on the same frequency (from `SameFrequencyDetector`).
    var sameFrequency: [String: SameFrequencyConfidence] = [:]
    var sameFrequencySettings = SameFrequencySettings()
    /// Smooth local clock for my own playback (lyrics only).
    var clock: PlaybackClock? = nil
    /// Manual lyrics offset in ms (positive = later), -5000…5000.
    var lyricsOffsetMs = 0

    static let staleAfter: TimeInterval = 10 * 60
    /// Two players this close in the same song are treated as in sync.
    static let syncTolerance: Int = SameFrequencyRules.standard.toleranceMs

    enum Togetherness: Equatable { case apart, sameSong, inSync }

    /// Instant comparison of my playback with a friend's. Only a hint: the
    /// Same Frequency state needs repeated observations (`SameFrequencyDetector`).
    static func togetherness(mine: PlaybackSnapshot?, theirs: PlaybackSnapshot?, at date: Date) -> Togetherness {
        guard let mine, let theirs, mine.isPlaying, theirs.isPlaying,
              let a = mine.track?.id, a == theirs.track?.id else { return .apart }
        return abs(mine.progress(at: date) - theirs.progress(at: date)) <= syncTolerance ? .inSync : .sameSong
    }

    /// "Jules", "Jules & Alex", "Jules, Alex & 2 more".
    static func names(_ list: [String]) -> String {
        switch list.count {
        case 0: return ""
        case 1: return list[0]
        case 2: return "\(list[0]) & \(list[1])"
        default: return "\(list[0]), \(list[1]) & \(list.count - 2) more"
        }
    }

    /// Friends confirmed on the same frequency as me, in channel order.
    func sameFrequencyPartners() -> [Profile] {
        connections.map(\.friend).filter { sameFrequency[$0.id] != nil }
    }

    private var badge: SharedListeningBadge? {
        sameFrequencySettings.showIndicator
            ? SharedListeningBadge(text: sameFrequencySettings.displayLabel, style: sameFrequencySettings.style) : nil
    }

    var channels: [Channel] {
        var list = [Channel(id: CustomizationModel.myChannel, number: 1, name: "Me", isMe: true, isDemo: false,
                            status: mySnapshot?.isPlaying == true ? "Listening now" : (needsConnection ? "Connect Spotify" : "My music"))]
        for (i, connection) in connections.enumerated() {
            let snapshot = friendListening[connection.friend.id]
            let live = snapshot.map { $0.isPlaying && !$0.isStale(at: .now, maxAge: Self.staleAfter) } ?? false
            var status = live ? "Listening now" : "Offline"
            if sameFrequency[connection.friend.id] != nil {
                status = sameFrequencySettings.displayLabel
            } else if live, Self.togetherness(mine: mySnapshot, theirs: snapshot, at: .now) != .apart {
                status = "Same song as you"
            }
            list.append(Channel(id: connection.friend.id, number: i + 2, name: connection.friend.displayName, isMe: false,
                                isDemo: connection.friend.isDemo, status: status))
        }
        return list
    }

    /// The channel actually shown (falls back to "me" if the friend is gone).
    var resolvedChannelID: String {
        channelID == CustomizationModel.myChannel || connections.contains(where: { $0.friend.id == channelID })
            ? channelID : CustomizationModel.myChannel
    }

    /// The playback on the selected channel, if any.
    var channelSnapshot: PlaybackSnapshot? {
        let id = resolvedChannelID
        if id == CustomizationModel.myChannel { return mySnapshot }
        guard let snapshot = friendListening[id], !snapshot.isStale(at: .now, maxAge: Self.staleAfter) else { return nil }
        return snapshot
    }

    func state(at date: Date) -> ScreenState {
        guard isPowerOn else { return .off }
        let id = resolvedChannelID
        if id == CustomizationModel.myChannel {
            if needsConnection { return .connect }
            guard let snapshot = mySnapshot, let track = snapshot.track else { return .noSignal }
            var state = ScreenState(kind: .song, channelLabel: "My channel", title: track.title, subtitle: track.artist,
                                    track: track, displayMode: displayMode, isSimulated: snapshot.source == .simulated,
                                    artworkFileName: artworkFileName)
            if !snapshot.isPlaying {
                state.channelLabel = "My channel • paused"
            } else {
                let partners = sameFrequencyPartners().map(\.displayName)
                if !partners.isEmpty {
                    state.kind = .together
                    state.channelLabel = "My channel · with \(Self.names(partners))"
                    state.sharedListening = badge
                }
            }
            applyLyrics(to: &state, snapshot: snapshot, at: date)
            return state
        }

        let friend = connections.first { $0.friend.id == id }?.friend
        let name = friend?.displayName ?? "Friend"
        guard let snapshot = friendListening[id], let track = snapshot.track,
              !snapshot.isStale(at: date, maxAge: Self.staleAfter) else {
            var idle = ScreenState.noSignal
            idle.subtitle = "\(name) is offline"
            idle.isSimulated = friend?.isDemo ?? false
            return idle
        }
        let simulated = snapshot.source == .simulated || (friend?.isDemo ?? false)
        var state: ScreenState
        if sameFrequency[id] != nil {
            state = ScreenState(kind: .together, channelLabel: "You + \(name)",
                                title: track.title, subtitle: track.artist, track: track, displayMode: displayMode,
                                isSimulated: simulated, artworkFileName: artworkFileName)
            state.sharedListening = badge
        } else if Self.togetherness(mine: mySnapshot, theirs: snapshot, at: date) != .apart {
            state = ScreenState(kind: .song, channelLabel: "\(name) • same song",
                                title: track.title, subtitle: track.artist, track: track, displayMode: displayMode,
                                isSimulated: simulated, artworkFileName: artworkFileName)
        } else {
            state = ScreenState(kind: .song, channelLabel: "\(name) • \(snapshot.isPlaying ? "on air" : "paused")",
                                title: track.title, subtitle: track.artist, track: track, displayMode: displayMode,
                                isSimulated: simulated, artworkFileName: artworkFileName)
        }
        applyLyrics(to: &state, snapshot: snapshot, at: date)
        return state
    }

    private func applyLyrics(to state: inout ScreenState, snapshot: PlaybackSnapshot, at date: Date) {
        guard displayMode == .lyrics, let lyrics, let track = snapshot.track else { return }
        let position = LyricsEngine.position(in: lyrics, atMs: lyricMs(snapshot, at: date), durationMs: track.durationMs)
        state.lyricLine = position.line ?? "♪"
        state.nextLyricLine = position.next
    }

    /// Lyric time for a snapshot: my own playback uses the smooth local clock;
    /// friends' readings use their linear estimate. Then the manual offset.
    func lyricMs(_ snapshot: PlaybackSnapshot, at date: Date) -> Int {
        let position: Int
        if let clock, snapshot == mySnapshot, clock.follows(snapshot) {
            position = clock.positionMs(at: date)
        } else {
            position = snapshot.progress(at: date)
        }
        return LyricsOffset.lyricTime(positionMs: position, offsetMs: lyricsOffsetMs)
    }

    /// Every synced line and the one playing, for the rolling lyrics style.
    func rollingLyrics(at date: Date) -> RollingLyrics? {
        guard displayMode == .lyrics, let lyrics, lyrics.isSynced,
              let snapshot = channelSnapshot, let track = snapshot.track else { return nil }
        let timed = lyrics.lines.filter { $0.timeMs != nil }
        let position = LyricsEngine.position(in: lyrics, atMs: lyricMs(snapshot, at: date), durationMs: track.durationMs)
        return RollingLyrics(lines: timed.map(\.text), index: position.index ?? -1)
    }

    /// 0…1 through the current lyric line, for word highlight and typewriter.
    func lineProgress(at date: Date) -> Double {
        guard let lyrics, let snapshot = channelSnapshot, let track = snapshot.track else { return 0 }
        return LyricsEngine.position(in: lyrics, atMs: lyricMs(snapshot, at: date), durationMs: track.durationMs).lineProgress
    }

    /// Lyric schedule and song end, for widget timeline entries.
    func widgetTimeline(at date: Date) -> (schedule: [WidgetLyricEntry], endsAt: Date?) {
        guard isPowerOn, let snapshot = channelSnapshot, let track = snapshot.track, snapshot.isPlaying else { return ([], nil) }
        let remaining = Double(track.durationMs - snapshot.progress(at: date)) / 1000
        let endsAt = date.addingTimeInterval(max(remaining, 0) + 2)
        // Always scheduled when the song has lyrics: the square and wide
        // widgets may use different looks, and the Lock Screen shows lyrics.
        guard let lyrics else { return ([], endsAt) }
        return (LyricsEngine.schedule(lyrics: lyrics, snapshot: snapshot, now: date, offsetMs: lyricsOffsetMs), endsAt)
    }
}

/// Downloads album art for the displayed track and keeps one copy in the App
/// Group so the widget can show it.
@MainActor
final class ArtworkCache {
    private(set) var image: CGImage?
    private(set) var fileName: String?
    private var trackID: String?
    private let store: SharedWidgetStore

    init(store: SharedWidgetStore = .live()) { self.store = store }

    /// Returns true when the image changed.
    func load(for track: TrackInfo?) async -> Bool {
        guard track?.id != trackID else { return false }
        trackID = track?.id
        guard let track, let url = track.artworkURL else { return set(nil, nil) }
        guard let response = try? await URLSession.shared.data(from: url), trackID == track.id,
              let source = CGImageSourceCreateWithData(response.0 as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 320,
              ] as CFDictionary) else { return set(nil, nil) }
        let name = "artwork-\(track.id.filter { $0.isLetter || $0.isNumber }.prefix(40)).jpg"
        if let jpeg = SharedWidgetStore.jpegData(image) { try? store.writeMedia(jpeg, fileName: name) }
        return set(image, name)
    }

    private func set(_ image: CGImage?, _ name: String?) -> Bool {
        if let old = fileName, old != name { store.removeMedia(old) }
        self.image = image
        fileName = name
        return true
    }
}
