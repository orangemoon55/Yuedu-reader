import Foundation

/// Value-only counterpart of Film PictureSeek and SeekBar. No player or audio ownership.
public enum MediaSeekPolicy {
    public static let pictureSpan = 180.0
    public static let trackHitHeight = 44.0
    public static let handleHitSlop = 30.0
    public static let trackDirectionRatio = 1.2

    public static func valid(_ bounds: ClosedRange<Double>) -> Bool {
        bounds.lowerBound.isFinite && bounds.upperBound.isFinite &&
        (bounds.upperBound - bounds.lowerBound).isFinite && bounds.upperBound > bounds.lowerBound
    }

    public static func clamp(_ value: Double, in bounds: ClosedRange<Double>) -> Double? {
        guard value.isFinite, valid(bounds) else { return nil }
        return min(max(bounds.lowerBound, value), bounds.upperBound)
    }

    /// A picture-width swipe covers at most three minutes, or the whole shorter seekable range.
    public static func pictureTarget(start: Double, moved: Double, width: Double,
                                     bounds: ClosedRange<Double>) -> Double? {
        guard width.isFinite, width > 0, moved.isFinite,
              let origin = clamp(start, in: bounds) else { return nil }
        return clamp(origin + moved / width * min(bounds.upperBound - bounds.lowerBound, pictureSpan), in: bounds)
    }

    public static func trackPosition(x: Double, width: Double, bounds: ClosedRange<Double>) -> Double? {
        guard width.isFinite, width > 0, x.isFinite, valid(bounds) else { return nil }
        return bounds.lowerBound + min(max(0, x / width), 1) * (bounds.upperBound - bounds.lowerBound)
    }

    public static func fineness(distance: Double) -> Double {
        let away = abs(distance)
        return away > 150 ? 0.1 : away > 100 ? 0.25 : away > 50 ? 0.5 : 1
    }
}

/// One preview-only track drag. Reanchor when sensitivity changes so the handle never jumps.
public struct MediaSeekDraft: Sendable {
    public private(set) var position: Double?
    public private(set) var fineness = 1.0
    private var anchorPosition = 0.0
    private var anchorX = 0.0
    public init() {}

    public mutating func change(startX: Double, startY: Double, x: Double, y: Double,
                                width: Double, value: Double, bounds: ClosedRange<Double>) -> Double? {
        guard startX.isFinite, startY.isFinite, x.isFinite, y.isFinite,
              width.isFinite, width > 0, let current = MediaSeekPolicy.clamp(value, in: bounds) else { return nil }
        if position == nil {
            guard abs(x - startX) > abs(y - startY) * MediaSeekPolicy.trackDirectionRatio else { return nil }
            let handle = width * (current - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
            guard let touched = MediaSeekPolicy.trackPosition(x: startX, width: width, bounds: bounds) else { return nil }
            anchorPosition = abs(startX - handle) <= MediaSeekPolicy.handleHitSlop ? current : touched
            anchorX = startX
            position = anchorPosition
        }
        let wanted = MediaSeekPolicy.fineness(distance: y - startY)
        if wanted != fineness {
            fineness = wanted
            anchorPosition = position ?? current
            anchorX = x
            return position
        }
        position = MediaSeekPolicy.clamp(anchorPosition + (x - anchorX) / width *
            (bounds.upperBound - bounds.lowerBound) * fineness, in: bounds)
        return position
    }
}

/// Same outer-third double tap and 0.7-second continuation as the Film picture.
public struct MediaPictureTaps: Sendable {
    public enum Zone: Equatable, Sendable { case back, middle, forward }
    public enum Action: Equatable, Sendable {
        case toggleControls
        case togglePlayback
        case skip(seconds: Double, total: Double, first: Bool)
    }
    public static let interval = 0.3
    public static let streak = 0.7
    public static let seconds = 10.0
    private var last: (time: Double, zone: Zone)?
    private var skipping: (zone: Zone, total: Double)?
    public init() {}
    public static func zone(x: Double, width: Double, seekable: Bool) -> Zone {
        guard seekable, width > 0, width.isFinite, x.isFinite else { return .middle }
        return x < width / 3 ? .back : x > width * 2 / 3 ? .forward : .middle
    }
    public mutating func tap(at time: Double, in zone: Zone) -> Action {
        let previous = last
        last = (time, zone)
        let seconds = zone == .back ? -Self.seconds : Self.seconds
        if let run = skipping, run.zone == zone, let previous, time - previous.time <= Self.streak {
            skipping = (zone, run.total + Self.seconds)
            return .skip(seconds: seconds, total: run.total + Self.seconds, first: false)
        }
        skipping = nil
        guard let previous, previous.zone == zone, time - previous.time <= Self.interval else { return .toggleControls }
        if zone == .middle { last = nil; return .togglePlayback }
        skipping = (zone, Self.seconds)
        return .skip(seconds: seconds, total: Self.seconds, first: true)
    }
}
