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
                    #expect(NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: sign * 7.999, height: 0),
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
    func allocatedFooterNeverCollapsesControls(width: CGFloat) {
        let layout = NowPlayingReferenceLyricsLayout(width: width)
        #expect(layout.contentWidth.isFinite && layout.contentWidth >= 0 && layout.contentWidth <= 440)
        #expect(layout.playSide.isFinite && layout.playSide >= 0 && layout.playSide <= 82)
        #expect(layout.controlsHeight == 52 + 12 + layout.transportHeight + 18 + 44)
        #expect(layout.transportHeight >= 64)
    }
}

#if os(iOS)
import UIKit
import XCTest

@MainActor
final class ReadccLyricsTouchNativeBoundaryTests: XCTestCase {
    private final class Touch: UITouch {
        var hit: UIView?
        override var view: UIView? { hit }
        override func location(in view: UIView?) -> CGPoint { CGPoint(x: 190, y: 120) }
    }
    private final class Pan: UIPanGestureRecognizer {
        var phase: UIGestureRecognizer.State = .possible
        var travel = CGPoint(x: 80, y: 2)
        override var state: UIGestureRecognizer.State {
            get { phase }
            set { phase = newValue }
        }
        override func translation(in view: UIView?) -> CGPoint { travel }
        override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: travel.x * 10, y: travel.y * 10) }
    }

    func testNativeCancelledFailedAndChangedContextNeverDeliverLyrics() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for expanded in [false, true] {
            for x: CGFloat in [-80, 80] {
                for scenario in ["ended", "cancelled", "failed", "source", "page", "restored"] {
                    let surface = NowPlayingPlayerGestureObserver.Surface(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
                    let pan = Pan(); pan.travel = CGPoint(x: x, y: 2); surface.pan = pan
                    surface.expanded = expanded; surface.contextID = AnyHashable("source-A")
                    var delivered: [Bool] = []; var dismissals = 0
                    surface.onLyrics = { delivered.append($0) }; surface.onDismiss = { dismissals += 1 }
                    controller.view.addSubview(surface)
                    let touch = Touch(); touch.hit = controller.view
                    XCTAssertTrue(surface.gestureRecognizer(pan, shouldReceive: touch))
                    XCTAssertTrue(surface.gestureRecognizerShouldBegin(pan))
                    switch scenario {
                    case "cancelled": pan.phase = .cancelled
                    case "failed": pan.phase = .failed
                    case "source": surface.contextID = AnyHashable("source-B"); pan.phase = .ended
                    case "page": surface.expanded.toggle(); pan.phase = .ended
                    case "restored":
                        // updateUIView explicitly invalidates every context transition,
                        // including A -> B -> A before the finger lifts.
                        surface.cancelPendingGesture(); surface.contextID = AnyHashable("source-B")
                        surface.cancelPendingGesture(); surface.contextID = AnyHashable("source-A")
                        pan.phase = .ended
                    default: pan.phase = .ended
                    }
                    let action = NSSelectorFromString("panned:")
                    XCTAssertTrue(surface.responds(to: action))
                    _ = surface.perform(action, with: pan)
                    XCTAssertEqual(delivered, scenario == "ended" ? [!expanded] : [])
                    XCTAssertEqual(dismissals, 0)
                    // Cancellation/failure must clear captured state, not defer it to a later ended event.
                    pan.phase = .ended; _ = surface.perform(action, with: pan)
                    XCTAssertEqual(delivered, scenario == "ended" ? [!expanded] : [])
                    surface.removeFromSuperview()
                }
            }
        }
    }

    private func localWave() throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("readcc-touch-\(UUID().uuidString).wav")
        let rate: UInt32 = 16_000, bytes: UInt32 = rate * 12 * 2
        var data = Data()
        func tag(_ text: String) { data.append(contentsOf: text.utf8) }
        func u16(_ value: UInt16) { data.append(UInt8(value & 255)); data.append(UInt8((value >> 8) & 255)) }
        func u32(_ value: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> shift) & 255)) } }
        tag("RIFF"); u32(36 + bytes); tag("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        tag("data"); u32(bytes); data.append(Data(repeating: 0, count: Int(bytes)))
        try data.write(to: file, options: .atomic)
        return file
    }

    private func load(_ deck: AudioPlaybackDeck, file: URL, id: Int) async -> Bool {
        let deadline = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            deck.clear()
        }
        defer { deadline.cancel() }
        return await deck.load(file, identifier: id, autoplay: false)
    }

    func testRealDeckRejectsOldSourceAndCompletesOffsetBoundarySeeks() async throws {
        let file = try localWave(), deck = AudioPlaybackDeck()
        deck.volume = 0
        defer { deck.onSeekCompleted = nil; deck.clear(); try? FileManager.default.removeItem(at: file) }
        let track = Track(deviceName: "Touch offset fixture", artist: "", album: "", duration: 12,
                          localID: UUID().uuidString.lowercased(), custom: nil)
        let request = UUID()
        func identity(_ generation: Int = 7, _ requestID: UUID? = nil) -> NowPlayingLyricSeekIdentity? {
            PlayerService.lyricSeekIdentity(track: track, engine: deck, generation: generation,
                lyricsRequestID: requestID ?? request, sessionValid: true)
        }
        let firstLoaded = await load(deck, file: file, id: track.id)
        XCTAssertTrue(firstLoaded); XCTAssertTrue(deck.isReady)
        let old = try XCTUnwrap(identity())
        let secondLoaded = await load(deck, file: file, id: track.id)
        XCTAssertTrue(secondLoaded); XCTAssertTrue(deck.isReady)
        let current = try XCTUnwrap(identity())
        XCTAssertNotEqual(old.playbackItemID, current.playbackItemID)
        for stale in [old, try XCTUnwrap(identity(8)), try XCTUnwrap(identity(7, UUID()))] {
            XCTAssertNil(NowPlayingLyricSeekPolicy.target(lyricTime: 6, offset: 0, duration: 12,
                rendered: stale, current: current, lyricsUnchanged: true, lineStillPresent: true))
        }
        // Seek away first; then exact zero and duration must each be a completed native seek.
        for (time, offset, expected) in [(6.0, 0.25, 5.75), (3.0, 3.0, 0.0), (9.0, -3.0, 12.0)] {
            let accepted = try XCTUnwrap(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: offset,
                duration: 12, rendered: current, current: identity(), lyricsUnchanged: true, lineStillPresent: true))
            XCTAssertEqual(accepted, expected)
            var completed = false
            deck.onSeekCompleted = { completed = true }
            deck.seek(to: accepted)
            for _ in 0..<120 {
                if completed { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertTrue(completed, "Actual audio seek completion is mandatory; no synthetic pass.")
            XCTAssertEqual(try XCTUnwrap(deck.currentPlaybackTime), expected, accuracy: 0.35)
            XCTAssertEqual(deck.itemID, current.playbackItemID)
        }
    }
}
#endif
