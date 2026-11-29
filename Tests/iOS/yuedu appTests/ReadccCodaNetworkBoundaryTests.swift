import Foundation
import Dispatch
import XCTest
@testable import CodaCore

/// Local bytes and injected blocking closures only: never DNS, sockets, scripts,
/// WebKit, accounts, or a TLS bypass. Foundation parser is identical for media.
final class ReadccCodaHTTPResponseFramingTests: XCTestCase {
    private let chunkHead = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
    private func decode(_ wire: String, limit: Int = 1024, headOnly: Bool = false) throws -> Data {
        var parser = CodaHTTPResponseFraming(bodyLimit: limit, headOnly: headOnly)
        var body = Data()
        try parser.append(Data(wire.utf8), endOfStream: true, emit: { body.append($0) })
        XCTAssertTrue(parser.isComplete)
        return body
    }
    func testCompleteChunkAndTrailerAtEverySplitIncludingBytewise() throws {
        for tail in ["0\r\n\r\n", "0\r\nX-Checksum: fixture\r\n\r\n"] {
            let wire = Data((chunkHead + "3\r\nabc\r\n2\r\nde\r\n" + tail).utf8)
            for split in 0...wire.count {
                var parser = CodaHTTPResponseFraming(bodyLimit: 5)
                var output = Data()
                try parser.append(Data(wire.prefix(split)), emit: { output.append($0) })
                XCTAssertFalse(parser.isComplete, "No success before EOF, split \(split)")
                try parser.append(Data(wire.dropFirst(split)), endOfStream: true, emit: { output.append($0) })
                XCTAssertTrue(parser.isComplete); XCTAssertEqual(output, Data("abcde".utf8))
            }
            var parser = CodaHTTPResponseFraming(bodyLimit: 5)
            var output = Data()
            for byte in wire { try parser.append(Data([byte]), emit: { output.append($0) }) }
            XCTAssertFalse(parser.isComplete)
            try parser.append(Data(), endOfStream: true, emit: { output.append($0) })
            XCTAssertTrue(parser.isComplete); XCTAssertEqual(output.count, 5)
        }
    }
    func testResourceFixtures() throws {
        struct Fixture: Decodable { let name: String; let wire: String; let accepts: Bool; let body: String? }
        let data = try XCTUnwrap(Data(base64Encoded: "WwogIHsibmFtZSI6ImNodW5rLWVtcHR5LWNvbXBsZXRlIiwid2lyZSI6IkhUVFAvMS4xIDIwMCBPS1xyXG5UcmFuc2Zlci1FbmNvZGluZzogY2h1bmtlZFxyXG5cclxuMFxyXG5cclxuIiwiYWNjZXB0cyI6dHJ1ZSwiYm9keSI6IiJ9LAogIHsibmFtZSI6ImNodW5rLXplcm8tbGluZS1vbmx5Iiwid2lyZSI6IkhUVFAvMS4xIDIwMCBPS1xyXG5UcmFuc2Zlci1FbmNvZGluZzogY2h1bmtlZFxyXG5cclxuMFxyXG4iLCJhY2NlcHRzIjpmYWxzZX0sCiAgeyJuYW1lIjoiY2h1bmstdHJhaWxlci1jb21wbGV0ZSIsIndpcmUiOiJIVFRQLzEuMSAyMDAgT0tcclxuVHJhbnNmZXItRW5jb2Rpbmc6IGNodW5rZWRcclxuXHJcbjFcclxueFxyXG4wXHJcblgtSGFzaDogZml4dHVyZVxyXG5cclxuIiwiYWNjZXB0cyI6dHJ1ZSwiYm9keSI6IngifSwKICB7Im5hbWUiOiJjaHVuay10cmFpbGVyLXRydW5jYXRlZCIsIndpcmUiOiJIVFRQLzEuMSAyMDAgT0tcclxuVHJhbnNmZXItRW5jb2Rpbmc6IGNodW5rZWRcclxuXHJcbjFcclxueFxyXG4wXHJcblgtSGFzaDogZml4dHVyZVxyXG4iLCJhY2NlcHRzIjpmYWxzZX0sCiAgeyJuYW1lIjoiY2h1bmstZXh0cmEtYnl0ZSIsIndpcmUiOiJIVFRQLzEuMSAyMDAgT0tcclxuVHJhbnNmZXItRW5jb2Rpbmc6IGNodW5rZWRcclxuXHJcbjBcclxuXHJcbngiLCJhY2NlcHRzIjpmYWxzZX0sCiAgeyJuYW1lIjoiVEUtYW5kLUNMIiwid2lyZSI6IkhUVFAvMS4xIDIwMCBPS1xyXG5UcmFuc2Zlci1FbmNvZGluZzogY2h1bmtlZFxyXG5Db250ZW50LUxlbmd0aDogMFxyXG5cclxuMFxyXG5cclxuIiwiYWNjZXB0cyI6ZmFsc2V9LAogIHsibmFtZSI6ImR1cGxpY2F0ZS1zYW1lLUNMIiwid2lyZSI6IkhUVFAvMS4xIDIwMCBPS1xyXG5Db250ZW50LUxlbmd0aDogMVxyXG5jb250ZW50LWxlbmd0aDogMVxyXG5cclxueCIsImFjY2VwdHMiOmZhbHNlfSwKICB7Im5hbWUiOiJkdXBsaWNhdGUtY29uZmxpY3QtQ0wiLCJ3aXJlIjoiSFRUUC8xLjEgMjAwIE9LXHJcbkNvbnRlbnQtTGVuZ3RoOiAxXHJcbkNvbnRlbnQtTGVuZ3RoOiAyXHJcblxyXG54IiwiYWNjZXB0cyI6ZmFsc2V9LAogIHsibmFtZSI6IkNMLWV4YWN0Iiwid2lyZSI6IkhUVFAvMS4xIDIwMCBPS1xyXG5Db250ZW50LUxlbmd0aDogMVxyXG5cclxueCIsImFjY2VwdHMiOnRydWUsImJvZHkiOiJ4In0sCiAgeyJuYW1lIjoiQ0wtc2hvcnQiLCJ3aXJlIjoiSFRUUC8xLjEgMjAwIE9LXHJcbkNvbnRlbnQtTGVuZ3RoOiAyXHJcblxyXG54IiwiYWNjZXB0cyI6ZmFsc2V9LAogIHsibmFtZSI6IkNMLWxvbmciLCJ3aXJlIjoiSFRUUC8xLjEgMjAwIE9LXHJcbkNvbnRlbnQtTGVuZ3RoOiAwXHJcblxyXG54IiwiYWNjZXB0cyI6ZmFsc2V9LAogIHsibmFtZSI6InJlZGlyZWN0Iiwid2lyZSI6IkhUVFAvMS4xIDMwMiBGb3VuZFxyXG5Mb2NhdGlvbjogaHR0cHM6Ly9leGFtcGxlLnRlc3QvbmV4dFxyXG5cclxuIiwiYWNjZXB0cyI6ZmFsc2V9Cl0K"))
        let fixtures = try JSONDecoder().decode([Fixture].self, from: data)
        XCTAssertEqual(fixtures.count, 12)
        for fixture in fixtures {
            if fixture.accepts { XCTAssertEqual(try decode(fixture.wire), Data((fixture.body ?? "").utf8), fixture.name) }
            else { XCTAssertThrowsError(try decode(fixture.wire), fixture.name) }
        }
    }
    func testEveryTruncatedPrefixRejected() {
        let wire = Data((chunkHead + "3\r\nabc\r\n0\r\nX-A: b\r\n\r\n").utf8)
        for end in 0..<wire.count {
            var parser = CodaHTTPResponseFraming(bodyLimit: 10)
            XCTAssertThrowsError(try parser.append(Data(wire.prefix(end)), endOfStream: true, emit: { _ in }), "prefix \(end)")
        }
    }
    func testZeroLineIsNotTerminalAndLaterExtraBytesRejected() throws {
        var parser = CodaHTTPResponseFraming(bodyLimit: 5)
        try parser.append(Data((chunkHead + "1\r\na\r\n0\r\n").utf8), emit: { _ in })
        XCTAssertFalse(parser.isComplete)
        XCTAssertThrowsError(try parser.append(Data(), endOfStream: true, emit: { _ in }))
        var complete = CodaHTTPResponseFraming(bodyLimit: 5)
        try complete.append(Data((chunkHead + "0\r\n\r\n").utf8), emit: { _ in })
        XCTAssertFalse(complete.isComplete)
        XCTAssertThrowsError(try complete.append(Data("x".utf8), endOfStream: true, emit: { _ in }))
    }
    func testAmbiguousFramingMalformedLengthsAndSmugglingRejected() {
        let fields = [
            "Transfer-Encoding: chunked\r\nContent-Length: 0",
            "Content-Length: 0\r\ncontent-length: 0", "Content-Length: 0\r\nContent-Length: 1",
            "Content-Length: 0, 0", "Content-Length: +1", "Content-Length: -1", "Content-Length: 1x",
            "Content-Length: 999999999999999999999999", "Content-Length:",
            "Transfer-Encoding: gzip, chunked", "Transfer-Encoding: chunked, chunked",
            "Transfer-Encoding: chunked\r\ntransfer-encoding: chunked",
            " Content-Length: 1", "Content-Length : 1", "Content-Length: 1\nX: y"
        ]
        for field in fields {
            let wire = "HTTP/1.1 200 OK\r\n" + field + "\r\n\r\n"
            XCTAssertThrowsError(try decode(wire), field)
            XCTAssertThrowsError(try decode(wire, headOnly: true), "HEAD: " + field)
        }
    }
    func testExactLengthCloseDelimitedHEADAndNoBody() throws {
        XCTAssertEqual(try decode("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc"), Data("abc".utf8))
        for body in ["ab", "abcd"] {
            XCTAssertThrowsError(try decode("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\n" + body))
        }
        XCTAssertEqual(try decode("HTTP/1.0 200 OK\r\n\r\nabc"), Data("abc".utf8))
        XCTAssertEqual(try decode("HTTP/1.1 200 OK\r\nContent-Length: 9999\r\n\r\n", headOnly: true).count, 0)
        XCTAssertThrowsError(try decode("HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nx", headOnly: true))
        XCTAssertEqual(try decode("HTTP/1.1 204 No Content\r\n\r\n").count, 0)
        XCTAssertThrowsError(try decode("HTTP/1.1 204 No Content\r\n\r\nx"))
        XCTAssertThrowsError(try decode("HTTP/1.1 302 Found\r\nLocation: https://example.test/\r\n\r\n"))
        XCTAssertThrowsError(try decode("NOTHTTP 200 OK\r\n\r\n"))
        var fixed = CodaHTTPResponseFraming(bodyLimit: 1)
        try fixed.append(Data("HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nx".utf8), emit: { _ in })
        XCTAssertFalse(fixed.isComplete)
        XCTAssertThrowsError(try fixed.append(Data("y".utf8), endOfStream: true, emit: { _ in }))
    }
    func testChunkSyntaxTrailerBoundsAndByteLimits() throws {
        for tail in ["0\r\n", "0\r\n\r", "0\r\nX: y\r\n", "0\r\n\r\nEXTRA", "1\r\naXX0\r\n\r\n",
                     "+1\r\na\r\n0\r\n\r\n", " 1\r\na\r\n0\r\n\r\n", "1;foo=bar\r\na\r\n0\r\n\r\n",
                     "FFFFFFFFFFFFFFFFFFFFFFFF\r\n", "0\r\nContent-Length: 0\r\n\r\n",
                     "0\r\nTransfer-Encoding: chunked\r\n\r\n", "0\r\n Authorization: x\r\n\r\n",
                     "0\r\nX: a\r\nx: b\r\n\r\n", "0\r\nSet-Cookie: x\r\n\r\n"] {
            XCTAssertThrowsError(try decode(chunkHead + tail), tail)
        }
        XCTAssertEqual(try decode(chunkHead + "5\r\nabcde\r\n0\r\n\r\n", limit: 5).count, 5)
        XCTAssertThrowsError(try decode(chunkHead + "6\r\nabcdef\r\n0\r\n\r\n", limit: 5))
        XCTAssertThrowsError(try decode("HTTP/1.1 200 OK\r\nContent-Length: 6\r\n\r\nabcdef", limit: 5))
        XCTAssertThrowsError(try decode("HTTP/1.1 200 OK\r\n\r\nabcdef", limit: 5))
        let tooMany = (0..<33).map { "X-\($0): v\r\n" }.joined()
        XCTAssertThrowsError(try decode(chunkHead + "0\r\n" + tooMany + "\r\n"))
        let bigTrailers = (0..<16).map { "X-\($0): " + String(repeating: "a", count: 600) + "\r\n" }.joined()
        XCTAssertThrowsError(try decode(chunkHead + "0\r\n" + bigTrailers + "\r\n"))
        XCTAssertThrowsError(try decode(chunkHead + String(repeating: "0", count: 1024)))
        XCTAssertThrowsError(try decode("HTTP/1.1 200 OK\r\nX: " + String(repeating: "a", count: 65536) + "\r\n\r\n"))
    }
}

final class ReadccCodaBoundedDNSResolverTests: XCTestCase {
    private final class Gate: @unchecked Sendable {
        let entered: XCTestExpectation
        let release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var calls = 0
        private var active = 0
        private var peak = 0
        private let notifyThrough: Int
        init(entered: XCTestExpectation, notifyThrough: Int = 1) { self.entered = entered; self.notifyThrough = notifyThrough }
        func lookup(_ host: String) throws -> [String] {
            lock.lock(); calls += 1; active += 1; peak = max(peak, active); let notify = calls <= notifyThrough; lock.unlock()
            if notify { entered.fulfill() }
            // Finite test cleanup even if an assertion fails; no real resolver.
            _ = release.wait(timeout: .now() + 3)
            lock.lock(); active -= 1; lock.unlock()
            return [host]
        }
        func counts() -> (Int, Int, Int) {
            lock.lock(); defer { lock.unlock() }; return (calls, active, peak)
        }
        func unblock() { for _ in 0..<128 { release.signal() } }
    }
    private func assertFailure(_ task: Task<[String], Error>, cancellation: Bool) async {
        do { _ = try await task.value; XCTFail("Expected cancellation/deadline") }
        catch {
            if cancellation { XCTAssertTrue(error is CancellationError, "\(error)") }
            else { XCTAssertEqual(error as? CodaBoundedDNSResolver.Failure, .deadlineExceeded) }
        }
    }
    func testCancellationDoesNotReleaseActualInFlightSlotsOrSpawnMoreWorkers() async throws {
        let entered = expectation(description: "two blocking workers"); entered.expectedFulfillmentCount = 2
        let gate = Gate(entered: entered, notifyThrough: 2); defer { gate.unblock() }
        let pool = CodaBoundedDNSResolver(limit: 2, lookup: { try gate.lookup($0) })
        let a = Task { try await pool.resolve("first", deadline: .now() + 2) }
        let b = Task { try await pool.resolve("second", deadline: .now() + 2) }
        await fulfillment(of: [entered], timeout: 1)
        let start = Date(); a.cancel(); b.cancel()
        await assertFailure(a, cancellation: true); await assertFailure(b, cancellation: true)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        for _ in 0..<32 {
            do { _ = try await pool.resolve("must-not-start", deadline: .now() + 1); XCTFail("Expected saturated") }
            catch { XCTAssertEqual(error as? CodaBoundedDNSResolver.Failure, .saturated) }
        }
        XCTAssertEqual(gate.counts().0, 2); XCTAssertEqual(gate.counts().1, 2); XCTAssertEqual(gate.counts().2, 2)
        // Old lookup results return only after their callers have already left.
        gate.unblock()
    }
    func testDeadlineReturnsWhileWorkerRemainsBoundAndExpiredAnswerIsDiscarded() async throws {
        let entered = expectation(description: "slow blocking worker")
        let gate = Gate(entered: entered); defer { gate.unblock() }
        let pool = CodaBoundedDNSResolver(limit: 1, lookup: { try gate.lookup($0) })
        let start = Date()
        let slow = Task { try await pool.resolve("stale-answer", deadline: .now() + .milliseconds(150)) }
        await fulfillment(of: [entered], timeout: 1)
        await assertFailure(slow, cancellation: false)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertEqual(gate.counts().1, 1)
        do { _ = try await pool.resolve("must-not-start", deadline: .now() + 1); XCTFail("Expected saturated") }
        catch { XCTAssertEqual(error as? CodaBoundedDNSResolver.Failure, .saturated) }
        XCTAssertEqual(gate.counts().0, 1)
        gate.unblock()
        // Reuse the SAME pool: slots recover only when stale workers return.
        var fresh: [String]?
        for _ in 0..<100 {
            do { fresh = try await pool.resolve("new-answer", deadline: .now() + 1); break }
            catch CodaBoundedDNSResolver.Failure.saturated { try await Task.sleep(nanoseconds: 5_000_000) }
        }
        XCTAssertEqual(fresh, ["new-answer"])
        XCTAssertEqual(gate.counts().0, 2); XCTAssertEqual(gate.counts().2, 1)
    }
    func testAlreadyExpiredOrCancelledWaitersNeverStartBlockingLookup() async {
        let unexpected = expectation(description: "no lookup"); unexpected.isInverted = true
        let pool = CodaBoundedDNSResolver(limit: 1, lookup: { _ in unexpected.fulfill(); return [] })
        do { _ = try await pool.resolve("expired", deadline: .now() - .milliseconds(1)); XCTFail("Expected deadline") }
        catch { XCTAssertEqual(error as? CodaBoundedDNSResolver.Failure, .deadlineExceeded) }
        let cancelled = Task { () async throws -> [String] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await pool.resolve("cancelled", deadline: .now() + 1)
        }
        await assertFailure(cancelled, cancellation: true)
        await fulfillment(of: [unexpected], timeout: 0.05)
    }
    func testSuccessAndLookupFailurePropagateWithoutDNS() async throws {
        let ok = CodaBoundedDNSResolver(limit: 1, lookup: { _ in ["8.8.8.8", "1.1.1.1"] })
        let answer = try await ok.resolve("fixture.test", deadline: .now() + 1)
        XCTAssertEqual(answer, ["8.8.8.8", "1.1.1.1"])
        struct FixtureError: Error {}
        let bad = CodaBoundedDNSResolver(limit: 1, lookup: { _ in throw FixtureError() })
        do { _ = try await bad.resolve("fixture.test", deadline: .now() + 1); XCTFail("Expected lookup failure") }
        catch { XCTAssertTrue(error is FixtureError) }
    }
}

final class ReadccCodaNetworkPolicyBoundaryTests: XCTestCase {
    func testExactCIDRAndAllExistingSpecialAddressConstraints() {
        for address in ["0.1.2.3", "10.0.0.1", "127.0.0.1", "100.64.0.0", "100.127.255.255",
                        "169.254.1.1", "172.16.0.0", "172.31.255.255", "192.168.1.1",
                        "192.0.0.0", "192.0.0.9", "192.0.0.255", "192.0.2.0", "192.0.2.255",
                        "198.18.0.0", "198.19.255.255", "198.51.100.0", "198.51.100.255",
                        "203.0.113.0", "203.0.113.255", "224.0.0.1", "255.255.255.255",
                        "01.2.3.4", "1.2.3", "1.2.3.256", "::1"] {
            XCTAssertFalse(CodaSourceNetworkPolicy.publicIPv4(address), address)
        }
        for address in ["192.0.1.1", "192.0.3.1", "192.2.1.1", "198.51.99.255", "198.51.101.0",
                        "203.0.112.255", "203.0.114.0", "100.63.255.255", "100.128.0.0",
                        "172.15.255.255", "172.32.0.0", "8.8.8.8"] {
            XCTAssertTrue(CodaSourceNetworkPolicy.publicIPv4(address), address)
        }
        for raw in ["http://example.test/a", "https://user:pass@example.test/a", "https://example.test:444/a",
                    "https://localhost/a", "https://example.local/a", "https://10.0.0.1/a",
                    "https://[::1]/a", "https://example.test/a#fragment"] {
            XCTAssertFalse(CodaSourceNetworkPolicy.allowedURL(URL(string: raw)!), raw)
        }
        XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader("authorization", "fixture"))
        XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader("cookie", "fixture"))
        XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader("host", "example.test"))
    }
}
