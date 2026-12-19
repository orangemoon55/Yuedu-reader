import Foundation

/// Run with VideoGesturePolicy.swift only; no UIKit, player kernel, or test target needed.
@main
struct ReadingPlayerGestureFixture {
    static func main() {
        let edge = 1.0 / 3
        assert(VideoGestureMath.panRegion(startX: 20, x: 30, y: 2, width: 900, edgeFraction: edge) == .seek)
        assert(VideoGestureMath.panRegion(startX: 20, x: 2, y: -30, width: 900, edgeFraction: edge) == .brightness)
        assert(VideoGestureMath.panRegion(startX: 880, x: 2, y: -30, width: 900, edgeFraction: edge) == .volume)
        assert(VideoGestureMath.panRegion(startX: 450, x: 2, y: -30, width: 900, edgeFraction: edge) == .episodes)
        assert(VideoGestureMath.level(origin: 0.5, translation: -200, height: 400) == 1)
        assert(VideoGestureMath.level(origin: 0.5, translation: 300, height: 400) == 0)
        assert(VideoGestureMath.level(origin: 0.5, translation: .nan, height: 400) == 0.5)
        assert(VideoGestureMath.level(origin: .infinity, translation: 0, height: 0) == 0)
        assert(VideoGestureMath.clampLevel(-1) == 0)
        assert(VideoGestureMath.clampLevel(2) == 1)
        assert(VideoGestureMath.fill(scale: 1.3, current: false, threshold: 0.15))
        assert(!VideoGestureMath.fill(scale: 0.7, current: true, threshold: 0.15))
        assert(VideoGestureMath.fill(scale: 1.02, current: true, threshold: 0.15))
        assert(!VideoGestureMath.fill(scale: .nan, current: false, threshold: 0.15))
        assert(!VideoGestureMath.acceptsStart(y: 43, height: 400, inset: 44))
        assert(VideoGestureMath.acceptsStart(y: 44, height: 400, inset: 44))
        assert(!VideoGestureMath.acceptsStart(y: 357, height: 400, inset: 44))
        assert(VideoPictureTaps.zone(x: 1, width: 900, seekable: false) == .middle)
        assert(VideoPictureTaps.zone(x: 300, width: 900, seekable: true) == .middle)
        assert(VideoPictureTaps.zone(x: 600, width: 900, seekable: true) == .middle)
        var taps = VideoPictureTaps()
        assert(taps.tap(at: 1, in: .middle) == .toggleControls)
        assert(taps.tap(at: 1.2, in: .middle) == .togglePlayback)
        assert(taps.tap(at: 1.25, in: .middle) == .toggleControls)
        taps = VideoPictureTaps()
        assert(taps.tap(at: 2, in: .back) == .toggleControls)
        assert(taps.tap(at: 2.2, in: .back) == .skip(seconds: -10, total: 10, first: true))
        assert(taps.tap(at: 2.7, in: .back) == .skip(seconds: -10, total: 20, first: false))
        assert(taps.tap(at: 3.5, in: .back) == .toggleControls)
        assert(taps.tap(at: 3.6, in: .forward) == .toggleControls)
        assert(taps.tap(at: 3.8, in: .forward) == .skip(seconds: 10, total: 10, first: true))
        print("PASS: ReadingPlayerGestureFixture")
    }
}
