// SPDX-License-Identifier: GPL-3.0-only
import XCTest
import Foundation
import CryptoKit
@testable import IDJShortDrama

final class MemoryDisk: SDPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Data?
    private var failure = false
    private var writes: [Data] = []
    var successfulWrites: [Data] { lock.lock(); defer { lock.unlock() }; return writes }
    var failWrites: Bool { get { lock.lock(); defer { lock.unlock() }; return failure } set { lock.lock(); failure = newValue; lock.unlock() } }
    func load() throws -> Data? { lock.lock(); defer { lock.unlock() }; return bytes }
    func save(_ data: Data) throws { lock.lock(); defer { lock.unlock() }; if failure { throw SDError.persistence("synthetic failure") }; bytes = data; writes.append(data) }
}
struct FixtureDNS: SDHostResolver {
    var values = ["8.8.8.8"]
    func addresses(for host: String) async throws -> [String] { values }
}
func fixture(_ name: String) throws -> Data {
    let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
    return try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: parts[0], withExtension: parts[1])))
}
actor FixtureHTTP: SDHTTPTransport {
    var requests: [URLRequest] = []
    func send(_ request: URLRequest, limit: Int) async throws -> SDHTTPResponse {
        requests.append(request)
        let url = try XCTUnwrap(request.url), c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let q = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let body: Data
        if url.path == "/search" { body = Data(#"{"items":[{"id":"p101","title":"Search match"}],"hasMore":false}"#.utf8) }
        else if q["ids"] != nil { body = try fixture("cms-detail.json") }
        else if q["pg"] == "2" { body = try fixture("cms-list-page2.json") }
        else { body = try fixture("cms-list-page1.json") }
        return SDHTTPResponse(status: 200, url: url, body: body)
    }
}
actor FixedHTTP: SDHTTPTransport {
    let status: Int
    let headers: [String: String]
    let body: Data
    var count = 0
    init(status: Int = 200, headers: [String: String] = [:], body: Data = Data()) { self.status = status; self.headers = headers; self.body = body }
    func send(_ request: URLRequest, limit: Int) async throws -> SDHTTPResponse { count += 1; return SDHTTPResponse(status: status, url: request.url!, headers: headers, body: body) }
}

/// Assert the installation/execution boundary from both memory and the FIRST durable write.
@MainActor
@discardableResult
func assertNewSourceDisabled(_ store: SDStore, disk: MemoryDisk,
    file: StaticString = #filePath, line: UInt = #line) throws -> String {
    let source = try XCTUnwrap(store.sources.first, file: file, line: line)
    XCTAssertFalse(source.enabled, file: file, line: line)
    XCTAssertNil(store.selectedSourceID, file: file, line: line)
    let first = try XCTUnwrap(disk.successfulWrites.first, file: file, line: line)
    let initial = try JSONDecoder().decode(SDEnvelope.self, from: first)
    XCTAssertFalse(try XCTUnwrap(initial.records.first, file: file, line: line).source.enabled,
        file: file, line: line)
    let current = try JSONDecoder().decode(SDEnvelope.self, from: XCTUnwrap(disk.load()))
    XCTAssertEqual(current.records.map(\.source), store.sources, file: file, line: line)
    return source.id
}

@MainActor final class SDStoreTests: XCTestCase {
    func testCMSApprovalPersistenceBrowseSearchDetailLinesPlayAndRevoke() async throws {
        let disk = MemoryDisk(), http = FixtureHTTP()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        let preview = try await store.previewImport(String(decoding: fixture("cms-import.json"), as: UTF8.self))
        XCTAssertTrue(store.sources.isEmpty)
        let initialRequests = await http.requests; XCTAssertTrue(initialRequests.isEmpty)
        XCTAssertEqual(preview.httpDomains, ["api.example.com"])
        XCTAssertEqual(preview.mediaDomains, ["img.example.com", "media.example.com"])
        // Explicit approval boundary: no install before this exact call.
        try store.commitImport(preview)
        XCTAssertThrowsError(try store.commitImport(preview))
        let source = try XCTUnwrap(store.sources.first)
        let reloaded = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        XCTAssertEqual(reloaded.sources, store.sources)
        let id = try assertNewSourceDisabled(store, disk: disk)
        await store.selectSource(id)
        XCTAssertNil(store.selectedSourceID)
        let disabledRequests = await http.requests; XCTAssertTrue(disabledRequests.isEmpty)
        store.setEnabled(id, enabled: true)
        XCTAssertEqual(store.sources.first?.enabled, true)
        await store.selectSource(source.id)
        XCTAssertEqual(store.categories.map(\.id), ["7"])
        XCTAssertEqual(store.items.map(\.id), ["101"])
        XCTAssertTrue(store.hasMore)
        await store.loadMore()
        XCTAssertEqual(store.items.map(\.id), ["101", "102"])
        XCTAssertFalse(store.hasMore)
        await store.search("A & B + 测试", categoryID: "7")
        let requests = await http.requests
        let q = URLComponents(url: try XCTUnwrap(requests.last?.url), resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(q.first { $0.name == "wd" }?.value, "A & B + 测试")
        XCTAssertEqual(q.first { $0.name == "t" }?.value, "7")
        let item = try XCTUnwrap(store.items.first), detail = try await store.detail(item)
        XCTAssertEqual(detail.lines.count, 2); XCTAssertEqual(detail.lines[0].episodes.count, 2)
        let streams = try await store.resolve(item, episode: detail.lines[1].episodes[0])
        let stream = try XCTUnwrap(streams.first)
        XCTAssertEqual(stream.url.absoluteString, "https://media.example.com/101/1.mp4")
        XCTAssertEqual(stream.headers["Referer"], "https://api.example.com/")
        try store.checkAuthority(stream)
        let forged = SDStream(id: stream.id, url: URL(string: "https://media.example.com/changed.mp4")!, headers: stream.headers, quality: stream.quality, sourceID: stream.sourceID, authorizationRevision: stream.authorizationRevision)
        XCTAssertThrowsError(try store.checkAuthority(forged))
        store.setEnabled(source.id, enabled: false)
        XCTAssertThrowsError(try store.checkAuthority(stream))
        XCTAssertTrue(store.items.isEmpty); XCTAssertNil(store.selectedSourceID)
        let disabledReload = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        XCTAssertEqual(disabledReload.sources.first?.enabled, false)
        store.remove(source.id)
        let emptyReload = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        XCTAssertTrue(emptyReload.sources.isEmpty); XCTAssertNil(emptyReload.message)
    }
    func testPluginRealQuickJSToHTTPDetailsStreamsAndRemove() async throws {
        let http = FixtureHTTP(), disk = MemoryDisk()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        let preview = try await store.previewImport(String(decoding: fixture("video.idjplugin"), as: UTF8.self))
        let before = await http.requests; XCTAssertTrue(before.isEmpty)
        try store.commitImport(preview)
        let id = try assertNewSourceDisabled(store, disk: disk)
        store.setEnabled(id, enabled: true)
        XCTAssertEqual(store.sources.first?.enabled, true)
        await store.selectSource(id)
        XCTAssertNil(store.message); XCTAssertEqual(store.categories.first?.id, "short")
        await store.search("", categoryID: "short")
        XCTAssertEqual(store.items.first?.id, "p102")
        await store.search("synthetic")
        XCTAssertEqual(store.items.first?.id, "p101")
        let requests = await http.requests; XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Referer"), "https://api.example.com/")
        let item = try XCTUnwrap(store.items.first), detail = try await store.detail(item)
        XCTAssertEqual(detail.lines.count, 2)
        let streams = try await store.resolve(item, episode: detail.lines[0].episodes[0])
        let stream = try XCTUnwrap(streams.first)
        XCTAssertEqual(stream.quality, "720P"); XCTAssertEqual(stream.headers["Origin"], "https://api.example.com")
        try store.checkAuthority(stream); store.remove(item.sourceID)
        XCTAssertThrowsError(try store.checkAuthority(stream))
    }
    func testForeignTamperedAndStalePreviewsCannotGrant() async throws {
        let disk = MemoryDisk(), store = SDStore(persistence: disk, transport: FixtureHTTP(), resolver: FixtureDNS())
        let text = String(decoding: try fixture("cms-import.json"), as: UTF8.self)
        let preview = try await store.previewImport(text)
        let other = SDStore(persistence: MemoryDisk(), transport: FixtureHTTP(), resolver: FixtureDNS())
        XCTAssertThrowsError(try other.commitImport(preview))
        let tampered = SDImportPreview(name: preview.name, summary: preview.summary, httpDomains: preview.httpDomains, mediaDomains: preview.mediaDomains, bytes: Data("[]".utf8), digest: preview.digest, issuer: preview.issuer, token: preview.token, revision: preview.revision, created: preview.created)
        XCTAssertThrowsError(try store.commitImport(tampered))
        let expired = SDImportPreview(name: preview.name, summary: preview.summary, httpDomains: preview.httpDomains, mediaDomains: preview.mediaDomains, bytes: preview.bytes, digest: preview.digest, issuer: preview.issuer, token: preview.token, revision: preview.revision, created: Date(timeIntervalSinceNow: -601))
        XCTAssertThrowsError(try store.commitImport(expired))
        disk.failWrites = true
        XCTAssertThrowsError(try store.commitImport(preview)); XCTAssertTrue(store.sources.isEmpty)
        disk.failWrites = false; try store.commitImport(preview)
        let id = try assertNewSourceDisabled(store, disk: disk)
        store.setEnabled(id, enabled: true)
        XCTAssertEqual(store.sources.first?.enabled, true)
        let next = try await store.previewImport(text)
        let revisionBeforeRevocation = store.authorizationRevision
        store.setEnabled(id, enabled: false)
        XCTAssertGreaterThan(store.authorizationRevision, revisionBeforeRevocation)
        XCTAssertEqual(store.sources.first?.enabled, false)
        XCTAssertThrowsError(try store.commitImport(next))
    }
    func testImportRejectsExcludedChannelsBadHashesOversizeAndUnsupportedTVBox() async throws {
        let store = SDStore(persistence: MemoryDisk(), transport: FixtureHTTP(), resolver: FixtureDNS())
        let original = try SDValue.object(fixture("video.idjplugin"))
        for type in ["music", "comic", "novel", "live", "telegram"] {
            var object = original, m = original["manifest"] as! [String: Any]; m["type"] = type; object["manifest"] = m
            await expectFailure { _ = try await store.previewImport(String(decoding: SDValue.json(object), as: UTF8.self)) }
        }
        var bad = original, files = original["files"] as! [String: String]
        files["main.js"]! += "\n// tamper"; bad["files"] = files
        await expectFailure { _ = try await store.previewImport(String(decoding: SDValue.json(bad), as: UTF8.self)) }
        await expectFailure { _ = try await store.previewImport(String(repeating: "x", count: (2 << 20) + 1)) }
        await expectFailure { _ = try await store.previewImport(#"{"sites":[{"key":"bad","name":"Python","type":3,"api":"https://api.example.com/spider.py"}]}"#) }
        XCTAssertTrue(store.sources.isEmpty)
    }
    func testOnlyVideoSubscriptionEntriesAreRetainedAndNoRemoteExcludedFetch() async throws {
        let http = FixtureHTTP(), store = SDStore(persistence: MemoryDisk(), transport: http, resolver: FixtureDNS())
        let text = #"{"cms":[{"name":"CMS","api":"https://api.example.com/vod"}],"plugins":[{"id":"org.example.audio","name":"not video","type":"music","manifest":"https://private.invalid/never"}]}"#
        let p = try await store.previewImport(text); try store.commitImport(p)
        XCTAssertEqual(store.sources.count, 1); XCTAssertEqual(store.sources.first?.kind, .cms)
        let requests = await http.requests; XCTAssertTrue(requests.isEmpty)
    }
    func testSignedPluginAuthorPinRejectsUnsignedUpdate() async throws {
        var object = try SDValue.object(fixture("video.idjplugin")), m = object["manifest"] as! [String: Any]
        let script = (object["files"] as! [String: String])["main.js"]!
        let key = Curve25519.Signing.PrivateKey(), hash = SDVideoManifest.fileHash(Data(script.utf8))
        let payload = Data(["idj1", "org.example.synthetic", "1.0.0", "main.js:" + hash].joined(separator: "\n").utf8)
        let signature = try key.signature(for: payload)
        m["integrity"] = ["files": ["main.js": hash], "signature": ["alg": "ed25519", "publicKey": key.publicKey.rawRepresentation.base64EncodedString(), "value": signature.base64EncodedString()]]
        object["manifest"] = m
        let store = SDStore(persistence: MemoryDisk(), transport: FixtureHTTP(), resolver: FixtureDNS())
        let signed = try await store.previewImport(String(decoding: SDValue.json(object), as: UTF8.self)); try store.commitImport(signed)
        let unsigned = try await store.previewImport(String(decoding: fixture("video.idjplugin"), as: UTF8.self))
        XCTAssertThrowsError(try store.commitImport(unsigned))
    }
    func testCMSXMLAndTVBoxCMSAreRealSupportedPaths() async throws {
        let data = try fixture("cms-rss.xml"), o = try XCTUnwrap(SDCMSXML.decode(data))
        XCTAssertEqual(SDCMS.categories(o).first?.id, "7")
        let store = SDStore(persistence: MemoryDisk(), transport: FixtureHTTP(), resolver: FixtureDNS())
        let text = #"{"sites":[{"type":0,"name":"XML CMS","api":"https://api.example.com/vod","permissions":{"http":["api.example.com"],"media":["media.example.com","img.example.com"]}}]}"#
        let p = try await store.previewImport(text); try store.commitImport(p)
        XCTAssertEqual(store.sources.first?.kind, .tvbox)
        let envelope = try JSONDecoder().decode(SDEnvelope.self, from: XCTUnwrap(try storeDisk(store)))
        let record = try XCTUnwrap(envelope.records.first)
        let base = SDItem(id: "101", sourceID: record.source.id, title: "XML", cover: "", subtitle: "")
        let detail = try SDCMS.detail(o, item: base, record: record)
        XCTAssertEqual(detail.lines.count, 2)
        XCTAssertNil(SDCMSXML.decode(Data("<!DOCTYPE rss [<!ENTITY a SYSTEM 'file:///etc/passwd'>]><rss>&a;</rss>".utf8)))
    }
    func testFailedEnableCannotGrantAndFirstWriteIsDisabled() async throws {
        let disk = MemoryDisk(), http = FixtureHTTP()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        let preview = try await store.previewImport(String(decoding: fixture("cms-import.json"), as: UTF8.self))
        try store.commitImport(preview)
        let id = try assertNewSourceDisabled(store, disk: disk)
        let before = try disk.load(), revision = store.authorizationRevision
        disk.failWrites = true
        store.setEnabled(id, enabled: true)
        XCTAssertEqual(store.sources.first?.enabled, false)
        XCTAssertEqual(store.authorizationRevision, revision)
        XCTAssertEqual(try disk.load(), before)
        XCTAssertEqual(disk.successfulWrites.count, 1)
        await store.selectSource(id)
        XCTAssertNil(store.selectedSourceID)
        let requests = await http.requests; XCTAssertTrue(requests.isEmpty)
        disk.failWrites = false
        store.setEnabled(id, enabled: true)
        XCTAssertEqual(store.sources.first?.enabled, true)
        XCTAssertGreaterThan(store.authorizationRevision, revision)
        let persisted = try JSONDecoder().decode(SDEnvelope.self, from: XCTUnwrap(disk.load()))
        XCTAssertEqual(persisted.records.first?.source.enabled, true)
    }
    func testApprovedUpdatesNeverSilentlyEnableOrReenable() async throws {
        let disk = MemoryDisk(), http = FixtureHTTP()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        let text = String(decoding: try fixture("cms-import.json"), as: UTF8.self)
        try store.commitImport(try await store.previewImport(text))
        let id = try assertNewSourceDisabled(store, disk: disk)
        try store.commitImport(try await store.previewImport(text))
        XCTAssertEqual(store.sources.first?.enabled, false)
        store.setEnabled(id, enabled: true)
        try store.commitImport(try await store.previewImport(text))
        XCTAssertEqual(store.sources.first?.enabled, true)
        store.setEnabled(id, enabled: false)
        try store.commitImport(try await store.previewImport(text))
        XCTAssertEqual(store.sources.first?.enabled, false)
        let reloaded = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        XCTAssertEqual(reloaded.sources.first?.enabled, false)
        XCTAssertEqual(reloaded.sources.count, 1)
        let requests = await http.requests; XCTAssertTrue(requests.isEmpty)
    }
    func testFailedRevocationWriteStillRevokesIssuedStreamThenDurableRemoval() async throws {
        let disk = MemoryDisk(), http = FixtureHTTP()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        try store.commitImport(try await store.previewImport(String(decoding: fixture("cms-import.json"), as: UTF8.self)))
        let id = try assertNewSourceDisabled(store, disk: disk)
        store.setEnabled(id, enabled: true)
        await store.selectSource(id)
        let item = try XCTUnwrap(store.items.first)
        let detail = try await store.detail(item)
        let streams = try await store.resolve(item, episode: XCTUnwrap(detail.lines.first?.episodes.first))
        let stream = try XCTUnwrap(streams.first)
        try store.checkAuthority(stream)
        let durableBefore = try disk.load()
        disk.failWrites = true
        let revision = store.authorizationRevision
        store.setEnabled(id, enabled: false)
        XCTAssertGreaterThan(store.authorizationRevision, revision)
        XCTAssertEqual(store.sources.first?.enabled, false)
        XCTAssertNil(store.selectedSourceID)
        XCTAssertThrowsError(try store.checkAuthority(stream))
        XCTAssertEqual(try disk.load(), durableBefore) // Failed disk writes cannot claim durable revocation.
        XCTAssertEqual(disk.successfulWrites.count, 2) // Import + explicit enable; failing write did not persist.
        disk.failWrites = false
        store.remove(id) // Explicit successful persistence closes the durable state too.
        let reloaded = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        XCTAssertTrue(reloaded.sources.isEmpty)
        XCTAssertThrowsError(try store.checkAuthority(stream))
    }
    func testFailedRemovalImmediatelyRevokesButDoesNotClaimDiskWriteSucceeded() async throws {
        let disk = MemoryDisk(), http = FixtureHTTP()
        let store = SDStore(persistence: disk, transport: http, resolver: FixtureDNS())
        try store.commitImport(try await store.previewImport(String(decoding: fixture("cms-import.json"), as: UTF8.self)))
        let id = try assertNewSourceDisabled(store, disk: disk)
        store.setEnabled(id, enabled: true)
        await store.selectSource(id)
        let durableBefore = try disk.load(), revision = store.authorizationRevision
        disk.failWrites = true
        store.remove(id)
        XCTAssertTrue(store.sources.isEmpty)
        XCTAssertNil(store.selectedSourceID)
        XCTAssertGreaterThan(store.authorizationRevision, revision)
        XCTAssertEqual(try disk.load(), durableBefore)
        XCTAssertEqual(disk.successfulWrites.count, 2) // Import + explicit enable; failing write did not persist.
        let count = await http.requests.count
        await store.selectSource(id)
        let after = await http.requests.count
        XCTAssertEqual(after, count)
    }
    private func storeDisk(_ store: SDStore) throws -> Data? {
        // Public state is sufficient; synthesize only a checked CMS record from the actual committed source.
        let source = try XCTUnwrap(store.sources.first)
        return try JSONEncoder().encode(SDEnvelope(schema: 1, records: [SDRecord(source: source, api: "https://api.example.com/vod")]))
    }
    private func expectFailure(_ body: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do { try await body(); XCTFail("Expected rejection", file: file, line: line) } catch { }
    }
}
