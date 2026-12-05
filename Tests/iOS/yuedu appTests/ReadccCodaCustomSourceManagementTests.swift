import XCTest
@testable import CodaCore

/// Offline storage tests; these do not initialize or execute JavaScript.
final class ReadccCodaCustomSourceManagementTests: XCTestCase {
    private let script = "lx.on(lx.EVENT_NAMES.request, () => 'https://example.test/a.mp3'); lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}});"
    private let initialization = #"{"sources":{"wy":{"type":"music","actions":["musicUrl"],"qualitys":["128k"]}}}"#
    func testGitHubBlobNormalizesWithoutNetwork() throws {
        XCTAssertEqual(try CustomSourceStore.scriptURL("https://github.com/owner/repo/blob/main/source.js").absoluteString,
                       "https://raw.githubusercontent.com/owner/repo/main/source.js")
        for url in ["https://example.test/source.js?token=fixture", "https://example.test/source.html", "http://example.test/source.js", "https://localhost/source.js"] {
            XCTAssertThrowsError(try CustomSourceStore.scriptURL(url))
        }
    }
    func testBindingDoesNotGrantTrustAndDuplicateNamesAreSeparate() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CodaDeviceMediaStore(directory: root)
        let first = try store.stageSource(script: script, fallbackName: "Same")
        let second = try store.stageSource(script: script, fallbackName: "Same")
        XCTAssertNotEqual(first.id, second.id)
        try store.bindSourceURL(first.id, address: "https://github.com/owner/repo/blob/main/source.js")
        XCTAssertFalse(store.manifest.sources[0].isApproved)
        XCTAssertEqual(store.manifest.sources[0].scriptSHA256, CodaDeviceMediaStore.digest(script))
        try store.bindSourceURL(first.id, address: nil)
        XCTAssertNil(store.manifest.sources[0].sourceURL)
        XCTAssertEqual(try store.script(for: first.id), script)
    }
    func testRefreshPreservesIDButRevokesTrustAndRejectsStaleResponse() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CodaDeviceMediaStore(directory: root)
        let first = try store.install(script: script, name: "Fixture", initializationJSON: initialization)
        try store.bindSourceURL(first.id, address: "https://example.test/source.js")
        let expected = store.manifest.sources[0]
        let lease = try store.lease(sourceID: first.id, provider: "wy")
        XCTAssertFalse(try store.refreshSource(expected, script: script))
        XCTAssertNoThrow(try store.checkLease(lease))
        XCTAssertTrue(try store.refreshSource(expected, script: script + "\n// version two"))
        XCTAssertEqual(store.manifest.sources[0].id, first.id)
        XCTAssertNotEqual(store.manifest.sources[0].payloadName ?? first.id + ".js", first.payloadName ?? first.id + ".js")
        XCTAssertFalse(store.manifest.sources[0].isApproved)
        XCTAssertFalse(store.manifest.sources[0].isEnabled)
        XCTAssertThrowsError(try store.checkLease(lease))
        XCTAssertThrowsError(try store.refreshSource(expected, script: script))
    }
    func testTamperedPayloadFailsDigestCheck() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CodaDeviceMediaStore(directory: root)
        let first = try store.stageSource(script: script, fallbackName: "Fixture")
        try Data((script + "\n// tampered").utf8).write(to: root.appendingPathComponent(first.payloadName!))
        XCTAssertThrowsError(try store.script(for: first.id))
    }
}
