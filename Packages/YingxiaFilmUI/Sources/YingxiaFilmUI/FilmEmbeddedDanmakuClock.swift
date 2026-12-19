import Foundation
import Perception

/// Value clock only: no player, audio ownership, or transport commands.
/// Reader AV fallback publishes once/second, so project at most 1.25 s between
/// values. A stale publisher freezes rather than letting comments run away.
struct FilmEmbeddedDanmakuTime: Equatable {
    var position = 0.0
    var isPlaying = false
    var rate = 1.0
    var wall = 0.0
    var identity = ""
    var revision = 0
    var serial = 0
    func time(at now: Double) -> Double {
        position + (isPlaying ? max(0, min(1.25, now - wall)) * rate : 0)
    }
    mutating func update(identity: String, position: Double, isPlaying: Bool, rate: Double, at now: Double) {
        let position = position.isFinite ? max(0, position) : 0
        let rate = rate.isFinite && rate > 0 ? min(8, max(0.25, rate)) : 1
        // Pausing anchors to the host's exact value; seeks rebuild existing sprites.
        if self.identity != identity || position < self.position - 0.05 || abs(position - time(at: now)) > 0.65 {
            revision += 1
        }
        self.identity = identity; self.position = position; self.isPlaying = isPlaying
        self.rate = rate; wall = now; serial += 1
    }
}

@MainActor @Perceptible final class FilmEmbeddedDanmakuClock {
    var value = FilmEmbeddedDanmakuTime()
    func update(identity: String, position: Double, isPlaying: Bool, rate: Double) {
        value.update(identity: identity, position: position, isPlaying: isPlaying, rate: rate,
                     at: ProcessInfo.processInfo.systemUptime)
    }
}
