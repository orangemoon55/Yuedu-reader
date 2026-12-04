import XCTest
@testable import CodaCore

/// No WebKit, AVFoundation, accounts, or network are exercised by these helpers.
final class ReadccCodaDeviceMediaOfflineTests: XCTestCase {
    private let script = "lx.on('request', () => ''); lx.send('inited', {sources:{}});"
    private let initialization = #"{"sources":{"kw":{"name":"Fixture","type":"music","actions":["search","musicUrl"],"qualitys":["128k","flac"]}}}"#
    private func directory() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("coda-device-test-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: path) }
        return path
    }
    func testManifestValidatesProvidersActionsAndQuality() throws {
        let entries = try CodaSourceManifest.providers(from: initialization)
        XCTAssertEqual(entries.first?.id, "kw"); XCTAssertEqual(entries.first?.qualities, ["128k", "flac"])
        XCTAssertThrowsError(try CodaSourceManifest.providers(from: "{}"))
        for invalid in [initialization.replacingOccurrences(of: "kw", with: "../escape"),
                        initialization.replacingOccurrences(of: "musicUrl", with: "execute"),
                        initialization.replacingOccurrences(of: "128k", with: "arbitrary-quality"),
                        initialization.replacingOccurrences(of: "music", with: "video")] {
            XCTAssertThrowsError(try CodaSourceManifest.providers(from: invalid))
        }
    }
    func testLargeScriptAcceptedUnsafeAndInvalidUTF8Rejected() throws {
        XCTAssertNoThrow(try CodaMediaPolicy.validateScript(script))
        for invalid in ["",
                        script + ";const token = 'fixture-secret';",
                        script + ";const url='https://example.test/a?signature=fixture';",
                        script + ";document.cookie='fixture';"] {
            XCTAssertThrowsError(try CodaMediaPolicy.validateScript(invalid))
        }
        let root = try directory(), file = root.appendingPathComponent("invalid.js")
        try Data([0xff, 0xfe]).write(to: file)
        XCTAssertThrowsError(try CodaMediaPolicy.readScript(file))
        let large = script + "/*" + String(repeating: "字", count: 400_000) + "*/"
        XCTAssertNoThrow(try CodaMediaPolicy.validateScript(large))
        try Data(large.utf8).write(to: file)
        XCTAssertEqual(try CodaMediaPolicy.readScript(file), large)
        let store = try CodaDeviceMediaStore(directory: root.appendingPathComponent("owned"))
        let source = try store.stageSource(script: large, fallbackName: "Large local")
        XCTAssertEqual(try store.script(for: source.id), large)
        XCTAssertFalse(source.isEnabled)
        XCTAssertFalse(source.isApproved)
        try Data(large.utf8).write(to: root.appendingPathComponent("wrong.txt"))
        XCTAssertThrowsError(try CodaMediaPolicy.readScript(root.appendingPathComponent("wrong.txt")))
        try (Data(large.utf8) + Data([0xff])).write(to: file)
        XCTAssertThrowsError(try CodaMediaPolicy.readScript(file))
        XCTAssertThrowsError(try CodaMediaPolicy.readScript(root))
    }
    func testAtomicSourceInstallSelectReloadAndDelete() throws {
        let root = try directory(), store = try CodaDeviceMediaStore(directory: root)
        let a = try store.install(script: script, name: "Local fixture", initializationJSON: initialization)
        XCTAssertEqual(try store.script(for: a.id), script)
        XCTAssertEqual(store.manifest.selectedSourceID, a.id)
        let b = try store.install(script: script, name: "Second", initializationJSON: initialization)
        XCTAssertNotEqual(a.id, b.id)
        try store.selectSource(a.id)
        let reloaded = try CodaDeviceMediaStore(directory: root)
        XCTAssertEqual(reloaded.manifest.sources.count, 2); XCTAssertEqual(reloaded.manifest.selectedSourceID, a.id)
        try reloaded.removeSource(a.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(a.id + ".js").path))
        XCTAssertNil(reloaded.manifest.selectedSourceID)
        XCTAssertThrowsError(try reloaded.script(for: a.id))
        XCTAssertEqual(try CodaDeviceMediaStore(directory: root).manifest.sources, [b])
    }
    func testFailedSourceImportPreservesManifestAndExistingPayload() throws {
        let root = try directory(), store = try CodaDeviceMediaStore(directory: root)
        let source = try store.install(script: script, name: "Kept", initializationJSON: initialization)
        let manifest = root.appendingPathComponent("manifest-v1.json"), original = try Data(contentsOf: manifest)
        XCTAssertThrowsError(try store.install(script: script, name: "Bad", initializationJSON: "{}"))
        XCTAssertEqual(try Data(contentsOf: manifest), original)
        XCTAssertEqual(try store.script(for: source.id), script)
    }
    func testAtomicManifestFailureRollsBackNewPayload() throws {
        let root = try directory(), store = try CodaDeviceMediaStore(directory: root)
        let manifest = root.appendingPathComponent("manifest-v1.json")
        // A directory cannot be replaced by Data.write(.atomic), even when run as root.
        try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.install(script: script, name: "Failure", initializationJSON: initialization))
        XCTAssertTrue(store.manifest.sources.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["manifest-v1.json"])
    }
    func testLocalCopyReloadSameNameDoesNotOverwriteAndDelete() throws {
        let root = try directory(), input = root.appendingPathComponent("same.mp3")
        let bytes = Data([1, 2, 3, 4]); try bytes.write(to: input)
        let owned = root.appendingPathComponent("owned"), store = try CodaDeviceMediaStore(directory: owned)
        let a = try store.importAudio(from: input) { copied in
            XCTAssertNotEqual(copied, input); XCTAssertEqual(try Data(contentsOf: copied), bytes)
            return CodaAudioMetadata(title: "Title", artist: "Artist", album: "Album", duration: 12.5)
        }
        let b = try store.importAudio(from: input) { _ in CodaAudioMetadata(title: "") }
        XCTAssertNotEqual(a.id, b.id); XCTAssertNotEqual(a.filename, b.filename)
        try FileManager.default.removeItem(at: input)
        let next = try CodaDeviceMediaStore(directory: owned)
        XCTAssertEqual(next.manifest.audio.count, 2)
        XCTAssertEqual(next.manifest.audio.first?.duration, 12.5)
        XCTAssertEqual(try Data(contentsOf: next.audioURL(id: a.id)), bytes)
        let file = try next.audioURL(id: a.id); try next.removeAudio(a.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try CodaDeviceMediaStore(directory: owned).manifest.audio, [b])
    }
    func testDisplayMetadataNormalizationPreservesImportAndRestart() throws {
        let root = try directory(), owned = root.appendingPathComponent("owned")
        let input = root.appendingPathComponent("File\nName.mp3")
        let bytes = Data([1, 2, 3]); try bytes.write(to: input)
        let store = try CodaDeviceMediaStore(directory: owned)
        let giantCluster = "a" + String(repeating: "\u{0301}", count: 700)
        let titles = ["Intro\nLive", giantCluster, String(repeating: "🎵", count: 400), "\u{0000}\n ", "e\u{0301}"]
        for title in titles {
            let audio = try store.importAudio(from: input) { _ in
                CodaAudioMetadata(title: title, artist: "One\tTwo", album: "A\rB")
            }
            XCTAssertTrue(CodaMediaPolicy.displayText(audio.title))
            XCTAssertLessThanOrEqual(audio.title.utf8.count, 1000)
            XCTAssertLessThanOrEqual(audio.title.count, 250)
            XCTAssertEqual(audio.artist, "One Two"); XCTAssertEqual(audio.album, "A B")
            let next = try CodaDeviceMediaStore(directory: owned)
            XCTAssertEqual(next.manifest.audio.last, audio)
            XCTAssertEqual(try Data(contentsOf: next.audioURL(id: audio.id)), bytes)
        }
        XCTAssertEqual(store.manifest.audio.first?.title, "Intro Live")
        XCTAssertEqual(store.manifest.audio[1].title, "File Name")
        XCTAssertEqual(store.manifest.audio.last?.title, "é")
        XCTAssertEqual(try Data(contentsOf: input), bytes)
        XCTAssertEqual(CodaMediaPolicy.normalizedDisplayText("\u{0000}\n "), "")
    }
    func testFailedAudioImportPreservesManifestAndRejectsUnsafeFiles() throws {
        let root = try directory(), store = try CodaDeviceMediaStore(directory: root.appendingPathComponent("owned"))
        let file = root.appendingPathComponent("audio.wav"); try Data([1]).write(to: file)
        _ = try store.importAudio(from: file) { _ in CodaAudioMetadata(title: "Kept") }
        let manifest = store.directory.appendingPathComponent("manifest-v1.json"), before = try Data(contentsOf: manifest)
        XCTAssertThrowsError(try store.importAudio(from: file) { _ in throw CodaDeviceMediaError.invalidFile })
        XCTAssertEqual(try Data(contentsOf: manifest), before)
        XCTAssertEqual(store.manifest.audio.count, 1)
        let bad = root.appendingPathComponent("not-audio.txt"); try Data([1]).write(to: bad)
        XCTAssertThrowsError(try store.importAudio(from: bad) { _ in CodaAudioMetadata(title: "no") })
        XCTAssertThrowsError(try store.importAudio(from: root) { _ in CodaAudioMetadata(title: "no") })
        let link = root.appendingPathComponent("link.wav"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try store.importAudio(from: link) { _ in CodaAudioMetadata(title: "no") })
    }
    func testCorruptOrTraversalManifestNeverReplaced() throws {
        let root = try directory(), file = root.appendingPathComponent("manifest-v1.json")
        for bytes in [Data("not-json".utf8), Data(#"{"version":99,"sources":[],"audio":[]}"#.utf8),
                      Data(#"{"version":1,"sources":[],"audio":[{"id":"bad","filename":"../outside.mp3","title":"x","artist":"","album":"","duration":1}]}"#.utf8)] {
            try bytes.write(to: file); XCTAssertThrowsError(try CodaDeviceMediaStore(directory: root))
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }
    func testAtomicLocalAndSourceWriteFailuresPreserveOldManifestAndFiles() throws {
        let root = try directory(), owned = root.appendingPathComponent("owned")
        let input = root.appendingPathComponent("same.m4a"); try Data([1, 2]).write(to: input)
        let original = try CodaDeviceMediaStore(directory: owned)
        _ = try original.importAudio(from: input) { _ in CodaAudioMetadata(title: "Kept") }
        let file = owned.appendingPathComponent("manifest-v1.json"), bytes = try Data(contentsOf: file)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: owned.path))
        let failing = try CodaDeviceMediaStore(directory: owned, manifestWriter: { _, _ in throw CodaDeviceMediaError.invalidFile })
        XCTAssertThrowsError(try failing.importAudio(from: input) { _ in CodaAudioMetadata(title: "Must roll back") })
        XCTAssertThrowsError(try failing.install(script: script, name: "Must roll back", initializationJSON: initialization))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: owned.path)), names)
        XCTAssertEqual(failing.manifest.audio, original.manifest.audio)
        XCTAssertEqual(try CodaDeviceMediaStore(directory: owned).manifest.audio, original.manifest.audio)
    }
    func testSourceProviderScopedIdentityAndSafeMetadata() throws {
        let a = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: #"{"id":"42"}"#)
        let b = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: a.musicInfoJSON)
        let c = CodaCustomTrackReference(sourceID: a.sourceID, provider: "kg", musicInfoJSON: a.musicInfoJSON)
        XCTAssertNotEqual(a.scopedIdentity, b.scopedIdentity); XCTAssertNotEqual(a.scopedIdentity, c.scopedIdentity)
        XCTAssertNoThrow(try a.validate())
        for json in [#"{"token":"x"}"#, #"{"meta":{"url":"https://example.test/a?sign=x"}}"#, #"{"id":"https%3A%2F%2Fexample.test%2Fa"}"#] {
            XCTAssertFalse(CodaMediaPolicy.safeMetadata(json))
        }
        let json = try CodaMediaPolicy.canonicalMetadata(["id": "42", "meta": ["songId": "42", "picture": "https://example.test/img"], "token": "fixture"])
        XCTAssertTrue(CodaMediaPolicy.safeMetadata(json)); XCTAssertFalse(json.contains("https")); XCTAssertFalse(json.contains("token"))
    }
    func testPrivateDestinationsDangerousHeadersAndCredentialsRejected() {
        for address in ["https://localhost/a", "https://127.0.0.1/a", "https://10.0.0.1/a", "https://172.16.0.1/a", "https://192.168.1.2/a", "https://169.254.169.254/a", "https://100.64.0.1/a", "https://[::1]/a", "https://2130706433/a", "https://0x7f.0.0.1/a", "https://user:password@example.test/a", "http://example.test/a", "https://example.test:8443/a"] {
            XCTAssertFalse(CodaSourceNetworkPolicy.allowedURL(URL(string: address)!))
        }
        for name in ["Authorization", "Cookie", "Host", "Connection", "Content-Length", "X-Api-Key", "Proxy-Authorization"] {
            XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader(name, "fixture"))
        }
        XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader("Accept", "a\r\nHost: localhost"))
        XCTAssertTrue(CodaSourceNetworkPolicy.allowedURL(URL(string: "https://example.test/api")!))
        XCTAssertTrue(CodaSourceNetworkPolicy.safeHeader("Accept", "application/json"))
    }
}
