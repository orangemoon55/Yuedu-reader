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
          if (action === 'search') return [{id: '42', name: info.keyword, singer: 'Offline artist'}, {id: '42', name: 'Changed metadata', singer: 'Changed artist'}];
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
        XCTAssertEqual(tracks.count, 1, "real search deduplicates changed metadata by stable ID")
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
        let c = CodaCustomTrackReference(sourceID: id, provider: "tx", musicInfoJSON: #"{"songmid":"42"}"#)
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
        let storedCustom = try LocalLibrarySong(track: tracks[0])
        XCTAssertEqual(storedCustom.identity, tracks[0].musicIdentity)
        XCTAssertEqual(storedCustom.deviceReference, .custom(a))
        XCTAssertEqual(storedCustom.queueScope, tracks[0].deviceQueueScope)
    }
    @MainActor func testImportedAndCustomReferencesPersistAndStaleResolutionIsRejected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-song-store-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("local-music-library-v1.json")
        let library = LocalMusicLibrary(fileURL: file)
        let playlist = try library.createPlaylist(named: "offline references")
        let localID = UUID().uuidString.lowercased()
        let imported = Track(deviceName: "Imported fixture", artist: "Local artist", album: "Local album", duration: 12, localID: localID, custom: nil)
        let sourceID = UUID().uuidString.lowercased()
        let info = #"{"id":"42","name":"Offline"}"#
        let reference = CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: info)
        let custom = Track(deviceName: "Custom fixture", artist: "Source artist", album: "Source album", duration: 23, localID: nil, custom: reference)
        XCTAssertTrue(try library.toggleFavorite(imported))
        XCTAssertTrue(try library.toggleFavorite(custom))
        XCTAssertTrue(try library.add(imported, to: playlist.id))
        XCTAssertTrue(try library.add(custom, to: playlist.id))

        let persisted = try Data(contentsOf: file)
        let persistedText = String(decoding: persisted, as: UTF8.self)
        XCTAssertFalse(persistedText.contains("file://"))
        XCTAssertFalse(persistedText.contains("https://"))
        XCTAssertFalse(persistedText.contains(root.path))
        let rootObject = try XCTUnwrap(JSONSerialization.jsonObject(with: persisted) as? [String: Any])
        let playlistRows = try XCTUnwrap(rootObject["playlists"] as? [[String: Any]])
        let songRows = try XCTUnwrap(playlistRows.first?["songs"] as? [[String: Any]])
        XCTAssertEqual(songRows.count, 2)
        for row in songRows {
            XCTAssertNotNil(row["deviceReference"])
            XCTAssertNil(row["providerSong"], "Device references must not serialize a platform payload")
        }

        let reopened = LocalMusicLibrary(fileURL: file)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.favorites.count, 2)
        let storedLocal = try XCTUnwrap(reopened.playlist(playlist.id)?.songs.first { $0.identity.deviceSourceID == "local" })
        XCTAssertEqual(storedLocal.identity.songID, localID)
        XCTAssertEqual(storedLocal.providerSong.name, "Imported fixture")
        XCTAssertEqual(storedLocal.queueScope, "local")
        let recoveryPlaylist = try reopened.createPlaylist(named: "retain stale row")
        XCTAssertTrue(try reopened.add(storedLocal, to: recoveryPlaylist.id))
        XCTAssertEqual(LocalMusicLibrary(fileURL: file).playlist(recoveryPlaylist.id)?.songs.first?.identity, storedLocal.identity)
        XCTAssertThrowsError(try storedLocal.makeTrack()) { error in
            guard let storeError = error as? LocalMusicLibrary.StoreError else { return XCTFail("Unexpected stale-file error: \(error)") }
            if case .missingAudio = storeError { } else { XCTFail("Expected missingAudio, got \(storeError)") }
        }

        let storedCustom = try XCTUnwrap(reopened.playlist(playlist.id)?.songs.first { $0.identity.customProvider == "kw" })
        XCTAssertEqual(storedCustom.identity.provider, .netease)
        XCTAssertEqual(storedCustom.identity.songID, "42")
        XCTAssertEqual(storedCustom.identity.deviceSourceID, sourceID)
        XCTAssertEqual(storedCustom.queueScope, "custom:\(sourceID):kw")
        XCTAssertEqual(storedCustom.deviceReference, .custom(reference))
        XCTAssertFalse(CodaDeviceMediaLibrary.shared.sources.contains { $0.id == sourceID })
        XCTAssertThrowsError(try storedCustom.makeTrack()) { error in
            guard let storeError = error as? LocalMusicLibrary.StoreError else { return XCTFail("Unexpected stale-source error: \(error)") }
            if case .sourceUnavailable = storeError { } else { XCTFail("Expected sourceUnavailable, got \(storeError)") }
        }
        XCTAssertTrue(try reopened.removeFavorite(storedLocal), "A stale local favorite remains removable")
        XCTAssertEqual(LocalMusicLibrary(fileURL: file).favorites.count, 1)
    }

    func testPreDeviceLocalSongEncodingRemainsDecodable() throws {
        struct LegacySong: Encodable {
            let identity: MusicTrackIdentity
            let appTrackID: Int
            let providerSong: ProviderSong
        }
        let providerSong = ProviderSong(id: 81, name: "Legacy", artists: "Old artist", album: "Old album",
            coverURL: nil, duration: 31, source: .netease)
        let identity = MusicTrackIdentity(provider: .netease, songID: "81")
        let bytes = try JSONEncoder().encode(LegacySong(identity: identity, appTrackID: 81, providerSong: providerSong))
        let decoded = try JSONDecoder().decode(LocalLibrarySong.self, from: bytes)
        XCTAssertEqual(decoded.identity, identity)
        XCTAssertNil(decoded.deviceReference)
        XCTAssertEqual(decoded.providerSong.name, "Legacy")
        XCTAssertEqual(decoded.providerSong.id, 81)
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
    @MainActor func testCustomIdentityIsStableAndLegacyWholeJSONRowsMigrateAtomically() throws {
        let sourceID = UUID().uuidString.lowercased()
        let oldInfo = #"{"id":"42","name":"Old title","source":"kw"}"#
        let changedInfo = #"{"album":"Changed","id":"42","name":"New title","source":"kw"}"#
        let oldReference = CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: oldInfo)
        let changedReference = CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: changedInfo)
        let otherSource = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: oldInfo)
        let otherProvider = CodaCustomTrackReference(sourceID: sourceID, provider: "tx", musicInfoJSON: #"{"songmid":"42"}"#)
        let otherSong = CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: #"{"id":"43","name":"Other"}"#)
        let kgA = CodaCustomTrackReference(sourceID: sourceID, provider: "kg", musicInfoJSON: #"{"hash":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","name":"Old KG","quality":"128k","songmid":"audio-42"}"#)
        let kgB = CodaCustomTrackReference(sourceID: sourceID, provider: "kg", musicInfoJSON: #"{"hash":"BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB","name":"New KG","quality":"320k","songmid":"audio-42"}"#)
        let kgOther = CodaCustomTrackReference(sourceID: sourceID, provider: "kg", musicInfoJSON: #"{"hash":"BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB","songmid":"audio-43"}"#)
        let oldTrack = Track(deviceName: "Old title", artist: "Artist", album: "Album", duration: 10, localID: nil, custom: oldReference)
        let changedTrack = Track(deviceName: "New title", artist: "Changed artist", album: "Changed album", duration: 11, localID: nil, custom: changedReference)
        let kgTrackA = Track(deviceName: "Old KG", artist: "A", album: "A", duration: 1, localID: nil, custom: kgA)
        let kgTrackB = Track(deviceName: "New KG", artist: "B", album: "B", duration: 2, localID: nil, custom: kgB)
        XCTAssertEqual(kgTrackA.musicIdentity, kgTrackB.musicIdentity, "KG audio ID outranks quality-dependent hash and metadata")
        XCTAssertNotEqual(kgTrackA.musicIdentity, Track(deviceName: "x", artist: "", album: "", duration: 1, localID: nil, custom: kgOther).musicIdentity)
        XCTAssertEqual(oldTrack.musicIdentity, changedTrack.musicIdentity)
        XCTAssertNotEqual(oldTrack.musicIdentity, Track(deviceName: "x", artist: "", album: "", duration: 1, localID: nil, custom: otherSource).musicIdentity)
        XCTAssertNotEqual(oldTrack.musicIdentity, Track(deviceName: "x", artist: "", album: "", duration: 1, localID: nil, custom: otherProvider).musicIdentity)
        XCTAssertNotEqual(oldTrack.musicIdentity, Track(deviceName: "x", artist: "", album: "", duration: 1, localID: nil, custom: otherSong).musicIdentity)
        XCTAssertNil(CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: #"{"name":"no id"}"#).stableSongID)
        XCTAssertThrowsError(try MusicPlaybackRouting.validate(Track(deviceName: "x", artist: "", album: "", duration: 1, localID: nil, custom: CodaCustomTrackReference(sourceID: sourceID, provider: "kw", musicInfoJSON: #"{"name":"no id"}"#))))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("coda-identity-migration-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("local-music-library-v1.json")
        let library = LocalMusicLibrary(fileURL: file)
        let playlist = try library.createPlaylist(named: "identity migration")
        XCTAssertTrue(try library.toggleFavorite(oldTrack))
        XCTAssertFalse(try library.toggleFavorite(changedTrack), "same source/provider/song must toggle one favorite")
        XCTAssertEqual(library.favorites.count, 0)
        XCTAssertTrue(try library.toggleFavorite(oldTrack))
        XCTAssertTrue(try library.add(oldTrack, to: playlist.id))
        XCTAssertFalse(try library.add(changedTrack, to: playlist.id), "metadata changes must not duplicate a row")
        XCTAssertEqual(library.playlist(playlist.id)?.songs.count, 1)

        var rootObject = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var favorites = try XCTUnwrap(rootObject["favorites"] as? [[String: Any]])
        var legacyFavorite = try XCTUnwrap(favorites.first)
        var legacyIdentity = try XCTUnwrap(legacyFavorite["identity"] as? [String: Any])
        legacyIdentity["songID"] = oldInfo
        legacyFavorite["identity"] = legacyIdentity
        favorites[0] = legacyFavorite
        rootObject["favorites"] = favorites
        var playlists = try XCTUnwrap(rootObject["playlists"] as? [[String: Any]])
        var legacyPlaylist = try XCTUnwrap(playlists.first)
        var songs = try XCTUnwrap(legacyPlaylist["songs"] as? [[String: Any]])
        var legacySong = try XCTUnwrap(songs.first)
        var songIdentity = try XCTUnwrap(legacySong["identity"] as? [String: Any])
        songIdentity["songID"] = oldInfo
        legacySong["identity"] = songIdentity
        songs[0] = legacySong
        legacyPlaylist["songs"] = songs
        playlists[0] = legacyPlaylist
        rootObject["playlists"] = playlists
        let legacyBytes = try JSONSerialization.data(withJSONObject: rootObject, options: [.sortedKeys])
        try legacyBytes.write(to: file, options: .atomic)

        let reopened = LocalMusicLibrary(fileURL: file)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.favorites.count, 1)
        XCTAssertEqual(reopened.playlist(playlist.id)?.songs.count, 1)
        XCTAssertEqual(reopened.favorites[0].identity.songID, "42")
        XCTAssertEqual(reopened.playlist(playlist.id)?.songs[0].identity, reopened.favorites[0].identity)
        let recovered = try reopened.createPlaylist(named: "atomic follow-up")
        XCTAssertTrue(try reopened.add(changedTrack, to: recovered.id))
        let persisted = try Data(contentsOf: file)
        let persistedObject = try XCTUnwrap(JSONSerialization.jsonObject(with: persisted) as? [String: Any])
        let persistedFavorites = try XCTUnwrap(persistedObject["favorites"] as? [[String: Any]])
        XCTAssertEqual((persistedFavorites.first?["identity"] as? [String: Any])?["songID"] as? String, "42")
        let persistedPlaylists = try XCTUnwrap(persistedObject["playlists"] as? [[String: Any]])
        XCTAssertEqual(persistedPlaylists.count, 2)
        XCTAssertTrue(persistedPlaylists.allSatisfy { songs in
            ((songs["songs"] as? [[String: Any]]) ?? []).allSatisfy {
                (($0["identity"] as? [String: Any])?["songID"] as? String) == "42"
            }
        })
    }

    @MainActor func testLIB04FiniteNativeLXAndWhitelistValues() throws {
        let source = UUID().uuidString.lowercased()
        func ref(_ provider: String, _ json: String) -> CodaCustomTrackReference {
            CodaCustomTrackReference(sourceID: source, provider: provider, musicInfoJSON: json)
        }
        let upper = ref("kg", #"{"hash":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","songmid":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}"#)
        let lower = ref("kg", #"{"hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","songmid":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}"#)
        XCTAssertEqual(upper.stableSongID, "hash:" + String(repeating: "a", count: 32))
        XCTAssertEqual(upper.stableSongID, lower.stableSongID)
        XCTAssertEqual(ref("wy", #"{"id":42,"songmid":"42"}"#).stableSongID, "42")
        XCTAssertEqual(ref("tx", #"{"songId":42,"songmid":"QQmid","strMediaMid":"different-media"}"#).stableSongID, "QQmid")
        XCTAssertNil(ref("kg", #"{"albumAudioId":"runtime-only"}"#).stableSongID)
        XCTAssertNil(ref("mg", #"{"copyrightId":"unproven","id":"42"}"#).stableSongID)
        XCTAssertNil(ref("kw", #"{"copyrightId":"unproven","quality":"320k"}"#).stableSongID)
        for json in [#"{"id":true}"#, #"{"id":null}"#, #"{"id":{}}"#, #"{"id":[]}"#,
                     #"{"id":"https://temporary.invalid/a"}"#, #"{"id":"https%3A%2F%2Ftemporary.invalid"}"#] {
            XCTAssertNil(ref("kw", json).stableSongID)
        }
        let a = ref("kw", #"{"id":"42","name":"A"}"#), b = ref("kw", #"{"id":"42","name":"B"}"#)
        XCTAssertEqual(a.searchDedupIdentity, b.searchDedupIdentity)
        XCTAssertNotEqual(a.scopedIdentity, b.scopedIdentity, "payload/async equality must remain exact")
        let ta = Track(deviceName: "A", artist: "", album: "", duration: 1, localID: nil, custom: a)
        let tb = Track(deviceName: "B", artist: "", album: "", duration: 1, localID: nil, custom: b)
        XCTAssertEqual(ta.musicIdentity, tb.musicIdentity)
        XCTAssertNotEqual(ta.id, tb.id)
        XCTAssertThrowsError(try MusicPlaybackRouting.validateQueue([ta], startAt: tb), "selected row must stay exact")
    }

    @MainActor func testLIB04CollisionArchiveAndSafeNoIDSurviveCommit() throws {
        let source = UUID().uuidString.lowercased()
        let info = #"{"id":"42","name":"Original","source":"kw"}"#
        let info2 = #"{"id":"42","name":"Changed","source":"kw"}"#
        func make(_ json: String, title: String) throws -> [String: Any] {
            let track = Track(deviceName: title, artist: title + " artist", album: title + " album", duration: 23, localID: nil,
                custom: CodaCustomTrackReference(sourceID: source, provider: "kw", musicInfoJSON: json))
            var row = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalLibrarySong(track: track))) as? [String: Any])
            var id = try XCTUnwrap(row["identity"] as? [String: Any]); id["songID"] = json; row["identity"] = id
            return row
        }
        let first = try make(info, title: "Original"), second = try make(info2, title: "Changed")
        var third = second; third["title"] = "Display-only conflict"; third["artist"] = "Third artist"; third["album"] = "Third album"; third["duration"] = 31
        let noID = #"{"name":"Safe legacy row","source":"mg"}"#
        let noRef = CodaCustomTrackReference(sourceID: source, provider: "mg", musicInfoJSON: noID)
        var unknown = first
        var id = try XCTUnwrap(first["identity"] as? [String: Any]); id["songID"] = noID; id["customProvider"] = "mg"; unknown["identity"] = id
        func replaceReference(_ value: Any) -> Any {
            if var object = value as? [String: Any] {
                if object["musicInfoJSON"] != nil { object["provider"] = "mg"; object["musicInfoJSON"] = noID }
                else { for (key, nested) in object { object[key] = replaceReference(nested) } }
                return object
            }
            if let array = value as? [Any] { return array.map(replaceReference) }
            return value
        }
        unknown["deviceReference"] = replaceReference(try XCTUnwrap(unknown["deviceReference"]))
        let playlistID = UUID()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lib04-finite-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("library.json")
        let original: [String: Any] = ["version": 1, "favorites": [first, second, third, unknown],
            "playlists": [["id": playlistID.uuidString, "name": "Legacy", "createdAt": 0, "songs": [first, second, third]]]]
        try JSONSerialization.data(withJSONObject: original, options: [.sortedKeys]).write(to: file, options: .atomic)
        let library = LocalMusicLibrary(fileURL: file)
        XCTAssertNil(library.loadError)
        XCTAssertEqual(library.favorites.count, 2, "one stable visible song plus safe no-ID legacy row")
        XCTAssertEqual(library.favorites[0].identity.songID, "42")
        XCTAssertEqual(library.playlist(playlistID)?.songs.count, 1)
        XCTAssertEqual(library.snapshot.preservedMigrationRows.count, 4)
        XCTAssertEqual(library.favorites[1].identity.songID, noID)
        XCTAssertThrowsError(try library.favorites[1].makeTrack(), "no recognized key fails closed before source resolution")
        _ = try library.createPlaylist(named: "unrelated commit")
        let reopened = LocalMusicLibrary(fileURL: file)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.favorites.count, 2)
        XCTAssertEqual(reopened.snapshot.preservedMigrationRows.count, 4)
        let archived = reopened.snapshot.preservedMigrationRows.map(\.row.providerSong)
        XCTAssertEqual(Set(archived.map(\.name)), ["Changed", "Display-only conflict"])
        XCTAssertEqual(Set(archived.map(\.artists)), ["Changed artist", "Third artist"])
        XCTAssertEqual(Set(archived.map(\.album)), ["Changed album", "Third album"])
        XCTAssertEqual(Set(archived.map(\.duration)), [23, 31])
        XCTAssertEqual(reopened.favorites[1].identity.songID, noID)
    }

}
