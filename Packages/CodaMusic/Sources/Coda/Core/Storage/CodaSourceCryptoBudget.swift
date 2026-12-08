import Foundation

/// Renewable per-second work allowance, not a lifetime cap after 64 songs.
/// Output is charged as well, so repeated small compressed bombs remain bounded.
struct CodaSourceCryptoBudget {
    static let maximumCalls = 512
    static let maximumBytes = 8 * 1024 * 1024
    private var windowStart: TimeInterval?
    private var calls = 0
    private var bytes = 0

    mutating func consume(inputBytes: Int, now: TimeInterval) -> Bool {
        guard now.isFinite, inputBytes >= 0 else { return false }
        if windowStart == nil || now < windowStart! || now - windowStart! >= 1 {
            windowStart = now; calls = 0; bytes = 0
        }
        guard calls < Self.maximumCalls, inputBytes <= Self.maximumBytes - bytes else { return false }
        calls += 1; bytes += inputBytes
        return true
    }

    mutating func chargeOutput(_ count: Int) -> Bool {
        guard count >= 0, count <= Self.maximumBytes - bytes else { return false }
        bytes += count
        return true
    }
}
