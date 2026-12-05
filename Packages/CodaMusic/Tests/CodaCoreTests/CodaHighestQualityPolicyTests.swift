import XCTest
@testable import CodaCore

final class CodaHighestQualityPolicyTests: XCTestCase {
    enum Failure: Error { case unavailable }
    struct Probe {
        let source: String
        let quality: AudioQuality
    }

    func testActualTierNotRequestedTokenDeterminesWinner() {
        XCTAssertTrue(CodaHighestQualityPolicy.isBetter(quality: .lossless, bitrate: nil,
            than: .exhigh, bitrate: 999_000))
        XCTAssertFalse(CodaHighestQualityPolicy.isBetter(quality: .exhigh, bitrate: 999_000,
            than: .lossless, bitrate: nil))
        XCTAssertFalse(CodaHighestQualityPolicy.isBetter(quality: .lossless, bitrate: 999_000,
            than: .lossless, bitrate: 128_000), "Equal-tier evidence preserves preferred source")
        XCTAssertEqual(CodaHighestQualityPolicy.rank(nil), -1)
    }

    func testAllAdvancedAndUnknownTokensRemainProbeable() {
        let declared = ["128k", "flac", "hires", "master", "atmos", "futureCodec"]
        XCTAssertEqual(CodaHighestQualityPolicy.tokens(in: declared),
            ["master", "atmos", "hires", "flac", "128k", "futureCodec"])
    }

    func testCustomProviderMappingNeverAssumesNetease() {
        XCTAssertEqual(CustomUnblockSource.musicProvider("tx"), .qq)
        XCTAssertEqual(CustomUnblockSource.musicProvider("kg"), .kugou)
        XCTAssertEqual(CustomUnblockSource.musicProvider("sd"), .qishui)
        XCTAssertNil(CustomUnblockSource.musicProvider("kw"))
        XCTAssertNil(CustomUnblockSource.musicProvider("unknown"))
    }

    @MainActor
    func testTierOrSourceFailureContinuesAndStableTieKeepsPreference() async throws {
        var visited: [Int] = []
        let winner = try await CodaHighestQualityPolicy.best(attempts: [0, 1, 2, 3], validate: {}, acquire: { index in
            visited.append(index)
            if index == 0 { throw Failure.unavailable }
            return Probe(source: String(index), quality: index == 1 ? .exhigh : .lossless)
        }, isBetter: { CodaHighestQualityPolicy.rank($0.quality) > CodaHighestQualityPolicy.rank($1.quality) })
        XCTAssertEqual(visited, [0, 1, 2, 3])
        XCTAssertEqual(winner?.source, "2")
    }

    @MainActor
    func testActualHighestTierFinishesWithoutFurtherDownloads() async throws {
        var visited: [Int] = []
        let winner = try await CodaHighestQualityPolicy.best(attempts: [0, 1, 2], validate: {}, acquire: { index in
            visited.append(index)
            return Probe(source: String(index), quality: .hires)
        }, isOptimal: { CodaHighestQualityPolicy.rank($0.quality) == 4 },
        isBetter: { CodaHighestQualityPolicy.rank($0.quality) > CodaHighestQualityPolicy.rank($1.quality) })
        XCTAssertEqual(winner?.quality, .hires)
        XCTAssertEqual(visited, [0])
    }

    @MainActor
    func testDeadlinePreservesWinnerWhenLaterSourceStalls() async throws {
        let winner = try await CodaHighestQualityPolicy.best(attempts: [0, 1], budget: 0.05, validate: {}, acquire: { index in
            if index == 1 { try await Task.sleep(nanoseconds: 2_000_000_000) }
            return Probe(source: String(index), quality: .lossless)
        }, isBetter: { CodaHighestQualityPolicy.rank($0.quality) > CodaHighestQualityPolicy.rank($1.quality) })
        XCTAssertEqual(winner?.source, "0")
    }

    @MainActor
    func testRevokedWinnerIsNotReturnedAfterLaterFailure() async throws {
        var revoked = false
        let winner = try await CodaHighestQualityPolicy.best(attempts: [0, 1], validate: {}, acquire: { index in
            if index == 1 { revoked = true; throw Failure.unavailable }
            return Probe(source: String(index), quality: .lossless)
        }, isValid: { _ in !revoked }, isBetter: { _, _ in false })
        XCTAssertNil(winner)
    }

    @MainActor
    func testOwningPlaybackCancellationDoesNotReturnEarlierWinner() async {
        let operation = Task { @MainActor in
            try await CodaHighestQualityPolicy.best(attempts: [0, 1], validate: {}, acquire: { index in
                if index == 1 { try await Task.sleep(nanoseconds: 2_000_000_000) }
                return Probe(source: String(index), quality: .lossless)
            }, isBetter: { _, _ in false })
        }
        operation.cancel()
        do { _ = try await operation.value; XCTFail("Expected cancellation") }
        catch is CancellationError {}
        catch { XCTFail("Unexpected error: \(error)") }
    }
}
