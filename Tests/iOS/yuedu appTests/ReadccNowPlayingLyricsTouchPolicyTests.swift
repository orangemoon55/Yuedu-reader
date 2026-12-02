import Foundation
import CoreGraphics
import Testing
@testable import CodaCore

/// Readcc-host mirror of the Coda A policy suite (kept uniquely named).
@Suite("Readcc A: reference lyric geometry and bounded gestures")
struct ReadccNowPlayingLyricsTouchPolicyTests {
    @Test func actualSurfaceContainsSidePaddingAndRejectsOutOfBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 393, height: 520)
        for x: CGFloat in [1, 12, 24, 196, 369, 381, 392] {
            #expect(NowPlayingPlayerGesturePolicy.contains(CGPoint(x: x, y: 120), in: bounds))
        }
        for point in [CGPoint(x: -1, y: 10), CGPoint(x: 394, y: 10),
                      CGPoint(x: 20, y: 521), CGPoint(x: CGFloat.nan, y: 1)] {
            #expect(!NowPlayingPlayerGesturePolicy.contains(point, in: bounds))
        }
    }
    @Test func horizontalDirectionAndChangedTrackInstanceGateFinish() {
        #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: -56, height: 4), expanded: false,
            scrollAtTop: false, contextUnchanged: true) == .lyrics(true))
        #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: 56, height: 4), expanded: true,
            scrollAtTop: false, contextUnchanged: true) == .lyrics(false))
        for expanded in [false, true] {
            for translation in [CGSize(width: 55, height: 0), CGSize(width: 72, height: 40),
                                CGSize(width: 0, height: 109), CGSize(width: 0, height: -180),
                                CGSize(width: CGFloat.infinity, height: 0), CGSize(width: 0, height: CGFloat.nan)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: translation, expanded: expanded,
                    scrollAtTop: true, contextUnchanged: true) == nil)
            }
            for translation in [CGSize(width: 100, height: 0), CGSize(width: -100, height: 0),
                                CGSize(width: 0, height: 200)] {
                #expect(NowPlayingPlayerGesturePolicy.finish(translation: translation, expanded: expanded,
                    scrollAtTop: true, contextUnchanged: false) == nil)
            }
        }
    }
    @Test func downwardDismissRequiresDistanceDirectionAndScrollTop() {
        for expanded in [false, true] {
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: 12, height: 110),
                expanded: expanded, scrollAtTop: true, contextUnchanged: true) == .dismiss)
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: 12, height: 240),
                expanded: expanded, scrollAtTop: false, contextUnchanged: true) == nil)
            #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 0, height: 10),
                velocity: CGSize(width: 0, height: 300), expanded: expanded, scrollAtTop: false))
            #expect(NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 0, height: 10),
                velocity: CGSize(width: 0, height: 300), expanded: expanded, scrollAtTop: true))
        }
        #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: 20, height: 0),
            velocity: CGSize(width: 10, height: 200), expanded: false, scrollAtTop: true))
    }
    @Test(arguments: [CGFloat(320), 375, 393, 430, 768, .nan, .infinity, -10, 0])
    func allocatedFooterNeverCollapsesControls(width: CGFloat) {
        let layout = NowPlayingReferenceLyricsLayout(width: width)
        #expect(layout.contentWidth.isFinite && layout.contentWidth >= 0 && layout.contentWidth <= 440)
        #expect(layout.playSide.isFinite && layout.playSide >= 0 && layout.playSide <= 82)
        #expect(layout.controlsHeight == 52 + 12 + layout.transportHeight + 18 + 44)
        #expect(layout.transportHeight >= 64)
    }
}
