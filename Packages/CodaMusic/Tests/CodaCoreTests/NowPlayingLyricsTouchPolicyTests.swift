import Foundation
import CoreGraphics
import Testing
@testable import CodaCore

@Suite("A: Reference lyric layout and bounded player gestures")
struct NowPlayingLyricsTouchPolicyTests {
    @Test func fullWidthPaddingIsARealRecognitionSurface() {
        let bounds = CGRect(x: 0, y: 0, width: 393, height: 520)
        for x: CGFloat in [1, 12, 24, 196, 369, 381, 392] {
            #expect(NowPlayingPlayerGesturePolicy.contains(CGPoint(x: x, y: 120), in: bounds))
        }
        for point in [CGPoint(x: -1, y: 10), CGPoint(x: 394, y: 10),
                      CGPoint(x: 20, y: 521), CGPoint(x: .nan, y: 1)] {
            #expect(!NowPlayingPlayerGesturePolicy.contains(point, in: bounds))
        }
    }
    @Test func horizontalTogglesAndStaleContextCannotAct() {
        #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: -56, height: 4),
            expanded: false, scrollAtTop: false, contextUnchanged: true) == .lyrics(true))
        #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: 56, height: 4),
            expanded: true, scrollAtTop: false, contextUnchanged: true) == .lyrics(false))
        for expanded in [false, true] {
            for travel in [CGSize(width: 55, height: 0), CGSize(width: 72, height: 40),
                           CGSize(width: 0, height: 109), CGSize(width: 0, height: -180),
                           CGSize(width: CGFloat.infinity, height: 0), CGSize(width: 0, height: CGFloat.nan)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel, expanded: expanded,
                    scrollAtTop: true, contextUnchanged: true) == nil)
            }
            for travel in [CGSize(width: 100, height: 0), CGSize(width: -100, height: 0), CGSize(width: 0, height: 200)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel, expanded: expanded,
                    scrollAtTop: true, contextUnchanged: false) == nil)
            }
        }
    }
    @Test func bothDirectionsBeginAndFinishInBothStates() {
        for expanded in [false, true] {
            for scrollAtTop in [false, true] {
                for sign: CGFloat in [-1, 1] {
                    let start = CGSize(width: sign * 8, height: 1)
                    let velocity = CGSize(width: sign * 300, height: 5)
                    #expect(NowPlayingPlayerGesturePolicy.beginAxis(translation: start, velocity: velocity,
                        expanded: expanded, scrollAtTop: scrollAtTop) == .horizontal)
                    #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: sign * 56, height: 4),
                        expanded: expanded, scrollAtTop: scrollAtTop, contextUnchanged: true,
                        beganOn: .horizontal) == .lyrics(!expanded))
                    #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: sign * 56, height: 4),
                        expanded: expanded, scrollAtTop: scrollAtTop, contextUnchanged: false,
                        beganOn: .horizontal) == nil)
                    #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: start,
                        velocity: CGSize(width: -sign * 300, height: 5), expanded: expanded, scrollAtTop: scrollAtTop))
                    // UIKit may ask shouldBegin before eight points; direction
                    // may lock early, but a short lift must never switch pages.
                    #expect(NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: sign * 2, height: 0),
                        velocity: velocity, expanded: expanded, scrollAtTop: scrollAtTop))
                    #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: sign * 7.999, height: 0),
                        expanded: expanded, scrollAtTop: scrollAtTop, contextUnchanged: true,
                        beganOn: .horizontal) == nil)
                }
            }
        }
    }

    @Test func lockedAxisNeverConvertsScrollIntoToggleOrHorizontalDragIntoDismiss() {
        for expanded in [false, true] {
            for x: CGFloat in [-100, 100] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: x, height: 0),
                    expanded: expanded, scrollAtTop: true, contextUnchanged: true, beganOn: .downward) == nil)
            }
            for travel in [CGSize(width: 0, height: 180), CGSize(width: 0, height: -180),
                           CGSize(width: 72, height: 40), CGSize(width: -72, height: -40),
                           CGSize(width: 55.999, height: 0), CGSize(width: -55.999, height: 0)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel, expanded: expanded,
                    scrollAtTop: true, contextUnchanged: true, beganOn: .horizontal) == nil)
            }
            for invalid in [CGFloat.nan, .infinity, -.infinity] {
                for travel in [CGSize(width: invalid, height: 0), CGSize(width: 100, height: invalid)] {
                    #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: travel,
                        velocity: CGSize(width: 300, height: 0), expanded: expanded, scrollAtTop: true))
                    #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 10, height: 0),
                        velocity: travel, expanded: expanded, scrollAtTop: true))
                    #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel, expanded: expanded,
                        scrollAtTop: true, contextUnchanged: true, beganOn: .horizontal) == nil)
                }
            }
        }
    }

    @Test func everyTimestampedRowUsesItsOwnOffsetAdjustedTime() {
        let identity = NowPlayingLyricSeekIdentity(track: AnyHashable("local:row-fixture"),
            playbackItemID: UUID(), generation: 9, lyricsRequestID: UUID())
        // No active-row or text-content exemption: test every authored row.
        for time in stride(from: 0.0, through: 12.0, by: 3.0) {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: 0, duration: 12,
                rendered: identity, current: identity, lyricsUnchanged: true, lineStillPresent: true) == time)
        }
        for (time, offset, expected) in [(3.0, 3.0, 0.0), (9.0, -3.0, 12.0), (6.0, 0.25, 5.75)] {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: offset, duration: 12,
                rendered: identity, current: identity, lyricsUnchanged: true, lineStillPresent: true) == expected)
        }
        for (time, offset, duration) in [(3.0, 3.001, 12.0), (9.0, -3.001, 12.0),
            (-0.001, -1.0, 12.0), (12.001, 1.0, 12.0), (.nan, 0.0, 12.0),
            (.infinity, 0.0, 12.0), (-.infinity, 0.0, 12.0), (3.0, .nan, 12.0),
            (3.0, .infinity, 12.0), (3.0, -.infinity, 12.0), (3.0, 0.0, .nan),
            (3.0, 0.0, .infinity), (3.0, 0.0, -.infinity), (0.0, 0.0, 0.0)] {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: offset, duration: duration,
                rendered: identity, current: identity, lyricsUnchanged: true, lineStillPresent: true) == nil)
        }
    }

    @Test func staleSourceIdentityAndReplacedLyricsCannotAuthorizeRows() {
        let rendered = NowPlayingLyricSeekIdentity(track: AnyHashable("source-A:song"),
            playbackItemID: UUID(), generation: 4, lyricsRequestID: UUID())
        let stale = [
            NowPlayingLyricSeekIdentity(track: AnyHashable("source-B:song"), playbackItemID: rendered.playbackItemID,
                generation: rendered.generation, lyricsRequestID: rendered.lyricsRequestID),
            NowPlayingLyricSeekIdentity(track: rendered.track, playbackItemID: UUID(),
                generation: rendered.generation, lyricsRequestID: rendered.lyricsRequestID),
            NowPlayingLyricSeekIdentity(track: rendered.track, playbackItemID: rendered.playbackItemID,
                generation: 5, lyricsRequestID: rendered.lyricsRequestID),
            NowPlayingLyricSeekIdentity(track: rendered.track, playbackItemID: rendered.playbackItemID,
                generation: rendered.generation, lyricsRequestID: UUID())]
        for current in stale {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: 3, offset: 0, duration: 12,
                rendered: rendered, current: current, lyricsUnchanged: true, lineStillPresent: true) == nil)
        }
        for (old, current, unchanged, present) in [(nil, rendered, true, true), (rendered, nil, true, true),
            (rendered, rendered, false, true), (rendered, rendered, true, false)] as
            [(NowPlayingLyricSeekIdentity?, NowPlayingLyricSeekIdentity?, Bool, Bool)] {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: 3, offset: 0, duration: 12,
                rendered: old, current: current, lyricsUnchanged: unchanged, lineStillPresent: present) == nil)
        }
    }

    @Test func lyricModeOnlyBlocksThisDownwardGesture() {
        for travel in [CGSize(width: 0, height: 120.001), CGSize(width: 96, height: 121),
                       CGSize(width: -96, height: 121), CGSize(width: 12, height: 240)] {
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel,
                expanded: false, scrollAtTop: true, contextUnchanged: true) == .dismiss)
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel,
                expanded: true, scrollAtTop: true, contextUnchanged: true) == nil)
        }
        for expanded in [false, true] {
            for travel in [CGSize(width: 12, height: 110), CGSize(width: 0, height: 120),
                           CGSize(width: 96, height: 120), CGSize(width: 97, height: 121)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: travel,
                    expanded: expanded, scrollAtTop: true, contextUnchanged: true) == nil)
            }
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: 12, height: 240),
                expanded: expanded, scrollAtTop: false, contextUnchanged: true) == nil)
            #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 0, height: 10),
                velocity: CGSize(width: 0, height: 300), expanded: expanded, scrollAtTop: false))
        }
        #expect(NowPlayingPlayerGesturePolicy.beginAxis(translation: CGSize(width: 0, height: 10),
            velocity: CGSize(width: 0, height: 300), expanded: false, scrollAtTop: true) == .downward)
        #expect(NowPlayingPlayerGesturePolicy.beginAxis(translation: CGSize(width: 0, height: 10),
            velocity: CGSize(width: 0, height: 300), expanded: true, scrollAtTop: true) == nil)
        #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 20, height: 0),
            velocity: CGSize(width: 10, height: 200), expanded: false, scrollAtTop: true))
    }

    @Test func longPressTrimsAndCallsOptionalHostWithoutSeeking() {
        var delivered: [String] = []
        NowPlayingLyricLongPressPolicy.perform(content: "  第一行歌词\n",
            onLyricLongPress: { delivered.append($0) })
        #expect(delivered == ["第一行歌词"])
        for empty in ["", " \n\t", "　"] {
            NowPlayingLyricLongPressPolicy.perform(content: empty,
                onLyricLongPress: { delivered.append($0) })
        }
        #expect(delivered == ["第一行歌词"])
        NowPlayingLyricLongPressPolicy.perform(content: "非空但没有宿主", onLyricLongPress: nil)
        NowPlayingLyricLongPressPolicy.perform(content: "　中间  保留\n换行　",
            onLyricLongPress: { delivered.append($0) })
        #expect(delivered == ["第一行歌词", "中间  保留\n换行"])
    }
    @Test(arguments: [CGFloat(320), 375, 393, 430, 768, .nan, .infinity, -10, 0])
    func referenceFooterRemainsFiniteAndDoesNotConsumeLyricGestures(width: CGFloat) {
        let layout = NowPlayingReferenceLyricsLayout(width: width)
        #expect(layout.contentWidth.isFinite && layout.contentWidth >= 0 && layout.contentWidth <= 440)
        #expect(layout.playSide.isFinite && layout.playSide >= 0 && layout.playSide <= 82)
        #expect(layout.controlsHeight == 52 + 12 + layout.transportHeight + 18 + 44)
        #expect(layout.transportHeight >= 64)
    }
}
