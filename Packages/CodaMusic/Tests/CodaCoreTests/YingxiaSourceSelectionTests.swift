import XCTest
@testable import CodaCore

final class YingxiaSourceSelectionTests: XCTestCase {
    private func source(_ id: String) -> CodaSourceManifest {
        CodaSourceManifest(id: id, name: id, providers: [])
    }
    func testManualSelectionIgnoresAutomaticPrefix() {
        let a = source("A"), b = source("B")
        XCTAssertEqual(CodaYingxiaLXProvider.sourceCandidates(all: [a, b], automatic: [b], requestedSourceID: "A").map(\.id), ["A"])
    }
    func testManualMissingSourceNeverFallsBack() {
        let b = source("B")
        XCTAssertTrue(CodaYingxiaLXProvider.sourceCandidates(all: [b], automatic: [b], requestedSourceID: "A").isEmpty)
    }
    func testAutomaticSelectionPreservesConfiguredOrder() {
        let a = source("A"), b = source("B")
        XCTAssertEqual(CodaYingxiaLXProvider.sourceCandidates(all: [a, b], automatic: [b, a], requestedSourceID: nil).map(\.id), ["B", "A"])
    }
    func testExplicitSelectionDoesNotMutateAutomaticChoice() {
        let a = source("A"), b = source("B"), automatic = [source("B")]
        _ = CodaYingxiaLXProvider.sourceCandidates(all: [a, b], automatic: automatic, requestedSourceID: "A")
        XCTAssertEqual(automatic.map(\.id), ["B"])
    }
}
