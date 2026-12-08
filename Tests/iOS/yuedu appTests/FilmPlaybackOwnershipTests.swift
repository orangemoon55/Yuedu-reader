import XCTest
@testable import yuedu_app

/// Authored native tests. No URLSession/provider or Node source executes.
@MainActor final class FilmPlaybackOwnershipTests: XCTestCase {
    private func fixture() -> (CatVodVideo, CatVodRoute, CatVodEpisode) {
        let a = CatVodEpisode(id: "a", title: "one", playID: "opaque-one")
        let b = CatVodEpisode(id: "b", title: "two", playID: "opaque-two")
        let r = CatVodRoute(id: "r", flag: "main", name: "route", episodes: [a, b])
        let v = CatVodVideo(id: "v", title: "fixture", poster: "", remarks: "", summary: "", actor: "", director: "", year: "", area: "", routes: [r])
        return (v, r, a)
    }
    private func ticket() -> CatVodPlayTicket {
        CatVodPlayTicket(id: UUID(), stream: VideoStream(url: URL(string: "https://example.com/synthetic.mp4")!, headers: [:]))
    }
    func testTakeoverReleasesSessionLeaseAndClearsController() async throws {
        let (v, r, e) = fixture(); let ticket = ticket(); var released: [UUID] = []
        let session = YingxiaCatVodPlaybackSession(sourceID: "s", siteKey: "k", detail: v, route: r, episode: e,
            resolver: { _, _ in ticket }, releaser: { released.append($0) })
        session.start(); await session.waitForResolution()
        let controller = try XCTUnwrap(session.controller)
        // Claiming ownership does not prepare/play the synthetic URL.
        FilmAudioHost.claim(controller); FilmAudioHost.revoke()
        XCTAssertNil(session.controller); XCTAssertEqual(released, [ticket.id])
        session.close(); FilmAudioHost.revoke(); XCTAssertEqual(released, [ticket.id])
    }
    func testCancelledLateResolutionReleasesIncomingTicket() async {
        let (v, r, e) = fixture(); let ticket = ticket(); var released: [UUID] = []
        let releaseObserved = expectation(description: "Cancelled incoming ticket released")
        var continuation: CheckedContinuation<CatVodPlayTicket, Never>?
        let session = YingxiaCatVodPlaybackSession(sourceID: "s", siteKey: "k", detail: v, route: r, episode: e,
            resolver: { _, _ in await withCheckedContinuation { continuation = $0 } },
            releaser: { released.append($0); releaseObserved.fulfill() })
        session.start()
        while continuation == nil { await Task.yield() }
        session.close(); continuation?.resume(returning: ticket)
        // The cancelled task must finish cleanup even though close cleared its stored handle.
        await fulfillment(of: [releaseObserved], timeout: 2)
        XCTAssertNil(session.controller); XCTAssertEqual(released, [ticket.id])
    }
    func testNextEpisodeResolvesAgainAndReleasesPreviousLease() async {
        let (v, r, e) = fixture(); var requested: [String] = []; var issued: [UUID] = []; var released: [UUID] = []
        let session = YingxiaCatVodPlaybackSession(sourceID: "s", siteKey: "k", detail: v, route: r, episode: e,
            resolver: { _, episode in
                requested.append(episode.id); let t = self.ticket(); issued.append(t.id); return t
            }, releaser: { released.append($0) })
        session.start(); await session.waitForResolution()
        session.advanceToNextEpisode(); await session.waitForResolution()
        XCTAssertEqual(requested, ["a", "b"]); XCTAssertEqual(released, [issued[0]])
        session.close(); XCTAssertEqual(released, issued)
    }
    func testBookVideoWithoutSessionStillStopsOnTakeover() {
        let c = VideoPlaybackController(link: ticket().stream, title: "standalone")
        FilmAudioHost.claim(c); FilmAudioHost.revoke()
        XCTAssertNil(c.player.currentItem); XCTAssertNil(c.ksKernel.engine)
    }
}
