import XCTest
@testable import RetroTV

/// Pure logic behind real Spotify playback and gifts. Real playback itself
/// can only be verified on an iPhone (see docs/SPOTIFY_INTEGRATION_REPORT.md).
final class SpotifyIntegrationTests: XCTestCase {
    func testScopesIncludeAppRemoteAndNoPublicPlaylists() {
        XCTAssertTrue(SpotifyConfig.scopes.contains(SpotifyConfig.appRemoteScope))
        XCTAssertTrue(SpotifyConfig.scopes.contains("user-read-playback-state"), "devices list needs it")
        XCTAssertFalse(SpotifyConfig.scopes.contains("playlist-modify-public"))
        XCTAssertFalse(SpotifyConfig.scopes.contains("user-read-private"), "we never need email/country/product")
    }

    func testPlayBodyForTracksAndContext() throws {
        let tracks = try XCTUnwrap(JSONSerialization.jsonObject(with: SpotifyAPI.playBody(.tracks(["spotify:track:a", "spotify:track:b"]))) as? [String: Any])
        XCTAssertEqual(tracks["uris"] as? [String], ["spotify:track:a", "spotify:track:b"])
        XCTAssertEqual(tracks["position_ms"] as? Int, 0)
        XCTAssertNil(tracks["context_uri"])

        let playlist = try XCTUnwrap(JSONSerialization.jsonObject(with: SpotifyAPI.playBody(.context("spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"))) as? [String: Any])
        XCTAssertEqual(playlist["context_uri"] as? String, "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertNil(playlist["uris"])
    }

    func testPlayBodyCapsLongTrackLists() throws {
        let uris = (0..<150).map { "spotify:track:\($0)" }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: SpotifyAPI.playBody(.tracks(uris))) as? [String: Any])
        XCTAssertEqual((body["uris"] as? [String])?.count, 100)
    }

    func testPrimaryURI() {
        XCTAssertEqual(SpotifyAPI.PlayTarget.tracks(["spotify:track:x", "spotify:track:y"]).primaryURI, "spotify:track:x")
        XCTAssertEqual(SpotifyAPI.PlayTarget.context("spotify:playlist:p").primaryURI, "spotify:playlist:p")
        XCTAssertNil(SpotifyAPI.PlayTarget.tracks([]).primaryURI)
    }

    func testPickDevicePrefersActiveThenPhoneAndSkipsRestricted() throws {
        let json = #"""
        {"devices":[
          {"id":"tv","name":"Living room","type":"TV","is_active":false,"is_restricted":true},
          {"id":"mac","name":"MacBook","type":"Computer","is_active":false,"is_restricted":false},
          {"id":"phone","name":"iPhone","type":"Smartphone","is_active":false,"is_restricted":false}
        ]}
        """#
        let devices = try SpotifyAPI.parseDevices(Data(json.utf8))
        XCTAssertEqual(devices.count, 3)
        XCTAssertEqual(SpotifyAPI.pickDevice(devices)?.id, "phone")

        let active = #"{"devices":[{"id":"phone","name":"iPhone","type":"Smartphone","is_active":false},{"id":"mac","name":"MacBook","type":"Computer","is_active":true}]}"#
        XCTAssertEqual(SpotifyAPI.pickDevice(try SpotifyAPI.parseDevices(Data(active.utf8)))?.id, "mac")

        let onlyRestricted = #"{"devices":[{"id":"tv","name":"TV","type":"TV","is_active":true,"is_restricted":true}]}"#
        XCTAssertNil(SpotifyAPI.pickDevice(try SpotifyAPI.parseDevices(Data(onlyRestricted.utf8))))
        XCTAssertNil(SpotifyAPI.pickDevice([]))
    }

    func testContextIsParsedFromCurrentlyPlaying() throws {
        let json = #"""
        {"is_playing":true,"progress_ms":1000,"currently_playing_type":"track",
         "context":{"type":"playlist","uri":"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"},
         "item":{"id":"4uLU6hMCjMI75M1A2tKUQC","name":"Song","duration_ms":200000,"artists":[{"name":"A"}],"album":{"name":"Al","images":[]}}}
        """#
        let context = try XCTUnwrap(SpotifyAPI.parseContext(Data(json.utf8)))
        XCTAssertEqual(context.type, "playlist")
        XCTAssertEqual(context.uri, "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertNil(SpotifyAPI.parseContext(Data(#"{"is_playing":false,"context":null}"#.utf8)))
    }

    func testRemoteStateTrackID() {
        var state = RemotePlayerState(trackURI: "spotify:track:4uLU6hMCjMI75M1A2tKUQC", title: "S", artist: "A", album: "Al",
                                      durationMs: 1, positionMs: 0, isPaused: false, contextURI: nil, isSong: true)
        XCTAssertEqual(state.trackID, "4uLU6hMCjMI75M1A2tKUQC")
        state.isSong = false
        XCTAssertNil(state.trackID, "ads and podcasts aren't songs")
        state = RemotePlayerState(trackURI: "spotify:episode:x", title: "", artist: "", album: "", durationMs: 1,
                                  positionMs: 0, isPaused: false, contextURI: nil, isSong: true)
        XCTAssertNil(state.trackID)
    }

    func testLogRedactsSecrets() {
        let text = SpotifyLog.redact("Authorization: Bearer BQD.abc-123_x refresh_token=AQAxyz&code=zzz {\"access_token\":\"secret\"}")
        XCTAssertFalse(text.contains("BQD.abc-123_x"))
        XCTAssertFalse(text.contains("AQAxyz"))
        XCTAssertFalse(text.contains("zzz"))
        XCTAssertFalse(text.contains("secret"))
    }

    func testLogKeepsAtMostCapacityEntries() {
        let log = SpotifyLog(fileURL: nil)
        for i in 0..<(SpotifyLog.capacity + 25) { log.add("test", "line \(i)") }
        XCTAssertEqual(log.entries.count, SpotifyLog.capacity)
        XCTAssertEqual(log.entries.last?.message, "line \(SpotifyLog.capacity + 24)")
    }

    func testPlaylistIDFromGiftLinks() {
        XCTAssertEqual(MixtapeDesign.playlistID(from: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc"), "37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertEqual(MixtapeDesign.playlistID(from: "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"), "37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertNil(MixtapeDesign.playlistID(from: "https://example.com/playlist/37i9dQZF1DXcBWIGoYBM5M"))
    }
}
