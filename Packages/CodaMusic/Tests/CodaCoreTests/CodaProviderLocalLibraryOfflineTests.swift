import XCTest
@testable import CodaCore

/// Offline-only regression coverage for provider identity and local-library durability.
final class CodaProviderLocalLibraryOfflineTests: XCTestCase {
    private func song(_ provider: ProviderSongSource, id: Int, qqMid: String? = nil,
                      hash: String? = nil, qishuiID: String? = nil) -> ProviderSong {
        ProviderSong(id: id, name: "fixture", artists: "artist", album: "album", coverURL: nil,
            duration: 180, source: provider, qqMid: qqMid, kugouHash: hash,
            qishui: qishuiID.map { QishuiTrackReference(trackID: $0) })
    }

    @MainActor func testProviderIdentityDoesNotCollideWhenNumericIDsMatch() throws {
        let netease = try LocalLibrarySong(track: Track(id: 42, song: song(.netease, id: 42), artists: [], album: AlbumRef(id: 0, name: "", picUrl: nil)))
        let qq = try LocalLibrarySong(track: Track(id: 43, song: song(.qq, id: 42, qqMid: "same-number"), artists: [], album: AlbumRef(id: 0, name: "", picUrl: nil)))
        XCTAssertNotEqual(netease.identity, qq.identity)
        XCTAssertEqual(netease.identity.provider, .netease)
        XCTAssertEqual(qq.identity.provider, .qq)
    }

    @MainActor func testLocalFavoriteAndPlaylistDeduplicateAndReload() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let first = LocalMusicLibrary(fileURL: url)
        let track = Track(id: 9, song: song(.qq, id: 9, qqMid: "qq-stable"), artists: [], album: AlbumRef(id: 0, name: "", picUrl: nil))
        XCTAssertTrue(try first.toggleFavorite(track))
        let playlist = try first.createPlaylist(named: "Offline")
        XCTAssertTrue(try first.add(track, to: playlist.id))
        XCTAssertFalse(try first.add(track, to: playlist.id))
        let reloaded = LocalMusicLibrary(fileURL: url)
        XCTAssertEqual(reloaded.favorites.count, 1)
        XCTAssertEqual(reloaded.playlists.first?.songs.count, 1)
        XCTAssertFalse(try reloaded.toggleFavorite(track))
        XCTAssertTrue(reloaded.favorites.isEmpty)
    }

    @MainActor func testForeignTrackNeverUsesNetEaseQueuePrefetch() async throws {
        let track = Track(id: -42, song: song(.qq, id: 42, qqMid: "qq-stable"), artists: [],
                          album: AlbumRef(id: 0, name: "", picUrl: nil))
        XCTAssertNoThrow(try MusicPlaybackRouting.validate(track))
        let resolved = try await QueuePrefetcher.resolveSongURL(track: track, quality: "exhigh")
        XCTAssertNil(resolved)
    }

    @MainActor func testExistingLocalFavoriteIsRemovedAfterLoginAndBrowseSwitchWithoutCrossProviderMixing() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-session-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let netease = Track(id: 42, song: song(.netease, id: 42), artists: [],
                            album: AlbumRef(id: 0, name: "", picUrl: nil))
        let qq = Track(id: 42, song: song(.qq, id: 42, qqMid: "qq-42"), artists: [],
                       album: AlbumRef(id: 0, name: "", picUrl: nil))
        XCTAssertTrue(try library.toggleFavorite(netease))

        // The local record must remain the owner of the ordinary heart after
        // an authenticated session/browse-provider transition. This models
        // the transition without credentials or network access.
        let context = MusicProviderContext(provider: .netease,
                                            defaults: UserDefaults(suiteName: "coda.local-session.fixture")!)
        defer { context.activate(.netease) }
        context.activate(.qq)
        XCTAssertEqual(library.favoriteIntent(for: netease), .removeLocal)
        XCTAssertEqual(library.favoriteIntent(for: qq), .delegateToAccount)
        XCTAssertTrue(try library.removeFavorite(netease))

        XCTAssertFalse(library.containsFavorite(netease.musicIdentity))
        XCTAssertFalse(library.containsFavorite(qq.musicIdentity))
        XCTAssertEqual(library.favorites.count, 0)
    }

    @MainActor func testCorruptStoreIsNotOverwritten() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("coda-corrupt-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("not-json".utf8)
        try original.write(to: url)
        let store = LocalMusicLibrary(fileURL: url)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.createPlaylist(named: "should-not-overwrite"))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }
}
