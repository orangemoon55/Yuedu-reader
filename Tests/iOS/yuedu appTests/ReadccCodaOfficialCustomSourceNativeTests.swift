import XCTest
import Foundation
import WebKit
import CryptoKit
@testable import CodaCore

/// Pinned upstream behavior adapted to the isolated host. All scripts are local
/// fixtures; resolving the example.test address MUST NOT fetch or play it.
@MainActor
final class ReadccCodaOfficialCustomSourceNativeTests: XCTestCase {
    private let script = #"""
    /**
     * @name Fixture Source
     * @description Offline native fixture
     * @version 1.2.0
     * @author Coda
     */
    const {EVENT_NAMES, on, send, utils} = lx;
    on(EVENT_NAMES.request, ({action,source,info}) => new Promise(resolve => setTimeout(() => {
      if (action === 'search') return resolve([{id:'42', name:info.keyword, singer:'Offline'}]);
      const md5 = utils.crypto.md5('abc');
      const b64 = utils.buffer.bufToString(utils.buffer.from('音源'), 'base64');
      resolve(`https://example.test/${source}/${info.musicInfo.songmid}?q=${info.type}&md5=${md5}&b64=${encodeURIComponent(b64)}`);
    }, 5)));
    send(EVENT_NAMES.inited, {sources:{wy:{name:'NetEase',type:'music',actions:['search','musicUrl'],qualitys:['128k','320k','flac']}}});
    """#

    func testOfficialHeaderAndTierPort() throws {
        XCTAssertEqual(CustomSourceStore.header(of: script)["name"], "Fixture Source")
        XCTAssertEqual(CustomSourceStore.header(of: script)["version"], "1.2.0")
        XCTAssertTrue(CustomSourceStore.header(of: "let x = 1; /* @name Late */").isEmpty)
        XCTAssertEqual(CustomUnblockSource.token(for: .hires, declared: ["128k", "flac"]), "flac")
        XCTAssertEqual(CustomUnblockSource.token(for: .standard, declared: ["flac"]), "flac")
        XCTAssertEqual(CustomUnblockSource.token(for: .exhigh, declared: ["128k", "320k"]), "320k")
    }
    func testClipboardRoundTripStagesLocallyAndEnablesExplicitClipboardImport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = CodaDeviceMediaLibrary(directory: root.appendingPathComponent("a"))
        let one = try a.importScript(script)
        XCTAssertFalse(one.isApproved); XCTAssertFalse(one.isEnabled); XCTAssertNil(a.selectedSourceID)
        let two = try a.importScript(script)
        XCTAssertNotEqual(one.id, two.id); XCTAssertEqual(a.sources.count, 2)
        let exported = try a.exportSources()
        let export = try JSONDecoder().decode(CustomSourceStore.Export.self, from: Data(exported.utf8))
        XCTAssertEqual(export.format, "coda.custom-sources"); XCTAssertEqual(export.sources[0].script, script)
        let b = CodaDeviceMediaLibrary(directory: root.appendingPathComponent("b"))
        let count = try await b.importClipboard(exported)
        XCTAssertEqual(count, 2); XCTAssertEqual(b.sources[0].name, "Fixture Source")
        XCTAssertTrue(b.sources[0].isEnabled); XCTAssertTrue(b.sources[0].isApproved)
        XCTAssertEqual(CodaDeviceMediaLibrary(directory: root.appendingPathComponent("b")).sources.map(\.id), b.sources.map(\.id))
        XCTAssertNoThrow(try b.selectSource(b.sources[0].id))
    }
    func testExplicitApprovalInitializesOfficialTimersBufferAndCrypto() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        let source = try library.importScript(script)
        try await library.approveSource(source.id)
        XCTAssertEqual(library.selectedSourceID, source.id)
        XCTAssertTrue(library.sources[0].isEnabled)
        let ref = CodaCustomTrackReference(sourceID: source.id, provider: "wy", musicInfoJSON: #"{"songmid":"42"}"#)
        let url = try await library.resolve(ref, quality: "flac")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(components.path, "/wy/42")
        XCTAssertEqual(query["md5"], "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(query["b64"], Data("音源".utf8).base64EncodedString())
        let found = try await library.search(sourceID: source.id, provider: "wy", query: "Offline")
        XCTAssertEqual(found.first?.name, "Offline")
        try library.setSourceEnabled(source.id, false)
        do { _ = try await library.resolve(ref); XCTFail("disabled source resolved") } catch { }
        try library.setSourceEnabled(source.id, true); try library.selectSource(source.id)
        try library.removeSource(source.id)
        XCTAssertTrue(library.sources.isEmpty)
    }
    func testFileImportStagesWithoutRunningInfiniteLoop() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("inert.js")
        try Data("void lx.EVENT_NAMES; while(true) {}".utf8).write(to: file)
        let library = CodaDeviceMediaLibrary(directory: root.appendingPathComponent("owned"))
        let id = try library.stageSourceFile(file) // Must not evaluate this fixture.
        XCTAssertEqual(library.sources.first?.id, id); XCTAssertFalse(library.sources[0].isApproved)
    }
    func testCorruptManifestIsPreservedAndLegacyLocalAudioSurvivesNewSource() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CodaDeviceMediaStore(directory: root)
        let file = root.appendingPathComponent("fixture.wav"); try Data([0,1,2]).write(to: file)
        let audio = try store.importAudio(from: file) { _ in CodaAudioMetadata(title: "Local audio") }
        _ = try store.stageSource(script: script, fallbackName: "fixture")
        XCTAssertEqual(try CodaDeviceMediaStore(directory: root).manifest.audio.map(\.id), [audio.id])
        let manifest = root.appendingPathComponent("manifest-v1.json")
        let bad = Data("corrupt".utf8); try bad.write(to: manifest)
        XCTAssertThrowsError(try CodaDeviceMediaStore(directory: root))
        XCTAssertEqual(try Data(contentsOf: manifest), bad)
    }
    func testOfficialNativeAESVectorAndCancelledInitialization() async throws {
        let input = Data([0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff])
        let key = Data([0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f])
        let encoded = try XCTUnwrap(LXNativeCrypto.aesEncrypt(data: input.base64EncodedString(), key: key.base64EncodedString(), iv: "", mode: "aes-128-ecb"))
        let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
        XCTAssertEqual(bytes.count, 16, "LX ECB does not append PKCS#7 padding")
        XCTAssertEqual(bytes.map { String(format: "%02x", $0) }.joined(), "69c4e0d86a7b0430d8cdb78070b4c55a")
        let fixture = script
        let task = Task { @MainActor in try await LXScriptRuntime.load(script: fixture) }
        task.cancel()
        do { let runtime = try await task.value; runtime.close(); XCTFail("cancelled load succeeded") } catch { }
    }
    func testOfficialNativeAESPaddingAndMalformedInputs() throws {
        // NIST SP 800-38A F.2.1 first block plus the required PKCS#7 block.
        let input = Data([0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a])
        let key = Data([0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c]).base64EncodedString()
        let iv = Data([0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f]).base64EncodedString()
        let encoded = try XCTUnwrap(LXNativeCrypto.aesEncrypt(data: input.base64EncodedString(), key: key, iv: iv, mode: "aes-128-cbc"))
        let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
        XCTAssertEqual(bytes.count, 32, "LX CBC appends a complete PKCS#7 block")
        XCTAssertEqual(bytes.map { String(format: "%02x", $0) }.joined(), "7649abac8119b246cee98e9b12e9197d8964e0b149c10b7b682e6e39aaeb731c")
        XCTAssertNil(LXNativeCrypto.aesEncrypt(data: "!invalid!", key: key, iv: iv, mode: "aes-128-cbc"))
        XCTAssertNil(LXNativeCrypto.aesEncrypt(data: input.base64EncodedString(), key: Data([0]).base64EncodedString(), iv: iv, mode: "aes-128-cbc"))
        XCTAssertNil(LXNativeCrypto.aesEncrypt(data: input.base64EncodedString(), key: key, iv: Data([0]).base64EncodedString(), mode: "aes-128-cbc"))
        XCTAssertNil(LXNativeCrypto.aesEncrypt(data: input.base64EncodedString(), key: key, iv: iv, mode: "aes-128-gcm"))
        XCTAssertNil(LXNativeCrypto.aesEncrypt(data: Data([0]).base64EncodedString(), key: key, iv: "", mode: "aes-128-ecb"))
    }
    func testTruthfulCurrentScriptInfoIsEscapedFrozenAndOffline() async throws {
        let fixture = #"""
        /**
         * @name Quote " \ Source
         * @description Offline </script> metadata
         * @version 2.3.4
         * @author Local Author
         * @homepage https://example.test/source
         */
        lx.on(lx.EVENT_NAMES.request, ({action}) => action === 'musicUrl' ? 'https://example.test/audio' : ({...lx.currentScriptInfo, frozen:Object.isFrozen(lx.currentScriptInfo)}));
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{type:'music',actions:['search','musicUrl'],qualitys:['128k']}}});
        """#
        let expected = try CodaSourceBootstrap.scriptInfo(script: fixture, fallbackName: "Actual file name")
        XCTAssertEqual(expected["name"], #"Quote " \ Source"#)
        XCTAssertEqual(expected["description"], "Offline </script> metadata")
        XCTAssertEqual(expected["version"], "2.3.4")
        XCTAssertEqual(expected["author"], "Local Author")
        XCTAssertEqual(expected["homepage"], "https://example.test/source")
        XCTAssertEqual(expected["rawScript"], fixture)
        let runtime = try await LXScriptRuntime.load(script: fixture, name: "Actual file name")
        defer { runtime.close() }
        let raw = try await runtime.invoke(action: "search", provider: "wy", infoJSON: "{}")
        let actual = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        for (key, value) in expected { XCTAssertEqual(actual[key] as? String, value, key) }
        XCTAssertEqual(actual["frozen"] as? Bool, true)
        XCTAssertEqual(runtime.activeHTTPCount, 0)
        let untitled = "void lx.EVENT_NAMES;"
        XCTAssertEqual(try CodaSourceBootstrap.scriptInfo(script: untitled, fallbackName: "Actual file name")["name"], "Actual file name")
        XCTAssertThrowsError(try CodaSourceBootstrap.source(script: untitled, fallbackName: String(repeating: "x", count: 1025)))
        XCTAssertNoThrow(try CodaSourceBootstrap.source(script: untitled + "/*" + String(repeating: "x", count: 4_194_305) + "*/"))
    }
    func testNativeLXProjectionKeepsRealSameProviderIdentifiers() throws {
        let qq = ProviderSong(id: 77, name: "Fixture", artists: "Artist", album: "Album", coverURL: nil,
            duration: 185, source: .qq, qqMid: "QQmid", qqMediaMid: "QQmedia")
        let qqTrack = Track(id: 77, song: qq, artists: [ArtistRef(id: 1, name: "Artist")], album: AlbumRef(id: 2, name: "Album", picUrl: nil))
        let qqJSON = try CodaDeviceMediaLibrary.nativeLXMetadata(for: qqTrack, targetProvider: "tx")
        let qqInfo = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(qqJSON.utf8)) as? [String: Any])
        XCTAssertEqual(qqInfo["songmid"] as? String, "QQmid")
        XCTAssertEqual(qqInfo["strMediaMid"] as? String, "QQmedia")
        XCTAssertEqual(qqInfo["songId"] as? Int, 77)
        XCTAssertEqual(qqInfo["interval"] as? String, "03:05")
        XCTAssertEqual(qqInfo["albumId"] as? String, "2")
        XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: qqTrack, targetProvider: "wy"))
        let kg = ProviderSong(id: 88, name: "Fixture", artists: "Artist", album: "Album", coverURL: nil,
            duration: 185, source: .kugou, kugouHash: "abcdef0123456789abcdef0123456789", kugouAlbumAudioId: "1001", kugouAlbumId: "2002")
        let kgTrack = Track(id: 88, song: kg, artists: [], album: AlbumRef(id: 0, name: "Album", picUrl: nil))
        let kgJSON = try CodaDeviceMediaLibrary.nativeLXMetadata(for: kgTrack, targetProvider: "kg")
        XCTAssertTrue(CodaMediaPolicy.safeMetadata(kgJSON)); XCTAssertFalse(kgJSON.contains("typeUrl"))
        let ref = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kg", musicInfoJSON: kgJSON)
        let info = try CodaDeviceMediaLibrary.runtimeLXMusicInfo(ref)
        XCTAssertEqual(info["hash"] as? String, "ABCDEF0123456789ABCDEF0123456789")
        XCTAssertEqual(info["songmid"] as? String, "1001")
        XCTAssertEqual(info["albumAudioId"] as? String, "1001")
        XCTAssertEqual(info["albumId"] as? String, "2002")
        XCTAssertEqual(info["img"] as? String, "")
        XCTAssertEqual((info["typeUrl"] as? [String: Any])?.count, 0)
        let wrong = CodaCustomTrackReference(sourceID: ref.sourceID, provider: "tx", musicInfoJSON: kgJSON)
        XCTAssertThrowsError(try CodaDeviceMediaLibrary.runtimeLXMusicInfo(wrong))
    }
    func testPreferredQualityMapsOnlyWithinDeclaredSourceAndExactTokenFailsClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        let source = try library.importScript(script)
        try await library.approveSource(source.id)
        let ref = CodaCustomTrackReference(sourceID: source.id, provider: "wy", musicInfoJSON: #"{"songmid":"42"}"#)
        let url = try await library.resolve(ref, preferredQuality: .lossless)
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value, "flac")
        do { _ = try await library.resolve(ref, quality: "flac24bit", preferredQuality: .lossless); XCTFail("undeclared exact token accepted") } catch { }
    }
    func testPublicHTTPSImportPolicyAndExportVersionFailClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        for address in ["http://example.test/a.js", "https://127.0.0.1/a.js", "https://user:pass@example.test/a.js", "https://example.test:8443/a.js"] {
            do { try await library.importOnline(address); XCTFail("unsafe link accepted") } catch { }
        }
        XCTAssertTrue(library.sources.isEmpty)
        XCTAssertThrowsError(try CustomSourceStore.decodeClipboard(#"{"format":"coda.custom-sources","version":9,"sources":[]}"#))
    }
    func testSourceLeaseIsRevokedByDisableReenableAndPayloadReplacement() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CodaDeviceMediaStore(directory: root)
        let initJSON = #"{"sources":{"wy":{"name":"Fixture","type":"music","actions":["musicUrl"],"qualitys":["128k"]}}}"#
        let source = try store.install(script: script, name: "Fixture Source", initializationJSON: initJSON)
        let first = try store.lease(sourceID: source.id, provider: "wy")
        XCTAssertNoThrow(try store.checkLease(first))
        try store.setSourceEnabled(source.id, false)
        XCTAssertThrowsError(try store.checkLease(first))
        try store.setSourceEnabled(source.id, true)
        XCTAssertThrowsError(try store.checkLease(first))
        let current = try store.lease(sourceID: source.id, provider: "wy")
        _ = try store.stageSource(script: script + "\n// replacement", fallbackName: source.name, replacingSourceID: source.id)
        XCTAssertThrowsError(try store.checkLease(current))
        XCTAssertThrowsError(try store.lease(sourceID: source.id, provider: "wy"))
    }

    func testArtworkProjectionAcceptsSmallPNGAndRejectsNonImageOrOversize() throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/pZ8AAAAASUVORK5CYII=")!
        XCTAssertEqual(try CodaSourceSupplement.validatedArtwork(png), png)
        XCTAssertThrowsError(try CodaSourceSupplement.validatedArtwork(Data("https://example.test/image".utf8)))
        XCTAssertThrowsError(try CodaSourceSupplement.validatedArtwork(Data(repeating: 0, count: 2 * 1024 * 1024 + 1)))
    }

    func testQualityMenuMapsDeclaredCapabilitiesWithoutDownloadingMedia() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        let source = try library.importScript(script)
        try await library.approveSource(source.id)
        let ref = CodaCustomTrackReference(sourceID: source.id, provider: "wy", musicInfoJSON: #"{"songmid":"42"}"#)
        let options = try await library.qualityOptions(ref, durationMS: 180_000)
        XCTAssertEqual(options.map(\.quality), [.standard, .exhigh, .lossless])
    }

    func testLXObfuscatedEventAdmissionStaysInertAndRejectsCommentOnlyHints() throws {
        let fixture = #"const event = globalThis['\x6c\x78'].EVENT_NAMES; lx.on(event['re'+'quest'], () => 'https://example.test/audio'); lx.send(event['ini'+'ted'], {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}});"#
        XCTAssertNoThrow(try CodaMediaPolicy.validateScript(fixture))
        XCTAssertThrowsError(try CodaMediaPolicy.validateScript("/* lx request inited */"))
        XCTAssertThrowsError(try CodaMediaPolicy.validateScript("const note = 'lx request inited';"))
    }

    func testLXExtendedPlatformsAndQualityTokensRemainBoundedData() throws {
        let json = #"{"sources":{"qs":{"name":"Fixture","actions":["musicUrl"],"qualities":["128k","spatial"]},"joox":{"name":"Fixture","actions":["musicUrl"],"qualitys":["master","atmos","atmos_plus"]}}}"#
        let providers = try CodaSourceManifest.providers(from: json)
        XCTAssertEqual(providers.map(\.id), ["joox", "qs"])
        XCTAssertEqual(providers[0].qualities, ["master", "atmos", "atmos_plus"])
        XCTAssertThrowsError(try CodaSourceManifest.providers(from: json.replacingOccurrences(of: "spatial", with: "https://example.test/invalid")))
        XCTAssertEqual(CustomUnblockSource.token(for: .jymaster, declared: ["128k", "master"]), "master")
        XCTAssertEqual(CustomUnblockSource.token(for: .sky, declared: ["128k", "spatial"]), "spatial")
        XCTAssertEqual(CustomUnblockSource.token(for: .jyeffect, declared: ["128k", "atmos"]), "atmos")
    }

    func testLXInitializationHTTPUsesSameOfflineTransportAndExactBinaryBody() async throws {
        let fixture = #"""
        const E = lx.EVENT_NAMES;
        lx.on(E.request, ({action}) => action === 'musicUrl' ? ({url:'https://example.test/audio'}) : []);
        lx.request('https://example.test/config', {method:'POST',timeout:1500,json:false,body:new Uint8Array([0,127,255])}, (error,response,body) => {
          if(error || typeof body !== 'string' || body !== '{"ok":true}') throw Error('Offline response mismatch');
          lx.send(E.inited,{sources:{qs:{type:'music',actions:['musicUrl','search'],qualities:['128k','spatial']}}});
        });
        """#
        var requests = 0
        let runtime = try await LXScriptRuntime.load(script: fixture, httpTransport: { url, method, headers, body, binary, timeout in
            requests += 1
            XCTAssertEqual(url.absoluteString, "https://example.test/config")
            XCTAssertEqual(method, "POST"); XCTAssertEqual(body, Data([0,127,255]))
            XCTAssertFalse(binary); XCTAssertEqual(timeout, 1.5, accuracy: 0.001)
            return ["statusCode": 200, "headers": [:] as [String: String], "body": "{\"ok\":true}"]
        })
        defer { runtime.close() }
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(try CodaSourceManifest.providers(from: runtime.initializationJSON).first?.id, "qs")
        let result = try await runtime.invoke(action: "musicUrl", provider: "qs", infoJSON: "{}")
        XCTAssertEqual(result, #""https://example.test/audio""#)
        do { _ = try await runtime.invoke(action: "lyric", provider: "qs", infoJSON: "{}"); XCTFail("undeclared action accepted") } catch { }
    }

    func testLXCancelledTimersReleaseCapacityAndAllDeclaredActionsReply() async throws {
        let fixture = #"""
        for(let i=0;i<100;i++) clearTimeout(setTimeout(()=>{},600000));
        lx.on(lx.EVENT_NAMES.request, ({action}) => action === 'musicUrl' ? {url:'https://example.test/audio'} : action === 'lyric' ? {lyric:'[00:00.00]Offline'} : action === 'pic' ? 'https://example.test/cover' : [{id:'42',name:'Offline'}]);
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{type:'music',actions:['musicUrl','search','lyric','pic'],qualitys:['128k']}}});
        """#
        let runtime = try await LXScriptRuntime.load(script: fixture)
        defer { runtime.close() }
        for action in ["musicUrl", "search", "lyric", "pic"] {
            let raw = try await runtime.invoke(action: action, provider: "wy", infoJSON: "{}")
            XCTAssertFalse(raw.isEmpty)
        }
        XCTAssertEqual(runtime.activeHTTPCount, 0)
    }

    func testLXQishuiIDsStayExactAndNeverCrossBind() throws {
        let song = ProviderSong(id: 1, name: "Offline", artists: "Fixture", album: "Fixture", coverURL: nil,
            duration: 180, source: .qishui, qishui: QishuiTrackReference(trackID: "9007199254740993123"))
        let track = Track(id: 1, song: song, artists: [], album: AlbumRef(id: 0, name: "Fixture", picUrl: nil))
        for provider in ["qs", "sd"] {
            let raw = try CodaDeviceMediaLibrary.nativeLXMetadata(for: track, targetProvider: provider)
            let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            XCTAssertEqual(info["id"] as? String, "9007199254740993123")
            XCTAssertEqual(info["source"] as? String, provider)
        }
        XCTAssertThrowsError(try CodaDeviceMediaLibrary.nativeLXMetadata(for: track, targetProvider: "wy"))
        XCTAssertEqual(CustomUnblockSource.platforms(for: .qishui, declared: ["sd","qs"]), ["qs","sd"])
    }

    func testUserFileImportInitializesAndDefaultsToTrustedEnabled() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("source.js")
        try Data(script.utf8).write(to: file)
        let directory = root.appendingPathComponent("library")
        let library = CodaDeviceMediaLibrary(directory: directory)
        try await library.importSource(file)
        let source = try XCTUnwrap(library.sources.first)
        XCTAssertTrue(source.isApproved); XCTAssertTrue(source.isEnabled)
        XCTAssertEqual(library.selectedSourceID, source.id)
        XCTAssertTrue(source.providers.contains { $0.id == "wy" })
        let restored = CodaDeviceMediaLibrary(directory: directory)
        XCTAssertTrue(try XCTUnwrap(restored.sources.first).isApproved)
        XCTAssertTrue(try XCTUnwrap(restored.sources.first).isEnabled)
    }
    func testUserScriptImportReturnsOnlyInitializedEnabledSource() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        let source = try await library.importAndEnableScript(script)
        XCTAssertTrue(source.isApproved); XCTAssertTrue(source.isEnabled)
        let ref = CodaCustomTrackReference(sourceID: source.id, provider: "wy", musicInfoJSON: #"{"songmid":"42"}"#)
        let url = try await library.resolve(ref, quality: "flac")
        XCTAssertEqual(url.host, "example.test") // Resolves a local fixture string; never downloads it.
    }
    func testDefaultTrustDoesNotApproveFailedInitialization() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        do {
            _ = try await library.importAndEnableScript("void lx.EVENT_NAMES; throw new Error('Fixture init failed');")
            XCTFail("failed initialization was approved")
        } catch { }
        let source = try XCTUnwrap(library.sources.first)
        XCTAssertFalse(source.isApproved); XCTAssertFalse(source.isEnabled)
        XCTAssertNil(library.selectedSourceID)
    }
    func testCancelledDefaultTrustCannotEnableSource() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = CodaDeviceMediaLibrary(directory: root)
        let text = script
        let task = Task { @MainActor in try await library.importAndEnableScript(text) }
        task.cancel()
        do { _ = try await task.value; XCTFail("cancelled import completed") } catch { }
        XCTAssertFalse(library.sources.contains { $0.isApproved || $0.isEnabled })
    }
    func testHighestSourceDefaultsMigrateOnceAndPreserveLaterManualChoice() throws {
        let suite = "Readcc.AutoSourceDefaults." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: SettingsManager.Keys.highestQuality)
        defaults.set(false, forKey: CodaDeviceMediaLibrary.automaticSourceFallbackKey)
        SettingsManager.migrateAutomaticHighestSourceDefaults(defaults)
        XCTAssertTrue(defaults.bool(forKey: SettingsManager.Keys.highestQuality))
        XCTAssertTrue(defaults.bool(forKey: CodaDeviceMediaLibrary.automaticSourceFallbackKey))
        defaults.set(false, forKey: SettingsManager.Keys.highestQuality)
        defaults.set(false, forKey: CodaDeviceMediaLibrary.automaticSourceFallbackKey)
        SettingsManager.migrateAutomaticHighestSourceDefaults(defaults)
        XCTAssertFalse(defaults.bool(forKey: SettingsManager.Keys.highestQuality))
        XCTAssertFalse(defaults.bool(forKey: CodaDeviceMediaLibrary.automaticSourceFallbackKey))
    }

}
