import Foundation

/// Independent of labels and stream URLs, stable when the same chapter is retried.
enum VideoDanmakuIdentity {
    static func key(bookID: UUID, chapterIndex: Int) -> String {
        "reading:\(bookID.uuidString):\(chapterIndex)"
    }
}

/// Reader-local adapter of YingxiaFilmCore/PictureTaps. Core is not a public package product;
/// keep the production constants and action semantics in sync (covered by the fixture).
/// One tap toggles chrome immediately, two central taps undo that toggle then play/pause,
/// outer-third double taps skip 10 s, and same-side taps within 0.7 s continue the streak.
struct VideoPictureTaps: Sendable {
    enum Zone: Equatable, Sendable { case back, middle, forward }
    enum Action: Equatable, Sendable {
        case toggleControls
        case togglePlayback
        case skip(seconds: Double, total: Double, first: Bool)
    }
    static let interval = 0.3
    static let streak = 0.7
    static let seconds = 10.0
    private var last: (time: Double, zone: Zone)?
    private var skipping: (zone: Zone, total: Double)?

    static func zone(x: Double, width: Double, seekable: Bool) -> Zone {
        guard seekable, width > 0, width.isFinite, x.isFinite else { return .middle }
        return x < width / 3 ? .back : x > width * 2 / 3 ? .forward : .middle
    }

    mutating func tap(at time: Double, in zone: Zone) -> Action {
        let previous = last
        last = (time, zone)
        let seconds = zone == .back ? -Self.seconds : Self.seconds
        if let run = skipping, run.zone == zone, let previous, time - previous.time <= Self.streak {
            skipping = (zone, run.total + Self.seconds)
            return .skip(seconds: seconds, total: run.total + Self.seconds, first: false)
        }
        skipping = nil
        guard let previous, previous.zone == zone, time - previous.time <= Self.interval else {
            return .toggleControls
        }
        if zone == .middle {
            last = nil
            return .togglePlayback
        }
        skipping = (zone, Self.seconds)
        return .skip(seconds: seconds, total: Self.seconds, first: true)
    }
}

/// Pure, finite-value-safe calculations shared by UIKit gestures and command-line fixtures.
enum VideoGestureMath {
    enum Axis: Equatable, Sendable { case horizontal, vertical }
    enum PanRegion: Equatable, Sendable { case seek, brightness, volume }

    static func axis(x: Double, y: Double) -> Axis {
        abs(x) > abs(y) ? .horizontal : .vertical
    }

    static func panRegion(startX: Double, x: Double, y: Double, width: Double) -> PanRegion {
        if axis(x: x, y: y) == .horizontal { return .seek }
        return startX < max(width, 1) / 2 ? .brightness : .volume
    }

    static func clampLevel(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    static func level(origin: Double, translation: Double, height: Double) -> Double {
        guard height > 0, height.isFinite, translation.isFinite else { return clampLevel(origin) }
        return clampLevel(clampLevel(origin) - translation / height)
    }

    /// Preserve Notification Center / Control Center / home-indicator edge gestures.
    static func acceptsStart(y: Double, height: Double, inset: Double) -> Bool {
        y.isFinite && height.isFinite && height >= inset * 2 && y >= inset && y <= height - inset
    }

    /// A dead band prevents tiny, accidental pinches from changing the picture's fit.
    static func fill(scale: Double, current: Bool, threshold: Double) -> Bool {
        guard scale.isFinite, scale > 0 else { return current }
        if scale > 1 + threshold { return true }
        if scale < 1 - threshold { return false }
        return current
    }
}
