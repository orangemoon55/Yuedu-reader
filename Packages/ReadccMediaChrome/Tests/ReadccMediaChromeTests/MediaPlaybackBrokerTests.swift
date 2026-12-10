import XCTest
@testable import ReadccMediaChrome

final class MediaPlaybackBrokerTests: XCTestCase {
    @MainActor func testTransferInvalidatesBeforeSynchronousStop() {
        let broker = MediaPlaybackBroker()
        var events: [String] = []
        var first: MediaPlaybackLease?
        first = broker.claim(.shortDrama) {
            XCTAssertFalse(first?.isCurrent ?? true)
            XCTAssertNil(broker.owner)
            events.append("shortDrama stopped")
        }
        XCTAssertTrue(first?.isCurrent == true)
        let film = broker.claim(.film) { events.append("film stopped") }
        XCTAssertEqual(events, ["shortDrama stopped"])
        XCTAssertTrue(film?.isCurrent == true)
        XCTAssertFalse(first?.isCurrent ?? true)
    }

    @MainActor func testSameOwnerNextItemHasDifferentAuthority() {
        let broker = MediaPlaybackBroker()
        var stopped = 0
        let old = broker.claim(.film) { stopped += 1 }
        let next = broker.claim(.film) { stopped += 1 }
        XCTAssertEqual(stopped, 1)
        XCTAssertFalse(old?.isCurrent ?? true)
        old?.release()
        XCTAssertTrue(next?.isCurrent == true)
        XCTAssertEqual(broker.owner, .film)
        next?.release()
        XCTAssertNil(broker.owner)
        XCTAssertEqual(stopped, 1, "release is not a second engine stop")
    }

    @MainActor func testReentrantClaimRefusedDuringRevocation() {
        let broker = MediaPlaybackBroker()
        var reentrant: MediaPlaybackLease?
        let old = broker.claim(.reading) {
            reentrant = broker.claim(.coda) { XCTFail("must never install this callback") }
            broker.revokeAll()
        }
        let next = broker.claim(.shortDrama) {}
        XCTAssertNil(reentrant)
        XCTAssertFalse(old?.isCurrent ?? true)
        XCTAssertTrue(next?.isCurrent == true)
        XCTAssertEqual(broker.owner, .shortDrama)
    }

    @MainActor func testRevokeAllStopsOnceAndOldReleaseCannotSteal() {
        let broker = MediaPlaybackBroker()
        var count = 0
        let old = broker.claim(.coda) { count += 1 }
        broker.revokeAll()
        broker.revokeAll()
        XCTAssertEqual(count, 1)
        XCTAssertNil(broker.owner)
        let reading = broker.claim(.reading) {}
        old?.release()
        XCTAssertTrue(reading?.isCurrent == true)
    }

    @MainActor func testAllOwnerPairsStopBeforeReturningNewLease() {
        let owners: [MediaPlaybackOwner] = [.reading, .coda, .shortDrama, .film]
        for outgoing in owners {
            for incoming in owners {
                let broker = MediaPlaybackBroker()
                var stopped = false
                let old = broker.claim(outgoing) { stopped = true }
                let next = broker.claim(incoming) {}
                XCTAssertTrue(stopped)
                XCTAssertFalse(old?.isCurrent ?? true)
                XCTAssertTrue(next?.isCurrent == true)
                XCTAssertEqual(broker.owner, incoming)
            }
        }
    }
}
