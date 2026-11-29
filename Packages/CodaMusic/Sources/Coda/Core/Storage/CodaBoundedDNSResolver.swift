import Foundation
import Dispatch

/// Bounds *running blocking lookups*, not just awaiters. A cancelled/deadline
/// waiter returns promptly, but its slot remains occupied until lookup returns.
/// Saturation fails closed without queuing more work. getaddrinfo itself cannot
/// be interrupted; permanently stuck system calls can exhaust this small pool.
final class CodaBoundedDNSResolver: @unchecked Sendable {
    enum Failure: Error, Equatable { case deadlineExceeded, saturated }
    typealias Lookup = @Sendable (String) throws -> [String]
    private final class Ticket: @unchecked Sendable {
        let host: String
        let deadline: DispatchTime
        // All mutable fields are exclusively owned by the control queue.
        var continuation: CheckedContinuation<[String], Error>?
        var result: Result<[String], Error>?
        var timer: DispatchSourceTimer?
        init(_ host: String, _ deadline: DispatchTime) { self.host = host; self.deadline = deadline }
    }
    private let control = DispatchQueue(label: "Coda.custom-source.dns.control")
    private let workers = DispatchQueue(label: "Coda.custom-source.dns.blocking", qos: .utility, attributes: .concurrent)
    private let limit: Int
    private let lookup: Lookup
    private var running = 0

    init(limit: Int = 4, lookup: @escaping Lookup) {
        precondition(limit > 0); self.limit = limit; self.lookup = lookup
    }

    func resolve(_ host: String, deadline: DispatchTime) async throws -> [String] {
        try Task.checkCancellation()
        let ticket = Ticket(host, deadline)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                control.async {
                    if let result = ticket.result { continuation.resume(with: result); return }
                    ticket.continuation = continuation
                    guard DispatchTime.now().uptimeNanoseconds < ticket.deadline.uptimeNanoseconds else {
                        self.finish(ticket, .failure(Failure.deadlineExceeded)); return
                    }
                    guard self.running < self.limit else {
                        self.finish(ticket, .failure(Failure.saturated)); return
                    }
                    self.running += 1
                    let timer = DispatchSource.makeTimerSource(queue: self.control)
                    timer.schedule(deadline: ticket.deadline)
                    timer.setEventHandler { self.finish(ticket, .failure(Failure.deadlineExceeded)) }
                    ticket.timer = timer; timer.resume()
                    self.workers.async {
                        let result = Result { try self.lookup(ticket.host) }
                        self.control.async {
                            // ONLY the actual blocking worker's return releases a slot.
                            self.running -= 1
                            guard ticket.result == nil else { return } // discard stale answers
                            guard DispatchTime.now().uptimeNanoseconds < ticket.deadline.uptimeNanoseconds else {
                                self.finish(ticket, .failure(Failure.deadlineExceeded)); return
                            }
                            self.finish(ticket, result)
                        }
                    }
                }
            }
        } onCancel: {
            self.control.async { self.finish(ticket, .failure(CancellationError())) }
        }
    }

    private func finish(_ ticket: Ticket, _ result: Result<[String], Error>) {
        guard ticket.result == nil else { return }
        ticket.result = result
        ticket.timer?.setEventHandler {}; ticket.timer?.cancel(); ticket.timer = nil
        let continuation = ticket.continuation; ticket.continuation = nil
        continuation?.resume(with: result)
    }
}
