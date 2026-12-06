import XCTest
@testable import YingxiaMusic

final class YingxiaMusicTests: XCTestCase {
    func testDefaultGatesAndTrueIDs() {
        let configuration = YingxiaMusicConfiguration()
        XCTAssertEqual(configuration.quality, .losslessPreferred)
        XCTAssertEqual(MusicProviderID.gd, .gdstudio)
        XCTAssertEqual(MusicProviderID.gd.rawValue, "gdstudio")
        XCTAssertFalse(configuration.enabled(.hyw))
        XCTAssertEqual(configuration.makeProviders(health: MusicHealth(file: nil)).count, 5)
        let off = YingxiaMusicConfiguration(enabledProviders: [])
        XCTAssertTrue(off.makeProviders(health: MusicHealth(file: nil)).isEmpty)
    }
    func testLXMappingAndQuality() {
        XCTAssertEqual(LXSourceKey.platform("tx"), .qq)
        XCTAssertNil(LXSourceKey.platform("kg"))
        XCTAssertEqual(LXSourceKey.quality(from: ["128k", "320k", "flac"], for: .lossless), "flac")
        XCTAssertNil(LXSourceKey.quality(from: ["flac"], for: .standard))
        let info = LXSourceKey.musicInfo(songID: "123_456", platform: .migu, track: nil)
        XCTAssertEqual(info["songmid"]?.string, "456")
        XCTAssertEqual(info["contentId"]?.string, "123")
    }
    func testAuthenticQualityCodes() {
        XCTAssertEqual(VKeysProvider.code(for: .lossless), "10")
        XCTAssertEqual(VKeysProvider.code(for: .high), "8")
        XCTAssertEqual(GDStudioProvider.bitrate(for: .lossless), "999")
        XCTAssertEqual(NianxinProvider.levels(for: .standard), ["standard"])
    }
    func testXinghaiLastAndProbeDoesNotTrustLabels() {
        XCTAssertEqual(MusicRoutes.current.order.suffix(2).map(\.provider), [.xinghai, .xinghai])
        XCTAssertNil(MusicProber.sniff(Data("not really flac".utf8), totalLength: nil))
        XCTAssertEqual(MusicProber.completeness(duration: 30, expected: 200), .preview)
    }
    func testGDBudget() async throws {
        let health = MusicHealth(file: nil)
        for _ in 0..<50 { try await health.admit("gdstudio") }
        do { try await health.admit("gdstudio"); XCTFail("budget must reject request 51") }
        catch let error as MusicProviderError {
            guard case .rateLimited = error else { return XCTFail("wrong error") }
        }
    }
}
