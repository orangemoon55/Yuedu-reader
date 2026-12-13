import XCTest
@testable import CodaCore

/// Offline tests of the actual local detail route and queue planner, not text matches.
final class CodaLocalCollectionNavigationTests: XCTestCase {
    private func makeTrack(_ source: ProviderSongSource, id: Int, mid: String? = nil) -> Track {
        let song = ProviderSong(id: id, name: "song-\(id)", artists: "artist", album: "album",
                                coverURL: nil, duration: 60, source: source, qqMid: mid)
        return Track(id: id, song: song, artists: [], album: AlbumRef(id: 0, name: "album", picUrl: nil))
    }
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-navigation-\(UUID().uuidString).json")
    }

    @MainActor func testStablePresentationIdentityDoesNotFollowCollectionWrites() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let presentation = CodaLibraryPresentation.createLocal
        let originalID = presentation.id
        _ = try library.createPlaylist(named: "new")
        _ = try library.toggleFavorite(makeTrack(.netease, id: 41))
        XCTAssertEqual(originalID, CodaLibraryPresentation.createLocal.id)
        XCTAssertEqual(presentation.id, originalID)
        XCTAssertNotEqual(CodaLibraryPresentation.codes(.favorites).id, originalID)
    }

    @MainActor func testLocalRouteResolvesLiveSongsAndReloadInsteadOfFrozenSnapshot() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let playlist = try library.createPlaylist(named: "  本机歌单\n")
        let route = CodaLocalCollection.playlist(playlist.id)
        XCTAssertEqual(route.title(in: library), "本机歌单")
        XCTAssertTrue(route.songs(in: library).isEmpty)
        let track = makeTrack(.netease, id: 42)
        XCTAssertTrue(try library.add(track, to: playlist.id))
        XCTAssertEqual(route.songs(in: library).map(\.identity), [track.musicIdentity])
        let reloaded = LocalMusicLibrary(fileURL: url)
        XCTAssertEqual(route.songs(in: reloaded).map(\.identity), [track.musicIdentity])
        try reloaded.remove(XCTUnwrap(route.songs(in: reloaded).first), from: playlist.id)
        XCTAssertTrue(route.songs(in: reloaded).isEmpty)
        XCTAssertEqual(LocalMusicLibrary(fileURL: url).playlist(playlist.id)?.songs.count, 0)
        try reloaded.deletePlaylist(playlist.id)
        XCTAssertEqual(route.title(in: reloaded), "歌单已删除")
        XCTAssertTrue(route.songs(in: reloaded).isEmpty)
    }

    @MainActor func testFavoriteRouteReflectsRemovalAndDurableReload() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let route = CodaLocalCollection.favorites
        let track = makeTrack(.netease, id: 43)
        XCTAssertTrue(try library.toggleFavorite(track))
        XCTAssertEqual(route.songs(in: library).count, 1)
        XCTAssertTrue(try library.removeFavorite(track))
        XCTAssertTrue(route.songs(in: LocalMusicLibrary(fileURL: url)).isEmpty)
    }

    @MainActor func testTappedForeignRowPlansItsOwnProviderWithoutActivatingBrowseProvider() throws {
        let netease = try LocalLibrarySong(track: makeTrack(.netease, id: 44))
        let qq = try LocalLibrarySong(track: makeTrack(.qq, id: 44, mid: "qq-local-44"))
        let qqSecond = try LocalLibrarySong(track: makeTrack(.qq, id: 45, mid: "qq-local-45"))
        let context = MusicProviderContext.shared
        let original = context.current
        defer { context.activate(original) }
        context.activate(.netease)
        let plan = try CodaLocalPlaybackPlan.make(songs: [netease, qq, qqSecond], startAt: qq.identity)
        XCTAssertEqual(plan.start.musicIdentity, qq.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [qq.identity, qqSecond.identity])
        XCTAssertEqual(plan.omittedCount, 1)
        XCTAssertEqual(context.current, .netease)
        XCTAssertEqual(try MusicPlaybackRouting.validateQueue(plan.tracks, startAt: plan.start), .qq)
        // Favorites deliberately keep multiple public providers in insertion order.
        let favorites = try CodaLocalPlaybackPlan.make(
            songs: [netease, qq, qqSecond], startAt: netease.identity,
            allowsMixedPublicProviders: true
        )
        XCTAssertEqual(favorites.tracks.map(\.musicIdentity), [netease.identity, qq.identity, qqSecond.identity])
        XCTAssertNoThrow(try MusicPlaybackRouting.validateQueue(favorites.tracks, startAt: favorites.start))
    }

    @MainActor func testPlayAllUsesFirstVisibleProviderAndPreservesOrder() throws {
        let first = try LocalLibrarySong(track: makeTrack(.netease, id: 47))
        let second = try LocalLibrarySong(track: makeTrack(.netease, id: 48))
        let foreign = try LocalLibrarySong(track: makeTrack(.qq, id: 49, mid: "qq-local-49"))
        let plan = try CodaLocalPlaybackPlan.make(songs: [first, foreign, second])
        XCTAssertEqual(plan.start.musicIdentity, first.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [first.identity, second.identity])
        XCTAssertEqual(plan.omittedCount, 1)
    }

    @MainActor func testMissingTappedIdentityNeverFallsBackToFirstSong() throws {
        let item = try LocalLibrarySong(track: makeTrack(.netease, id: 50))
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: []))
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [item], startAt: .init(provider: .qq, songID: "absent")))
    }

    @MainActor func testCreateFailureRetainsOriginalStoreAndDoesNotPublishPhantomPlaylist() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("unreadable fixture".utf8)
        try original.write(to: url)
        let library = LocalMusicLibrary(fileURL: url)
        XCTAssertThrowsError(try library.createPlaylist(named: "must not appear"))
        XCTAssertTrue(library.playlists.isEmpty)
        XCTAssertNotNil(library.loadError)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    @MainActor func testUnavailablePeerDoesNotBlockExplicitValidStart() throws {
        let bad = try LocalLibrarySong(track: makeTrack(.netease, id: 71))
        let start = try LocalLibrarySong(track: makeTrack(.netease, id: 72))
        let tail = try LocalLibrarySong(track: makeTrack(.netease, id: 73))
        let foreign = try LocalLibrarySong(track: makeTrack(.qq, id: 74, mid: "queue-other"))
        var attempts: [MusicTrackIdentity] = []
        let plan = try CodaLocalPlaybackPlan.make(songs: [bad, start, foreign, tail], startAt: start.identity) { row in
            attempts.append(row.identity)
            if row.identity == bad.identity { throw LocalMusicLibrary.StoreError.missingAudio }
            return try row.makeTrack()
        }
        XCTAssertEqual(plan.start.musicIdentity, start.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [start.identity, tail.identity])
        XCTAssertEqual(plan.omittedCount, 2)
        XCTAssertEqual(attempts, [start.identity, bad.identity, tail.identity])
        XCTAssertEqual(try MusicPlaybackRouting.validateQueue(plan.tracks, startAt: plan.start), .netease)
    }

    @MainActor func testUnavailableRequestedRowNeverFallsBackToPlayablePeer() throws {
        let bad = try LocalLibrarySong(track: makeTrack(.netease, id: 75))
        let peer = try LocalLibrarySong(track: makeTrack(.netease, id: 76))
        var attempts: [MusicTrackIdentity] = []
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [bad, peer], startAt: bad.identity) { row in
            attempts.append(row.identity)
            if row.identity == bad.identity { throw LocalMusicLibrary.StoreError.missingAudio }
            return try row.makeTrack()
        })
        XCTAssertEqual(attempts, [bad.identity])
    }

    @MainActor func testRequestedIdentityCannotBeReplacedByResolverResult() throws {
        let requested = try LocalLibrarySong(track: makeTrack(.netease, id: 77))
        let other = makeTrack(.netease, id: 78)
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [requested], startAt: requested.identity) { _ in other })
    }
}
