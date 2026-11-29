import XCTest
@testable import CodaCore

/// Readcc-host-side source contract checks; no network, cookies, or playback endpoint.
final class ReadccCodaProviderLocalLibraryContractTests: XCTestCase {
    private func makeTrack(_ provider: ProviderSongSource, id: Int, qqMid: String? = nil,
                           kugouHash: String? = nil, qishuiID: String? = nil) -> Track {
        let song = ProviderSong(id: id, name: "fixture", artists: "artist", album: "album",
            coverURL: nil, duration: 60, source: provider, qqMid: qqMid,
            kugouHash: kugouHash, qishui: qishuiID.map { QishuiTrackReference(trackID: $0) })
        return Track(id: id, song: song, artists: [], album: AlbumRef(id: 0, name: "", picUrl: nil))
    }

    func testAllRegisteredMusicProvidersRemainExplicit() {
        XCTAssertEqual(Set(MusicProvider.allCases.map(\.rawValue)), ["netease", "qq", "kugou", "qishui"])
    }

    func testLyricsPreferenceAndAudioCacheAreScopedToProviderIdentity() async throws {
        let suite = "readcc.provider.lyrics.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let netease = makeTrack(.netease, id: 42)
        let qq = makeTrack(.qq, id: 42, qqMid: "qq-42")
        LyricsSource.lrclib.save(for: netease, defaults: defaults)
        XCTAssertEqual(LyricsSource.saved(for: netease, defaults: defaults), .lrclib)
        XCTAssertEqual(LyricsSource.saved(for: qq, defaults: defaults), .automatic)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("readcc-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AudioCache(cacheDirectory: directory)
        let session = try await cache.beginWrite(trackID: 42, requestedQuality: "lossless",
            servedQuality: "lossless", source: .netease, fileExtension: "mp3", maximumSizeMB: 10)
        try Data([1, 2, 3]).write(to: session.partialFileURL)
        let committed = try await cache.commitAndRetain(session, byteCount: 3, contentType: "audio/mpeg", fileExtension: "mp3")
        if case .retained(_, let lease) = committed { try await cache.release(lease) }
        let neteaseEntry = try await cache.entry(for: 42, requestedQuality: "lossless")
        let foreignEntry = try await cache.entry(for: 42, provider: .qq, requestedQuality: "lossless")
        XCTAssertNotNil(neteaseEntry)
        XCTAssertNil(foreignEntry)
    }

    @MainActor func testLoggedOutLocalFavoritesAndPlaylistsPersistForEveryProvider() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("readcc-local-library-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let tracks = [
            makeTrack(.netease, id: 42),
            makeTrack(.qq, id: 42, qqMid: "qq-stable-42"),
            makeTrack(.kugou, id: 42, kugouHash: "abc123def456"),
            makeTrack(.qishui, id: 42, qishuiID: "qishui-stable-42")
        ]
        for track in tracks { XCTAssertTrue(try library.toggleFavorite(track)) }
        let playlist = try library.createPlaylist(named: "Device only")
        for track in tracks { XCTAssertTrue(try library.add(track, to: playlist.id)) }
        let reloaded = LocalMusicLibrary(fileURL: url)
        XCTAssertEqual(Set(reloaded.favorites.map(\.identity.provider)), Set(MusicProvider.allCases))
        XCTAssertEqual(Set(reloaded.favorites.map(\.identity.songID)).count, 4)
        XCTAssertEqual(reloaded.playlists.first?.songs.count, 4)
        for track in tracks { XCTAssertTrue(reloaded.containsFavorite(track.musicIdentity)) }
    }

    @MainActor func testBrowsePreferenceDoesNotChangeActiveTrackIdentity() {
        let context = MusicProviderContext(provider: .netease, defaults: UserDefaults(suiteName: "readcc.provider.fixture")!)
        let before = context.ticket
        context.activate(.qq)
        XCTAssertEqual(context.current, .qq)
        XCTAssertNotEqual(before, context.ticket)
        // The active player is intentionally not touched by this pure context object.
        context.activate(.netease)
    }
}
