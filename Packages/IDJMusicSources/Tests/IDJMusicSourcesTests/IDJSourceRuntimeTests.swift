import XCTest
@testable import IDJMusicSources

@MainActor
final class IDJSourceRuntimeTests: XCTestCase {
    private let script = #"""
    lx.on(lx.EVENT_NAMES.request, async ({action,info}) => {
      if (action === 'wait') { await new Promise(r => setTimeout(r, 1100)); return 'ok'; }
      if (action === 'digest') return lx.utils.crypto.md5('abc');
      return info;
    });
    setTimeout(() => lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{name:'fixture',type:'music',actions:['musicUrl','wait','digest','echo'],qualitys:['128k']}}}), 1);
    """#
    func testInitializationAndCodaFullInfoShape() async throws {
        let runtime = try await IDJSourceRuntime.load(script: script, name: "fixture")
        defer { runtime.close() }
        XCTAssertTrue(runtime.isUsable)
        let inited = try JSONSerialization.jsonObject(with: Data(runtime.initializationJSON.utf8)) as? [String: Any]
        XCTAssertNotNil(inited?["sources"])
        let response = try await runtime.invoke(action: "echo", provider: "wy", infoJSON: #"{"keyword":"fixture","limit":30}"#)
        let info = try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any]
        XCTAssertEqual(info?["keyword"] as? String, "fixture")
        let digest = try await runtime.invoke(action: "digest", provider: "wy", infoJSON: "{}")
        XCTAssertEqual(digest, #""900150983cd24fb0d6963f7d28e17f72""#)
    }
    func testLongTimerAndClose() async throws {
        let runtime = try await IDJSourceRuntime.load(script: script)
        let start = Date()
        let response = try await runtime.invoke(action: "wait", provider: "wy", infoJSON: "{}")
        XCTAssertEqual(response, #""ok""#)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 1)
        runtime.close(); runtime.close()
        XCTAssertFalse(runtime.isUsable)
    }
    func testOwnerCanRevokeDuringInitialization() async {
        do {
            _ = try await IDJSourceRuntime.load(script: script, sessionOwner: { $0.close() })
            XCTFail("revoked runtime must not initialize")
        } catch { XCTAssertEqual((error as? IDJRuntimeError)?.code, "E_CANCELLED") }
    }
}
