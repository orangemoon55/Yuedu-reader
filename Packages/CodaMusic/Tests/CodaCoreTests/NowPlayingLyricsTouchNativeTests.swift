#if os(iOS)
import UIKit
import XCTest
@testable import CodaCore

/// Native UIKit containment/lifecycle tests, not an emulation of UIKit in Python.
/// No provider/account/audio singleton is created by this test harness.
@MainActor
final class NowPlayingLyricsTouchNativeTests: XCTestCase {
    func testNativeUpperSurfaceIncludesPaddingButRejectsButtonsAndFooter() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let surface = NowPlayingPlayerGestureObserver.Surface(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
        surface.isUserInteractionEnabled = false
        root.view.addSubview(surface)
        let button = UIButton(frame: CGRect(x: 100, y: 120, width: 44, height: 44))
        root.view.addSubview(button)
        XCTAssertTrue(window.gestureRecognizers?.contains(surface.pan) == true)
        for x: CGFloat in [1, 12, 381, 392] {
            XCTAssertTrue(surface.acceptsStart(at: CGPoint(x: x, y: 80), hitView: root.view))
        }
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 120, y: 140), hitView: button))
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 120, y: 700), hitView: root.view))
        XCTAssertFalse(surface.pan.cancelsTouchesInView)
        XCTAssertFalse(surface.pan.delaysTouchesBegan)
        XCTAssertEqual(surface.pan.maximumNumberOfTouches, 1)
        surface.removeFromSuperview()
        XCTAssertFalse(window.gestureRecognizers?.contains(surface.pan) == true)
    }

    func testNativeEarlyDirectionDoesNotRequireEightPointsOrLoseFinishGuard() {
        for expanded in [false, true] {
            for sign: CGFloat in [-1, 1] {
                let velocity = CGSize(width: sign * 200, height: 1)
                for travel: CGFloat in [0, 0.25, 2, 7.999] {
                    XCTAssertEqual(NowPlayingPlayerGesturePolicy.beginAxis(
                        translation: CGSize(width: sign * travel, height: 0), velocity: velocity,
                        expanded: expanded, scrollAtTop: false), .horizontal)
                    XCTAssertNil(NowPlayingPlayerGesturePolicy.finish(
                        translation: CGSize(width: sign * travel, height: 0), expanded: expanded,
                        scrollAtTop: false, contextUnchanged: true, beganOn: .horizontal))
                }
            }
        }
        XCTAssertNil(NowPlayingPlayerGesturePolicy.beginAxis(translation: .zero, velocity: .zero,
            expanded: false, scrollAtTop: true))
    }

    private final class DownTouch: UITouch {
        var hit: UIView?
        override var view: UIView? { hit }
        override func location(in view: UIView?) -> CGPoint { CGPoint(x: 190, y: 120) }
    }
    private final class DownPan: UIPanGestureRecognizer {
        var phase: UIGestureRecognizer.State = .possible
        var travel = CGPoint(x: 0, y: 10)
        override var state: UIGestureRecognizer.State {
            get { phase }
            set { phase = newValue }
        }
        override func translation(in view: UIView?) -> CGPoint { travel }
        override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: 0, y: 300) }
    }

    func testNativeLyricModeRejectsDownwardButCoverCanDismiss() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let root = UIViewController(); window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for expanded in [false, true] {
            let surface = NowPlayingPlayerGestureObserver.Surface(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
            let pan = DownPan(); surface.pan = pan
            surface.expanded = expanded; surface.contextID = AnyHashable("same-audio-item")
            var dismissals = 0
            surface.onDismiss = { dismissals += 1 }
            root.view.addSubview(surface)
            let touch = DownTouch(); touch.hit = root.view
            XCTAssertTrue(surface.gestureRecognizer(pan, shouldReceive: touch))
            XCTAssertEqual(surface.gestureRecognizerShouldBegin(pan), !expanded)
            pan.travel = CGPoint(x: 0, y: 240); pan.phase = .ended
            surface.perform(NSSelectorFromString("panned:"), with: pan)
            XCTAssertEqual(dismissals, expanded ? 0 : 1)
            // This injected pan tests dispatch only; production recognizer flags
            // are asserted on the real lazy pan in the containment test above.
            surface.removeFromSuperview()
        }
    }

    func testSwiftUILinkMarkerExcludesItsActualBoundsOnly() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let root = UIViewController(); window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let surface = NowPlayingPlayerGestureObserver.Surface(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
        root.view.addSubview(surface)
        let marker = NowPlayingPlayerGestureExclusion.Marker(frame: CGRect(x: 70, y: 300, width: 250, height: 80))
        root.view.addSubview(marker)
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 100, y: 320), hitView: root.view))
        XCTAssertTrue(surface.acceptsStart(at: CGPoint(x: 20, y: 320), hitView: root.view))
        marker.isHidden = true
        XCTAssertTrue(surface.acceptsStart(at: CGPoint(x: 100, y: 320), hitView: root.view))
        surface.detach()
        XCTAssertFalse(window.gestureRecognizers?.contains(surface.pan) == true)
    }
}
#endif
