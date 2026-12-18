import Foundation

extension AppModel {
    /// What my device's screen shows now, in the redesign's terms. Built on
    /// the existing `ScreenStateBuilder` (Spotify, demo songs, freshness and
    /// Same Frequency rules stay exactly as before).
    func screenContent(at date: Date = .now) -> ScreenContent {
        let state = screenBuilder.state(at: date)
        let snapshot = music.snapshot
        switch state.kind {
        case .connect:
            return .connect
        case .off, .idle:
            var idle = ScreenContent.idle
            if music.isSpotifyConnected, snapshot?.track != nil, snapshot?.isPlaying == false { idle.title = "Paused" }
            return idle
        case .song, .together:
            var content = ScreenContent(kind: .song, title: state.title, subtitle: state.subtitle,
                                        isPlaying: snapshot?.isPlaying ?? false, isSimulated: state.isSimulated,
                                        artworkFileName: state.artworkFileName,
                                        capturedAt: snapshot?.capturedAt ?? date)
            if state.kind == .together || state.sharedListening != nil,
               let id = sameFrequency.confirmedFriendIDs.first, let friend = social.friend(id) {
                content.sharedWith = friend.displayName
            }
            // Also when another device (in the other widget shape) shows the lyrics.
            content.lyricLanguage = channelLyrics?.language
            if customization.currentLook.style == .lyrics {
                if let line = state.lyricLine {
                    content.lyricLine = line
                    content.nextLyricLine = state.nextLyricLine
                    content.lineProgress = screenBuilder.lineProgress(at: date)
                } else {
                    content.lyricsNote = Self.noLyricsNote(simulated: state.isSimulated, testLyrics: TestLyrics.isActive)
                }
            }
            return content
        }
    }
}

extension AppModel {
    /// Honest reason a song has no lyrics on screen.
    nonisolated static func noLyricsNote(simulated: Bool, testLyrics: Bool = false) -> String {
        if simulated { return "No lyrics for this demo song" }
        if testLyrics { return "No synced lyrics found for this song (test lyrics)" }
        return "Lyrics for Spotify songs need a licensed lyrics partner (not available yet)"
    }
}
