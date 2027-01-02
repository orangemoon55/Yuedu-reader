import SwiftUI
import UIKit
import XCTest
@testable import ReadccMediaChrome

final class MediaFloatingTabBarTests: XCTestCase {
    @MainActor
    func testTabModelsPreserveAccessibilityAndDetachment() {
        let menu = AnyView(EmptyView())
        let items = [
            MediaFloatingTabBarItem(id: "home", title: "首页", symbol: "house.fill", contextMenu: menu,
                                    accessibilityIdentifier: "local.dock.home"),
            MediaFloatingTabBarItem(id: "search", title: "搜索", symbol: "magnifyingglass", detached: true,
                                    accessibilityIdentifier: "local.search")
        ]
        XCTAssertEqual(items[0].accessibilityIdentifier, "local.dock.home")
        XCTAssertFalse(items[0].detached)
        XCTAssertEqual(items[1].accessibilityIdentifier, "local.search")
        XCTAssertTrue(items[1].detached)
        XCTAssertNotNil(items[0].contextMenu)
        XCTAssertNil(items[1].contextMenu)
    }

    func testRealMetricsMatchReadingBaselineAndWrapWithoutScrolling() {
        let row = FloatingMediaMetrics.visibleHeight(lineHeight: 15, hidesLabels: true, accessibilityText: false)
        XCTAssertEqual(row, 55)
        let normal = FloatingMediaMetrics(availableWidth: 390, mainCount: 3, hasDetached: true, rowHeight: row)
        XCTAssertEqual(normal.itemWidth, 82)
        XCTAssertEqual(normal.capsuleWidth, 250)
        XCTAssertEqual(normal.detachedHitWidth, 55)
        XCTAssertEqual(normal.contentWidth, 313)
        XCTAssertEqual(normal.totalHeight, 55)
        let narrow = FloatingMediaMetrics(availableWidth: 240, mainCount: 3, hasDetached: true, rowHeight: row)
        XCTAssertEqual(narrow.columns, 2)
        XCTAssertEqual(narrow.rows, 2)
        XCTAssertEqual(narrow.totalHeight, 114)
        XCTAssertLessThanOrEqual(narrow.contentWidth, 240)
        let accessible = FloatingMediaMetrics.visibleHeight(lineHeight: 36, hidesLabels: false, accessibilityText: true)
        XCTAssertEqual(accessible, 112)
    }

    func testReference15ProAtNativeScale() {
        let h = FloatingMediaMetrics.visibleHeight(lineHeight: 34.0 / 3,
            hidesLabels: false, accessibilityText: false)
        let m = FloatingMediaMetrics(availableWidth: 393, mainCount: 4, hasDetached: true, rowHeight: h)
        let x = (393 - m.contentWidth) / 2
        let y = 852 - 34 + FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 34) - m.totalHeight
        XCTAssertEqual(CGRect(x: x*3, y: y*3, width: m.capsuleWidth*3, height: h*3),
                       CGRect(x: 63, y: 2328, width: 864, height: 165))
        XCTAssertEqual((x + m.capsuleWidth + m.gap) * 3, 951)
        XCTAssertEqual(m.detachedHitWidth * 3, 165)
        XCTAssertEqual((m.itemWidth - 4) * 3, 201)
        XCTAssertEqual((h - 8) * 3, 141)
        XCTAssertEqual((x + 4 + m.itemWidth) * 3, 288)
        XCTAssertEqual(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 20), 0)
        XCTAssertEqual(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 34), 13)
        XCTAssertEqual(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: .infinity), 0)
    }

    @MainActor
    func testNativeHostingUsesMetricsForNarrowAndAccessibleBars() {
        let items = ["home", "favorites", "settings"].map {
            MediaFloatingTabBarItem(id: $0, title: $0, symbol: "house")
        } + [MediaFloatingTabBarItem(id: "search", title: "search", symbol: "magnifyingglass", detached: true)]
        for width in [CGFloat(240), 390, 744] {
            let host = UIHostingController(rootView: MediaFloatingTabBar(items: items, selection: .constant("home")))
            let actual = host.sizeThatFits(in: CGSize(width: width, height: 1000))
            let metrics = FloatingMediaMetrics(availableWidth: width, mainCount: 3, hasDetached: true, rowHeight: 55)
            XCTAssertEqual(actual.width, width, accuracy: 0.5)
            XCTAssertEqual(actual.height, metrics.totalHeight, accuracy: 0.5)
        }
        let accessible = UIHostingController(rootView: MediaFloatingTabBar(items: items, selection: .constant("home"), hidesLabels: false)
            .environment(\.dynamicTypeSize, .accessibility3))
        XCTAssertGreaterThan(accessible.sizeThatFits(in: CGSize(width: 390, height: 1000)).height, 55)
    }

    @MainActor
    func testClearanceMatchesReadingBarTouchRow() {
        XCTAssertEqual(MediaFloatingTabBar.clearance, 59)
    }
}
