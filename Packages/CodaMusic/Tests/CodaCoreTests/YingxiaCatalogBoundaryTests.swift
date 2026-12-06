// Native source fixtures only. Not executed in Alpine; no live endpoints required.
import Foundation
import XCTest
import YingxiaMusic
@testable import CodaCore

@MainActor
final class YingxiaCatalogBoundaryTests: XCTestCase {
    func testParallelPrivilegeHydratesImmutableTrackWithoutLosingIdentity() throws {
        let data = Data(#"{"songs":[{"id":42,"name":"fixture","ar":[{"id":7,"name":"artist"}],"al":{"id":8,"name":"album"},"dt":120000,"fee":0}],"privileges":[{"id":42,"fee":4,"pl":0,"st":-1}]}"#.utf8)
        let response = try CodaYingxiaCatalog.nativeDetails(data)
        let track = try XCTUnwrap(response.songs.first)
        XCTAssertEqual(track.id, 42)
        XCTAssertEqual(track.artists.first?.id, 7)
        XCTAssertEqual(track.album.id, 8)
        XCTAssertEqual(track.durationMS, 120000)
        XCTAssertEqual(track.embeddedPrivilege?.fee, 4)
        XCTAssertEqual(track.embeddedPrivilege?.st, -1)
        XCTAssertThrowsError(try CodaYingxiaCatalog.upstreamTrack(track))
        let restored = try JSONDecoder().decode(Track.self, from: JSONEncoder().encode(track))
        XCTAssertEqual(restored.embeddedPrivilege, track.embeddedPrivilege)
    }

    func testKnownFeeAndNoCopyrightNeverReachBuiltInResolver() throws {
        for text in [#"{"id":42,"name":"fixture","fee":1}"#,
                     #"{"id":42,"name":"fixture","fee":0,"noCopyrightRcmd":{}}"#,
                     #"{"id":42,"name":"fixture","fee":0,"privilege":{"id":42,"st":-1}}"#] {
            let track = try JSONDecoder().decode(Track.self, from: Data(text.utf8))
            XCTAssertThrowsError(try CodaYingxiaCatalog.upstreamTrack(track))
        }
    }

    func testUnsupportedPublicFeedsFailWithoutLegacyNetworkFallback() async {
        do { _ = try await NeteaseAPI.homeTopSongs(areaID: 0); XCTFail("unsupported API must not fetch old discovery") }
        catch { XCTAssertTrue(error is CodaYingxiaCatalog.Failure) }
        do { _ = try await QishuiMusicAPI.shared.listeningScenes(); XCTFail("unsupported API must not fetch old feed") }
        catch { XCTAssertTrue(error is CodaYingxiaCatalog.Failure) }
    }

    func testUnknownQQRightsRemainUnknownAfterPersistence() throws {
        let track = MusicTrack(platform: .qq, songID: "actualMID", title: "fixture", artists: ["artist"])
        XCTAssertNil(track.catalogPlaybackFee)
        let restored = try JSONDecoder().decode(MusicTrack.self, from: JSONEncoder().encode(track))
        XCTAssertNil(restored.catalogPlaybackFee)
        XCTAssertEqual(restored.ids[.qq], "actualMID")
    }
}
