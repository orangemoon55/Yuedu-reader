import XCTest
@testable import CodaCore

/// Native WebKit checks: deliberately local script/fixtures; zero HTTP calls.
final class ReadccCodaDeviceMediaNativeTests: XCTestCase {
    #if os(iOS)
    /// Verify the real deck lifecycle premise used by the account invalidation guard.
    /// Clear synchronously at loading, before format suspension or player creation:
    /// this cannot fetch a remote URL, produce sound, or leave an unresolved load.
    @MainActor func testIOSDeckInstallationIdentityPrecedesReadinessAndClearRejectsOldInstance() async throws {
        let deck = AudioPlaybackDeck()
        defer { deck.onStateChanged = nil; deck.clear() }
        XCTAssertNil(deck.itemID)
        XCTAssertFalse(deck.hasCurrentItem)
        var installations: [UUID] = []
        deck.onStateChanged = {
            guard deck.state == .loading else { return }
            XCTAssertFalse(deck.isReady)
            XCTAssertTrue(deck.hasCurrentItem)
            XCTAssertEqual(deck.itemIdentifier, 42)
            if let id = deck.itemID { installations.append(id) }
            else { XCTFail("Loading must own an installation UUID") }
            deck.clear()
        }
        let missingLocalFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("never-created-" + UUID().uuidString + ".wav")
        for _ in 0..<2 {
            let loaded = await deck.load(missingLocalFile, identifier: 42, autoplay: false)
            XCTAssertFalse(loaded)
            XCTAssertEqual(deck.state, .idle)
            XCTAssertNil(deck.itemID)
            XCTAssertNil(deck.itemIdentifier)
            XCTAssertFalse(deck.hasCurrentItem)
        }
        XCTAssertEqual(installations.count, 2)
        XCTAssertEqual(Set(installations).count, 2, "Same track ID must get a distinct installation UUID")
    }
    #endif
    @MainActor func testImportedSourceSearchResolveAndRemoveAreActuallyWired() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("coda-source-native-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("fixture.js")
        let script = #"""
        lx.on(lx.EVENT_NAMES.request, async ({action, source, info}) => {
          if (action === 'search') return [{id: '42', name: info.keyword, singer: 'Offline artist', meta: {songId: '42'}}];
          if (action === 'musicUrl') return 'https://example.test/audio.mp3';
          throw Error('unsupported');
        });
        lx.send(lx.EVENT_NAMES.inited, {sources: {kw: {name:'Offline', type:'music', actions:['search','musicUrl'], qualitys:['128k']}}});
        """#
        try Data(script.utf8).write(to: file)
        let library = CodaDeviceMediaLibrary(directory: root.appendingPathComponent("owned"))
        try await library.importSource(file)
        let source = try XCTUnwrap(library.sources.first)
        XCTAssertEqual(library.selectedSourceID, source.id)
        let tracks = try await library.search(sourceID: source.id, provider: "kw", query: "Fixture query")
        let track = try XCTUnwrap(tracks.first), ref = try XCTUnwrap(track.customSource)
        XCTAssertEqual(ref.sourceID, source.id); XCTAssertEqual(track.name, "Fixture query")
        let resolved = try await library.resolve(ref)
        XCTAssertEqual(resolved.host, "example.test") // resolve only; never fetch/play the fixture URL
        let encoded = try JSONEncoder().encode(track)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("https"))
        XCTAssertEqual(try JSONDecoder().decode(Track.self, from: encoded).musicIdentity, track.musicIdentity)
        try library.removeSource(source.id)
        do { _ = try await library.resolve(ref); XCTFail("Removed source resolved") } catch { }
    }
    @MainActor func testProviderAndSourceQueueDomainsNeverMixOrFollowBrowseProvider() throws {
        let id = UUID().uuidString.lowercased()
        let a = CodaCustomTrackReference(sourceID: id, provider: "kw", musicInfoJSON: #"{"id":"42"}"#)
        let b = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: a.musicInfoJSON)
        let c = CodaCustomTrackReference(sourceID: id, provider: "kg", musicInfoJSON: a.musicInfoJSON)
        let tracks = [a, b, c].map { Track(deviceName: "Fixture", artist: "", album: "", duration: 1, localID: nil, custom: $0) }
        XCTAssertEqual(Set(tracks.map(\.id)).count, 3)
        XCTAssertEqual(Set(tracks.map(\.musicIdentity)).count, 3)
        XCTAssertThrowsError(try MusicPlaybackRouting.validateQueue([tracks[0], tracks[1]]))
        XCTAssertThrowsError(try MusicPlaybackRouting.validateQueue([tracks[0], tracks[2]]))
        XCTAssertNoThrow(try MusicPlaybackRouting.validateQueue([tracks[0]], startAt: tracks[0]))
        let before = tracks[0].musicIdentity
        let defaults = UserDefaults(suiteName: "coda.device.fixture." + UUID().uuidString)!
        let browse = MusicProviderContext(provider: .qq, defaults: defaults)
        browse.activate(.kugou)
        XCTAssertEqual(tracks[0].musicIdentity, before)
        XCTAssertNil(tracks[0].musicShareURL)
        XCTAssertThrowsError(try LocalLibrarySong(track: tracks[0]))
    }
    func testLocalTrackCodableContainsOpaqueIDNotFileOrNeteaseReference() throws {
        let local = UUID().uuidString.lowercased()
        let track = Track(deviceName: "Local", artist: "A", album: "B", duration: 12, localID: local, custom: nil)
        XCTAssertTrue(track.isDeviceMedia); XCTAssertTrue(Track.isDeviceMediaID(track.id))
        XCTAssertNil(track.platformSong); XCTAssertNil(track.musicShareURL)
        let json = try JSONEncoder().encode(track), text = String(decoding: json, as: UTF8.self)
        XCTAssertFalse(text.contains("file://")); XCTAssertFalse(text.contains("Application Support"))
        XCTAssertEqual(try JSONDecoder().decode(Track.self, from: json).localAudioID, local)
    }
}
