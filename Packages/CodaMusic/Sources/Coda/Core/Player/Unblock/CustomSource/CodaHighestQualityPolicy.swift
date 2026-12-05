import Foundation

/// Declared tokens only schedule probes. A winner is ranked exclusively from
/// the downloaded, decodable acquisition, never from a script's claim.
enum CodaHighestQualityPolicy {
    static let tokenOrder = ["jymaster", "master", "sky", "spatial", "jyeffect", "atmos_plus", "atmos",
                             "hires", "flac24bit", "flac", "wav", "ape", "320k", "192k", "128k"]

    static func tokens(in declared: [String]) -> [String] {
        tokenOrder.filter(declared.contains) + declared.filter { !tokenOrder.contains($0) }.sorted()
    }

    static func rank(_ actual: AudioQuality?) -> Int {
        switch actual {
        case .standard: return 0
        case .higher: return 1
        case .exhigh: return 2
        case .lossless: return 3
        case .hires, .jyeffect, .sky, .jymaster: return 4
        case nil: return -1
        }
    }

    /// Equal evidence keeps the stable source/token order, not response timing.
    static func isBetter(quality: AudioQuality?, bitrate: Int?, than other: AudioQuality?, bitrate otherBitrate: Int?) -> Bool {
        rank(quality) > rank(other)
    }

    static let totalBudget: TimeInterval = 12
    static let attemptBudget: TimeInterval = 4
    struct Deadline: Error {}
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @MainActor
    static func withTimeout<Value>(_ seconds: TimeInterval,
        operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        guard seconds > 0 else { throw Deadline() }
        return try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw Deadline()
            }
            defer { group.cancelAll() }
            guard let value = try await group.next() else { throw Deadline() }
            return value
        }
    }

    /// Budget expiry returns the best validated file already acquired. User /
    /// session cancellation still throws. A timed-out media task is cancelled
    /// and its temporary file released before another probe can begin.
    @MainActor
    static func best<Attempt, Value>(attempts: [Attempt], budget: TimeInterval = totalBudget,
        validate: () throws -> Void,
        acquire: @escaping @MainActor (Attempt) async throws -> Value,
        isValid: (Value) -> Bool = { _ in true },
        isOptimal: (Value) -> Bool = { _ in false },
        isBetter: (Value, Value) -> Bool) async throws -> Value? {
        let deadline = now + max(0, budget)
        var winner: Value?
        for attempt in attempts {
            try Task.checkCancellation(); try validate()
            if let old = winner, !isValid(old) { winner = nil }
            guard now < deadline else { break }
            do {
                let value = try await withTimeout(min(attemptBudget, deadline - now)) { try await acquire(attempt) }
                try Task.checkCancellation(); try validate()
                guard isValid(value) else { continue }
                if let old = winner {
                    if !isValid(old) || isBetter(value, old) { winner = value }
                } else { winner = value }
                if let winner, isOptimal(winner) { break }
            } catch is CancellationError {
                // Cancellation from our deadline's losing child must not be
                // confused with a cancellation of the owning playback task.
                try Task.checkCancellation(); try validate()
            } catch { try Task.checkCancellation(); try validate() }
        }
        try Task.checkCancellation(); try validate()
        if let old = winner, !isValid(old) { winner = nil }
        return winner
    }
}

extension CodaDeviceMediaLibrary {
    /// Probe safe candidates within a bounded budget; the highest actual tier
    /// found wins, with an immediate finish at validated Hi-Res.
    func acquireHighest(_ references: [CodaCustomTrackReference], durationMS: Int,
                        budget: TimeInterval = CodaHighestQualityPolicy.totalBudget,
                        validate: @escaping @MainActor () throws -> Void = {}) async throws -> CodaSourceAcquisition {
        struct Attempt { let reference: CodaCustomTrackReference; let token: String }
        var attempts: [Attempt] = []
        for ref in references {
            try ref.validate()
            guard let source = sources.first(where: { $0.id == ref.sourceID && $0.isEnabled && $0.isApproved }),
                  let provider = source.providers.first(where: { $0.id == ref.provider && $0.actions.contains("musicUrl") }) else { continue }
            attempts += CodaHighestQualityPolicy.tokens(in: provider.qualities).map { Attempt(reference: ref, token: $0) }
        }
        // Token priority is global, while equal tokens preserve source preference.
        let ordered = attempts.enumerated().sorted {
            let a = CodaHighestQualityPolicy.tokenOrder.firstIndex(of: $0.element.token) ?? Int.max
            let b = CodaHighestQualityPolicy.tokenOrder.firstIndex(of: $1.element.token) ?? Int.max
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
        let winner = try await CodaHighestQualityPolicy.best(attempts: ordered, budget: budget, validate: validate, acquire: { attempt in
            try await self.acquire(attempt.reference, preferredQuality: .hires, alwaysHighest: false,
                durationMS: durationMS, requestedToken: attempt.token, routingValidation: validate)
        }, isValid: { (try? $0.check()) != nil && $0.quality != nil },
        isOptimal: { CodaHighestQualityPolicy.rank($0.quality) == 4 },
        isBetter: { candidate, old in
            // A source revoked during a later probe cannot remain the winner.
            if (try? old.check()) == nil { return true }
            return CodaHighestQualityPolicy.isBetter(quality: candidate.quality, bitrate: candidate.bitrate,
                than: old.quality, bitrate: old.bitrate)
        })
        guard let winner else { throw CodaDeviceMediaError.unavailable }
        try winner.check()
        return winner
    }
}
