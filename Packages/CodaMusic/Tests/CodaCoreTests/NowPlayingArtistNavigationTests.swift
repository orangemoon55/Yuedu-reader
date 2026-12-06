import Foundation
import XCTest
@testable import CodaCore

/// Pure fixtures only: no activation, keychain, player or network operations.
final class NowPlayingArtistNavigationTests: XCTestCase {
    private func track(_ source: ProviderSongSource, id: Int = 51, mid: String? = nil,
                       artists: [ArtistRef] = [.init(id: 33, name: "artist")]) -> Track {
        let song = ProviderSong(id: id, name: "song", artists: "artist", album: "album",
                                coverURL: nil, duration: 60, source: source, qqMid: mid)
        return Track(id: id, song: song, artists: artists, album: .init(id: 0, name: "album", picUrl: nil))
    }

    func testSourceIsTrackMetadataNotCurrentBrowseOrTransportLabel() {
        let qq = track(.qq, mid: "qq-mid", artists: [.init(id: -733, name: "薛之谦")])
        XCTAssertEqual(NowPlayingArtistNavigationPolicy.provider(for: qq), .qq)
        XCTAssertEqual(NowPlayingArtistNavigationPolicy.artists(for: qq).map(\.id), [-733])
        XCTAssertEqual(NowPlayingArtistNavigationPolicy.provider(for: track(.netease)), .netease)
        XCTAssertNil(NowPlayingArtistNavigationPolicy.provider(for: track(.qq)))
        XCTAssertNil(NowPlayingArtistNavigationPolicy.provider(for: track(.netease, id: 0)))
    }

    func testImportedAndCustomAudioNeverUseDefaultNeteaseProvider() {
        let local = Track(deviceName: "file", artist: "薛之谦", album: "", duration: 60,
                          localID: UUID().uuidString, custom: nil)
        let ref = CodaCustomTrackReference(sourceID: UUID().uuidString, provider: "tx",
                                          musicInfoJSON: "{\"songmid\":\"qq-mid\",\"source\":\"tx\"}")
        let custom = Track(deviceName: "custom", artist: "薛之谦", album: "", duration: 60,
                           localID: nil, custom: ref)
        for item in [local, custom] {
            XCTAssertNil(NowPlayingArtistNavigationPolicy.provider(for: item))
            XCTAssertTrue(NowPlayingArtistNavigationPolicy.artists(for: item).isEmpty)
        }
    }

    func testNativeArtistIDsStayExactAndInvalidCreditsAreNotLinks() {
        let native = track(.netease, artists: [.init(id: 33, name: "artist"), .init(id: -733, name: "foreign"),
                                               .init(id: 0, name: "missing"), .init(id: 34, name: " \n")])
        XCTAssertEqual(NowPlayingArtistNavigationPolicy.artists(for: native), [.init(id: 33, name: "artist")])
        XCTAssertEqual(NowPlayingArtistCredits.resolve(in: [native], for: native.musicIdentity).map(\.id), [33, 34])
        XCTAssertTrue(NowPlayingArtistCredits.resolve(in: [native], for: track(.netease, id: 52).musicIdentity).isEmpty)
        XCTAssertTrue(NowPlayingArtistCredits.resolve(in: [native], for: track(.qq, mid: "same-name").musicIdentity).isEmpty)
    }

    func testOnlyExactFirstActivationCommitCanAuthorizeNavigation() {
        let origin = NowPlayingArtistNavigationSession(revision: UUID(), provider: .netease, ticket: UUID(),
            authenticationKey: "fixture-origin", authenticationEpoch: UUID(), activationGeneration: UUID())
        let ticket = UUID(), revision = UUID(), key = "fixture-target"
        func receipt(provider: MusicProvider = .qq, rev: UUID? = nil, t: UUID? = nil,
                     k: String? = nil, epoch: UUID? = nil, generation: UUID? = nil) -> NowPlayingArtistNavigationSession {
            .init(revision: rev ?? revision, provider: provider, ticket: t ?? ticket,
                  authenticationKey: k ?? key, authenticationEpoch: epoch ?? origin.authenticationEpoch,
                  activationGeneration: generation ?? origin.activationGeneration)
        }
        let committed = receipt()
        XCTAssertTrue(committed.isCommit(from: origin, to: .qq, ticket: ticket, authenticationKey: key))
        for stale in [receipt(provider: .netease), receipt(rev: origin.revision), receipt(t: UUID()),
                      receipt(k: "other-account"), receipt(epoch: UUID()), receipt(generation: UUID())] {
            XCTAssertFalse(stale.isCommit(from: origin, to: .qq, ticket: ticket, authenticationKey: key))
            XCTAssertNotEqual(stale, committed)
        }
        XCTAssertFalse(committed.isCommit(from: origin, to: .kugou, ticket: ticket, authenticationKey: key))
        XCTAssertFalse(receipt(t: origin.ticket).isCommit(from: origin, to: .qq,
                                                        ticket: origin.ticket, authenticationKey: key))
        XCTAssertNotEqual(receipt(rev: UUID()), committed, "A later same-provider account revision is stale")
    }
}
