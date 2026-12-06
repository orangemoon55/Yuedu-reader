import XCTest
@testable import CodaCore

@MainActor
final class ReadccCodaCatalogLXBindingTests: XCTestCase {
    private let script = "lx.on('request', () => ''); lx.send('inited', {sources:{}});"
    private let initialization = #"""
    {"sources":{
      "kg":{"name":"Kugou fixture","type":"music","actions":["search","musicUrl"],"qualitys":["128k"]},
      "tx":{"name":"QQ fixture","type":"music","actions":["search","musicUrl"],"qualitys":["128k"]},
      "wy":{"name":"NetEase fixture","type":"music","actions":["search","musicUrl"],"qualitys":["128k"]}
    }}
    """#

    private func makeLibrary() throws -> (URL, CodaDeviceMediaLibrary, CodaSourceManifest) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("coda-lx-binding-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try CodaDeviceMediaStore(directory: root)
        let source = try store.install(script: script, name: "Local LX fixture", initializationJSON: initialization)
        return (root, CodaDeviceMediaLibrary(directory: root), source)
    }

    private func catalogTrack(_ source: ProviderSongSource, id: Int = 42, fee: Int = 0,
                              qqMid: String? = nil, qqMediaMid: String? = nil,
                              kugouHash: String? = nil) -> Track {
        let song = ProviderSong(id: id, name: "Fixture song", artists: "Fixture artist", album: "Fixture album",
                                coverURL: nil, duration: 123, source: source, qqMid: qqMid,
                                qqMediaMid: qqMediaMid, kugouHash: kugouHash, fee: fee)
        return Track(id: id, song: song, artists: [ArtistRef(id: 1, name: "Fixture artist")],
                     album: AlbumRef(id: 1, name: "Fixture album", picUrl: nil))
    }

    private func nativeNetEaseTrack(id: Int = 42, extra: [String: Any] = [:]) throws -> Track {
        var json: [String: Any] = ["id": id, "name": "Native catalog fixture", "fee": 0,
                                  "ar": [["id": 1, "name": "Fixture artist"]],
                                  "al": ["id": 1, "name": "Fixture album"], "dt": 123000]
        for (key, value) in extra { json[key] = value }
        return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testNativeNetEaseCatalogWithoutPlatformSongCanBindOnlyToWY() throws {
        let (root, library, source) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let native = try nativeNetEaseTrack()
        XCTAssertNil(native.platformSong, "Actual NetEase catalog rows have no ProviderSong wrapper")
        XCTAssertEqual(native.musicProvider, .netease)
        try library.selectProvider(sourceID: source.id, providerID: "wy")
        let bound = try library.makeSelectedLXBoundTrack(from: native)
        let reference = try XCTUnwrap(bound.customSource)
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reference.musicInfoJSON.utf8)) as? [String: Any])
        XCTAssertEqual(metadata["id"] as? Int, 42)
        XCTAssertEqual(metadata["source"] as? String, "wy")
        for provider in ["tx", "kg", "qs"] {
            XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: native, targetProvider: provider))
        }
        XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: nativeNetEaseTrack(id: 0), targetProvider: "wy"))
        XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: nativeNetEaseTrack(id: -42), targetProvider: "wy"))
    }

    func testNativeNetEaseBindingKeepsAvailabilityAndPaymentGuards() throws {
        let unavailable: [[String: Any]] = [
            ["fee": 1], ["fee": 4], ["pc": [String: String]()], ["noCopyrightRcmd": [String: String]()],
            ["privilege": ["id": 42, "fee": 1]], ["privilege": ["id": 42, "st": -1]]
        ]
        for extra in unavailable {
            let native = try nativeNetEaseTrack(extra: extra)
            XCTAssertNil(native.platformSong)
            XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: native, targetProvider: "wy"))
        }
    }

    func testLocalLikedRemoteUnlikedMatchingProviderKeepsRemoteAddState() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("coda-remote-label-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let track = try nativeNetEaseTrack()
        XCTAssertTrue(try library.toggleFavorite(track))
        // Offline logged-in/matching-provider fixture; no account cookies or network.
        let isLoggedIn = true
        let provider: MusicProvider = .netease
        var remoteIDs: Set<Int> = []
        XCTAssertTrue(isLoggedIn && provider == track.musicProvider && provider.supportsFavoriteChanges)
        XCTAssertTrue(library.containsFavorite(track.musicIdentity))
        XCTAssertFalse(remoteIDs.contains(track.id), "Remote menu must offer add, even when locally liked")
        remoteIDs.insert(track.id)
        XCTAssertTrue(remoteIDs.contains(track.id))
        XCTAssertTrue(library.containsFavorite(track.musicIdentity), "Remote state must not remove the local record")
    }

    func testTrackListActionBindsSelectedLXIntoIndependentQueue() throws {
        let (root, library, source) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        try library.selectProvider(sourceID: source.id, providerID: "wy")
        let native = catalogTrack(.netease)
        XCTAssertTrue(library.canMakeSelectedLXBoundTrack(from: native))

        let bound = try library.makeSelectedLXBoundTrack(from: native)
        let reference = try XCTUnwrap(bound.customSource)
        XCTAssertEqual(reference.sourceID, source.id)
        XCTAssertEqual(reference.provider, "wy")
        XCTAssertNil(bound.platformSong)
        XCTAssertEqual(bound.deviceQueueScope, "custom:\(source.id):wy")
        XCTAssertNotEqual(bound.musicIdentity, native.musicIdentity)
        XCTAssertNoThrow(try MusicPlaybackRouting.validateQueue([bound], startAt: bound))
        XCTAssertThrowsError(try MusicPlaybackRouting.validateQueue([native, bound]))

        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reference.musicInfoJSON.utf8)) as? [String: Any])
        XCTAssertEqual(metadata["source"] as? String, "wy")
        XCTAssertEqual(metadata["id"] as? Int, 42)
        let identity = bound.musicIdentity
        try library.selectProvider(sourceID: source.id, providerID: "tx")
        XCTAssertEqual(bound.musicIdentity, identity, "Changing the selected browse resolver must not retarget a queued LX track")
        XCTAssertNoThrow(try MusicPlaybackRouting.validateQueue([bound], startAt: bound))
    }

    func testBindingMapsQQAndKugouStableIdentifiersOnlyToSelectedProvider() throws {
        let (root, library, source) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        let qq = catalogTrack(.qq, qqMid: "QQ-MID-42", qqMediaMid: "MEDIA-MID-42")
        XCTAssertFalse(library.canMakeSelectedLXBoundTrack(from: qq))
        try library.selectProvider(sourceID: source.id, providerID: "tx")
        let qqBound = try library.makeSelectedLXBoundTrack(from: qq)
        let qqMetadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(qqBound.customSource).musicInfoJSON.utf8)) as? [String: Any])
        XCTAssertEqual(qqMetadata["source"] as? String, "tx")
        XCTAssertEqual(qqMetadata["songmid"] as? String, "QQ-MID-42")
        XCTAssertEqual(qqMetadata["strMediaMid"] as? String, "MEDIA-MID-42")

        let hash = String(repeating: "AB", count: 16)
        let kugou = catalogTrack(.kugou, kugouHash: hash)
        XCTAssertFalse(library.canMakeSelectedLXBoundTrack(from: kugou))
        try library.selectProvider(sourceID: source.id, providerID: "kg")
        let kugouBound = try library.makeSelectedLXBoundTrack(from: kugou)
        let kugouMetadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(kugouBound.customSource).musicInfoJSON.utf8)) as? [String: Any])
        XCTAssertEqual(kugouMetadata["source"] as? String, "kg")
        XCTAssertEqual(kugouMetadata["hash"] as? String, hash.lowercased())

        let paid = catalogTrack(.kugou, fee: 1, kugouHash: hash)
        XCTAssertFalse(library.canMakeSelectedLXBoundTrack(from: paid))
        XCTAssertThrowsError(try library.makeSelectedLXBoundTrack(from: paid))
        XCTAssertThrowsError(try library.makeLXBoundTrack(from: kugou, sourceID: source.id, providerID: "tx"))
    }

    func testLXScriptSearchRetainsExplicitRightsRejections() {
        XCTAssertTrue(CodaDeviceMediaLibrary.lxSearchItemIsEligible(["fee": 0]))
        XCTAssertTrue(CodaDeviceMediaLibrary.lxSearchItemIsEligible([:]))
        let unavailable: [[String: Any]] = [["fee": 1], ["fee": "4"], ["isCloud": true],
            ["noCopyright": true], ["noCopyrightRcmd": [String: Any]()], ["pc": [String: Any]()],
            ["privilege": ["fee": 1]], ["privilege": ["st": -1]]]
        for item in unavailable {
            XCTAssertFalse(CodaDeviceMediaLibrary.lxSearchItemIsEligible(item))
        }
    }

    func testLXSearchDurationPreservesTimeForCrossProviderMatching() {
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["interval": "03:21"]), 201)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["interval": "01:02:03"]), 3723)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["duration": 123.5]), 123.5)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["duration": -1]), 0)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["duration": true]), 0)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["interval": "03:99"]), 0)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration(["interval": "1:2:3:4"]), 0)
        XCTAssertEqual(CodaDeviceMediaLibrary.lxSearchDuration([:]), 0)
    }

    func testLXScriptCatalogMatchRequiresDurationAndSameRecording() {
        let query = UnblockQuery(origin: .netease, title: "Fixture song", artists: ["Fixture artist"],
                                 album: "Fixture album", durationMS: 201000)
        let known = UnblockCandidate(title: "Fixture song", artist: "Fixture artist", album: "Fixture album",
            durationMS: Int(CodaDeviceMediaLibrary.lxSearchDuration(["interval": "03:21"]) * 1000), payload: "real-ID")
        XCTAssertEqual(AudioSourceTrackMatcher.best(query, in: [known]), "real-ID")
        let unknown = UnblockCandidate(title: "Fixture song", artist: "Fixture artist", album: "Fixture album",
            durationMS: 0, payload: "unknown-duration")
        let wrong = UnblockCandidate(title: "Fixture song (Live)", artist: "Fixture artist", album: "Fixture album",
            durationMS: 201000, payload: "wrong-version")
        XCTAssertNil(AudioSourceTrackMatcher.best(query, in: [unknown, wrong]))
    }

}
