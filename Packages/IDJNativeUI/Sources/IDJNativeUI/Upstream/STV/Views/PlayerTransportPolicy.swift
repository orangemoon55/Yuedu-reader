import Foundation

enum AdjustSide { case brightness, volume }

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

    /// Use the touch-down point, not the finger position after crossing a strip boundary.
    static func adjustmentSide(x: CGFloat, width: CGFloat, edge: CGFloat) -> AdjustSide? {
        guard width > 0, x >= edge, x <= width else { return nil }
        if x < width * 0.20 { return .brightness }
        if x > width * 0.80 { return .volume }
        return nil
    }

    static func panIntent(dx: Double, dy: Double, edge: Bool, adjustmentZone: Bool,
                          canSeek: Bool, speedMode: Bool, startY: CGFloat, height: CGFloat) -> PanIntent {
        guard dx.isFinite, dy.isFinite, !edge, !speedMode else { return .none }
        if abs(dx) > abs(dy) { return canSeek ? .seek : .none }
        guard abs(dy) > abs(dx), startY >= 44, startY <= height - 44 else { return .none }
        return adjustmentZone ? .adjust : .page
    }

    static func pageStep(dy: Double, pageHeight: Double) -> Int {
        let threshold = min(90, max(1, pageHeight) * 0.18)
        return dy < -threshold ? 1 : (dy > threshold ? -1 : 0)
    }
}
