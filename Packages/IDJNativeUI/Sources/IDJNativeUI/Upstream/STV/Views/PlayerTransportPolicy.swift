import Foundation

/// UI-only contracts. Keep the reader's transport geometry without importing its playback engine.
enum PlayerTransportLayout {
    static let skipVisibleSide: CGFloat = 54
    static let skipHitSide: CGFloat = 72
    static let skipGlyphSize: CGFloat = 26
    static let primaryVisibleSide: CGFloat = 54
    static let primaryHitSide: CGFloat = 76
    static let primaryGlyphSize: CGFloat = 28
    static let spacing: CGFloat = 20
    static let toolbarHitSide: CGFloat = 44
    static let toolbarGlyphSize: CGFloat = 17
}

enum PlayerTransportPolicy {
    static let transportSeconds: Double = 15
    // Existing short-drama double-tap semantics deliberately remain ±10 seconds.
    static let doubleTapSeconds: Double = 10

    static func canOperate(ready: Bool, firstFrame: Bool, buffering: Bool, failed: Bool) -> Bool {
        ready && firstFrame && !buffering && !failed
    }

    /// Match the coordinator's end margin: a skip must not accidentally advance the episode.
    static func seekTarget(time: Double, delta: Double, duration: Double) -> Double? {
        guard time.isFinite, delta.isFinite, duration.isFinite, duration > 0 else { return nil }
        let target = time + delta
        guard target.isFinite else { return nil }
        return min(max(0, duration - 0.5), max(0, target))
    }

    static func seekFraction(time: Double, delta: Double, duration: Double) -> Double? {
        guard let target = seekTarget(time: time, delta: delta, duration: duration) else { return nil }
        return target / duration
    }

    enum PanIntent: Equatable { case none, page, adjust, seek }

    /// Direction locks on the first deliberate movement; a vertical centre swipe always belongs to paging.
    static func panIntent(dx: Double, dy: Double, edge: Bool, adjustmentZone: Bool,
                          canSeek: Bool, speedMode: Bool) -> PanIntent {
        guard dx.isFinite, dy.isFinite, !edge, !speedMode else { return .none }
        if abs(dy) > abs(dx) * 1.2 { return adjustmentZone ? .adjust : .page }
        if canSeek, abs(dx) > abs(dy) * 1.2 { return .seek }
        return .none
    }

    static func pageStep(dy: Double, pageHeight: Double) -> Int {
        let threshold = min(90, max(1, pageHeight) * 0.18)
        return dy < -threshold ? 1 : (dy > threshold ? -1 : 0)
    }
}
