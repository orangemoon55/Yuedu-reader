// Native fixture tests for the eventual merged CodaMusic test target. NOT RUN in Alpine.
import XCTest
import YingxiaMusic
@testable import CodaCore

@MainActor
final class YingxiaSettingsAndLyricsTests: XCTestCase {
    func testSettingsPersistActualResolverGatesWithoutTouchingOldPreferences() throws {
        let name = "yingxia.settings.fixture." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("keep", forKey: "audioQuality")
        let settings = YingxiaMusicSettings(defaults: defaults)
        XCTAssertFalse(settings.onlineTTML)
        XCTAssertEqual(settings.quality, .losslessPreferred)
        settings.enabledChannels = []
        settings.quality = .losslessOnly
        settings.hywKey = ""
        let restored = YingxiaMusicSettings(defaults: defaults)
        XCTAssertEqual(restored.configuration.enabledProviders, [.lx])
        XCTAssertEqual(restored.configuration.quality, .losslessOnly)
        XCTAssertEqual(defaults.string(forKey: "audioQuality"), "keep")
        restored.setEnabled(.hyw, true)
        XCTAssertFalse(restored.configuration.enabledProviders.contains(.hyw))
        restored.hywKey = " fixture-user-key "
        XCTAssertTrue(restored.configuration.enabledProviders.contains(.hyw))
    }

    func testTTMLParserAdapterPreservesWordsSpacesAndDurations() throws {
        let text = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="1s" end="3s"><span begin="1s" end="2s">Silver </span><span begin="2s" end="3s">rain</span></p></div></body></tt>
        """
        let native = try XCTUnwrap(MusicLyrics.parseTTML(text, platform: .netease))
        let result = try XCTUnwrap(YingxiaOnlineLyrics.adapt(native))
        XCTAssertEqual(result.lines.first?.words?.map(\.text), ["Silver ", "rain"])
        XCTAssertEqual(result.lines.first?.words?.map(\.start), [1, 2])
        XCTAssertEqual(result.lines.first?.words?.map(\.duration), [1, 1])
        XCTAssertEqual(result.timeline?.first?.duration, 2)
        XCTAssertEqual(result.timeline?.first?.timingKind, .precise)
        XCTAssertNil(YingxiaOnlineLyrics.adapt(try XCTUnwrap(MusicLyrics.parse("[00:01.00]line only", platform: .netease))))
    }

    func testMirrorValidationAndRevision() throws {
        let name = "yingxia.mirror.fixture." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = YingxiaMusicSettings(defaults: defaults)
        XCTAssertFalse(settings.saveMirrorTemplate("http://lyrics.example/%s.ttml"))
        XCTAssertEqual(settings.lyricsRevision, 0)
        XCTAssertTrue(settings.saveMirrorTemplate("https://lyrics.example/%p/%s.ttml"))
        XCTAssertEqual(settings.lyricsRevision, 1)
        XCTAssertTrue(settings.saveMirrorTemplate(""))
        XCTAssertEqual(settings.lyricsRevision, 2)
    }
}
