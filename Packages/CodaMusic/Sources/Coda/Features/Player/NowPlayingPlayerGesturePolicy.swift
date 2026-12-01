import Foundation

/// Pure, finite and bounded policy used by the native observer and both test hosts.
/// Recognition never seeks, changes a queue, or starts/stops a playback instance.
enum NowPlayingPlayerGesturePolicy {
    enum Intent: Equatable { case lyrics(Bool), dismiss }
    static let downwardTravel: CGFloat = 110
    static let downwardDominance: CGFloat = 1.8
    static let scrollTopTolerance: CGFloat = 1

    static func contains(_ point: CGPoint, in bounds: CGRect) -> Bool {
        point.x.isFinite && point.y.isFinite && bounds.width.isFinite && bounds.height.isFinite
            && bounds.width > 0 && bounds.height > 0 && bounds.contains(point)
    }

    enum Axis: Equatable { case horizontal, downward }
    static let minimumHorizontalStart: CGFloat = 8

    static func beginAxis(translation: CGSize, velocity: CGSize, expanded: Bool,
                          scrollAtTop: Bool) -> Axis? {
        guard velocity.width.isFinite, velocity.height.isFinite else { return nil }
        if abs(translation.width) >= minimumHorizontalStart,
           NowPlayingPortraitLyricsSwipe.isHorizontal(translation),
           NowPlayingPortraitLyricsSwipe.isHorizontal(velocity),
           (expanded ? translation.width > 0 : translation.width < 0),
           translation.width * velocity.width > 0 { return .horizontal }
        if scrollAtTop && isDownward(translation) && isDownward(velocity) { return .downward }
        return nil
    }

    static func canBegin(translation: CGSize, velocity: CGSize, expanded: Bool,
                         scrollAtTop: Bool) -> Bool {
        beginAxis(translation: translation, velocity: velocity, expanded: expanded,
                  scrollAtTop: scrollAtTop) != nil
    }

    static func isDownward(_ value: CGSize) -> Bool {
        value.width.isFinite && value.height.isFinite && value.height > 0
            && value.height > abs(value.width) * downwardDominance
    }

    static func finish(translation: CGSize, expanded: Bool, scrollAtTop: Bool,
                       contextUnchanged: Bool, beganOn axis: Axis? = nil) -> Intent? {
        guard contextUnchanged else { return nil }
        // A downward scroll cannot turn into a page swipe (or vice versa) on lift.
        if axis != .downward,
           let target = NowPlayingPortraitLyricsSwipe.targetVisibility(translation: translation, expanded: expanded) {
            return .lyrics(target)
        }
        if axis != .horizontal, scrollAtTop, isDownward(translation),
           translation.height >= downwardTravel { return .dismiss }
        return nil
    }
}

/// Reference portrait geometry. Controls have priority; small screens scroll text
/// rather than compressing live hit targets. Values are points, not screenshot pixels.
struct NowPlayingReferenceLyricsLayout {
    let contentWidth: CGFloat
    let playSide: CGFloat
    let transportHeight: CGFloat
    let controlsHeight: CGFloat
    init(width: CGFloat) {
        let safeWidth = width.isFinite ? max(0, width) : 0
        contentWidth = min(440, max(0, safeWidth - 48))
        playSide = min(82, contentWidth * 0.26)
        transportHeight = max(64, playSide)
        controlsHeight = 52 + 12 + transportHeight + 18 + 44
    }
}

/// A rendered lyric must still belong to this exact source resolution and
/// installed audio item. Track IDs alone do not distinguish same-song reloads.
struct NowPlayingLyricSeekIdentity: Hashable {
    let track: AnyHashable
    let playbackItemID: UUID
    let generation: Int
    let lyricsRequestID: UUID
}

enum NowPlayingLyricSeekPolicy {
    static func target(lyricTime: TimeInterval, offset: TimeInterval, duration: TimeInterval,
                       rendered: NowPlayingLyricSeekIdentity?, current: NowPlayingLyricSeekIdentity?,
                       lyricsUnchanged: Bool, lineStillPresent: Bool) -> TimeInterval? {
        guard let rendered, let current, rendered == current,
              lyricsUnchanged, lineStillPresent,
              lyricTime.isFinite, lyricTime >= 0,
              offset.isFinite, duration.isFinite, duration > 0,
              lyricTime <= duration else { return nil }
        let seconds = lyricTime - offset
        guard seconds.isFinite, seconds >= 0, seconds <= duration else { return nil }
        return seconds
    }
}
