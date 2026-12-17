import XCTest
@testable import RetroTV

final class CDTests: XCTestCase {
    private let real = MixtapeTrack(id: "0123456789abcdefghijkl", title: "Real", artist: "Band", durationMs: 200_000)
    private let other = MixtapeTrack(id: "abcdefghijkl0123456789", title: "Other", artist: "Band", durationMs: 180_000)

    private func cd(_ kind: CDKind, tracks: [MixtapeTrack] = [], letter: String = "", memories: [CDMemory] = [],
                    playlist: String? = nil) -> MixtapeDraft {
        var draft = MixtapeDraft()
        draft.title = "  us  "
        draft.design.cdKind = kind
        draft.design.letter = letter
        draft.design.memories = memories
        draft.design.playlistURL = playlist
        draft.tracks = tracks
        return draft
    }

    func testSingleHoldsExactlyOneSong() throws {
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.single)))
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.single, tracks: [real, other])))
        let clean = try MixtapeRules.validate(cd(.single, tracks: [real]))
        XCTAssertEqual(clean.title, "us")
        XCTAssertEqual(clean.design.format, .cd)
    }

    func testMixtapeCDTakesAPlaylistLinkOrSongs() throws {
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.mixtape)))
        XCTAssertNoThrow(try MixtapeRules.validate(cd(.mixtape, tracks: [real])))
        let linked = try MixtapeRules.validate(cd(.mixtape, playlist: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc"))
        XCTAssertEqual(linked.design.playlistURL, "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.mixtape, tracks: [real], playlist: "https://example.com/playlist/x")))
    }

    func testPlaylistLinkParsing() {
        XCTAssertEqual(MixtapeDesign.playlistID(from: "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"), "37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertEqual(MixtapeDesign.playlistID(from: "https://open.spotify.com/intl-de/playlist/37i9dQZF1DXcBWIGoYBM5M"),
                       "37i9dQZF1DXcBWIGoYBM5M")
        XCTAssertNil(MixtapeDesign.playlistID(from: "https://open.spotify.com/track/37i9dQZF1DXcBWIGoYBM5M"))
        XCTAssertNil(MixtapeDesign.playlistID(from: "https://evil.example/playlist/37i9dQZF1DXcBWIGoYBM5M"))
        XCTAssertNil(MixtapeDesign.playlistID(from: ""))
    }

    func testMemoryCDNeedsWordsButNoSongs() throws {
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.memory)))
        let clean = try MixtapeRules.validate(cd(.memory, memories: [CDMemory(text: "  noodles  "), CDMemory(text: "   ")]))
        XCTAssertEqual(clean.design.memories.map(\.text), ["noodles"], "blank memories are dropped")
        XCTAssertTrue(clean.tracks.isEmpty)
        XCTAssertNoThrow(try MixtapeRules.validate(cd(.memory, letter: "hi")))
        let long = String(repeating: "a", count: MixtapeRules.maxLetter + 1)
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.memory, letter: long)))
    }

    func testOriginalCDIsNotSendableYet() {
        XCTAssertFalse(CDKind.original.isAvailable)
        XCTAssertThrowsError(try MixtapeRules.validate(cd(.original, tracks: [real])))
    }

    func testPlainMixtapesStillNeedSongs() {
        var draft = MixtapeDraft()
        draft.title = "tape"
        XCTAssertThrowsError(try MixtapeRules.validate(draft))
    }

    func testOldMixtapeDesignsStillDecode() throws {
        let old = #"{"format":"cd","shellColor":{"red":1,"green":1,"blue":1},"labelColor":{"red":0,"green":0,"blue":0},"stickerIDs":["heart"]}"#
        let design = try JSONDecoder().decode(MixtapeDesign.self, from: Data(old.utf8))
        XCTAssertNil(design.cdKind)
        XCTAssertTrue(design.isCD)
        XCTAssertEqual(design.finish, .chrome)
        XCTAssertEqual(design.stickerIDs, ["heart"])
        let empty = try JSONDecoder().decode(MixtapeDesign.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.format, .cassette)
    }

    func testDesignRoundTrips() throws {
        var design = MixtapeDesign()
        design.cdKind = .memory
        design.finish = .glitter
        design.caseStyle = .smoke
        design.memories = [CDMemory(id: "m", text: "hi")]
        let back = try JSONDecoder().decode(MixtapeDesign.self, from: JSONEncoder().encode(design))
        XCTAssertEqual(back, design)
    }

    func testShelfArrangement() {
        let me = Profile(id: "me", displayName: "Me")
        func tape(_ id: String, _ t: TimeInterval) -> Mixtape {
            Mixtape(id: id, sender: me, recipient: me, title: id, dedication: "", design: MixtapeDesign(), tracks: [],
                    createdAt: Date(timeIntervalSince1970: t), openedAt: nil)
        }
        let tapes = [tape("a", 1), tape("b", 2), tape("c", 3)]
        var shelf = CDShelfArrangement()
        XCTAssertEqual(shelf.arranged(tapes).map(\.id), ["c", "b", "a"], "newest first")
        shelf.move("c", by: 1, in: shelf.arranged(tapes))
        XCTAssertEqual(shelf.arranged(tapes).map(\.id), ["b", "c", "a"])
        shelf.hidden.insert("a")
        XCTAssertEqual(shelf.arranged(tapes).map(\.id), ["b", "c"])
        XCTAssertEqual(shelf.arranged(tapes + [tape("d", 4)]).map(\.id), ["d", "b", "c"], "new CDs go on the front")
    }

    @MainActor
    func testSentMemoryPhotosStayOnDevice() async throws {
        let backend = LocalDemoBackend(store: nil)
        _ = try await backend.signUp(displayName: "Sam")
        let friend = try await backend.connections()[0].friend
        let draft = cd(.memory, memories: [CDMemory(text: "x", photoFileName: "photo-1.jpg")])
        let sent = try await backend.sendMixtape(draft, to: friend.id, idempotencyKey: "cd-key-1")
        XCTAssertEqual(sent.design.cdKind, .memory)
        XCTAssertEqual(sent.tracks.count, 0)
    }
}
