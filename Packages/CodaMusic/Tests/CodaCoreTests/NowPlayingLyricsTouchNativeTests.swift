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
