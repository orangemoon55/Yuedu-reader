import XCTest
import SwiftUI
@testable import CodaCore

/// Readcc host-target mirror of the CodaMusic package-native tab-entry contract.
final class ReadccCodaMusicTabEntryNativeTests: XCTestCase {
    func testAllocatedCellsCoverPaddingAndPartitionWithoutOverlap() {
        let count = 3
        let cellWidth: CGFloat = 100
        let contentHeight: CGFloat = 52
        let inset: CGFloat = 4
        let cells = (0..<count).map {
            GlassTabBarHitCellLayout(cellWidth: cellWidth, contentHeight: contentHeight,
                                     index: $0, count: count, inset: inset).frame
        }
        XCTAssertEqual(cells[0].minX, -inset)
        XCTAssertEqual(cells[0].maxX, cellWidth)
        XCTAssertEqual(cells[1].minX, cellWidth)
        XCTAssertEqual(cells[1].maxX, 2 * cellWidth)
        XCTAssertEqual(cells[2].minX, 2 * cellWidth)
        XCTAssertEqual(cells[2].maxX, 3 * cellWidth + inset)
        for cell in cells {
            XCTAssertEqual(cell.minY, -inset)
            XCTAssertEqual(cell.maxY, contentHeight + inset)
        }
    }

    func testNarrowBarCellsRemainOrderedAndCoverEachAllocatedColumn() {
        let width: CGFloat = 57
        let cells = (0..<3).map {
            GlassTabBarHitCellLayout(cellWidth: width, contentHeight: 52,
                                     index: $0, count: 3, inset: 4).frame
        }
        XCTAssertEqual(cells[0].maxX, width)
        XCTAssertEqual(cells[1].minX, width)
        XCTAssertEqual(cells[1].maxX, width * 2)
        XCTAssertEqual(cells[2].minX, width * 2)
        XCTAssertEqual(cells[2].maxX, width * 3 + 4)
        XCTAssertTrue(cells.allSatisfy { $0.width >= width && $0.height == 60 })
    }

    func testEmbeddedEntrypointsKeepReadingContextMenuAndNativeMySettings() {
        XCTAssertFalse(CodaEmbeddedUIPolicy.showsReadingToolbarShortcut(embedded: true))
        XCTAssertTrue(CodaEmbeddedUIPolicy.showsReadingToolbarShortcut(embedded: false))
        XCTAssertFalse(CodaEmbeddedUIPolicy.showsSearchSettingsShortcut(embedded: true))
        XCTAssertTrue(CodaEmbeddedUIPolicy.showsSearchSettingsShortcut(embedded: false))
        XCTAssertTrue(CodaEmbeddedUIPolicy.showsReadingContextMenu(
            embedded: true, recommendation: true, hasAction: true))
        XCTAssertFalse(CodaEmbeddedUIPolicy.showsReadingContextMenu(
            embedded: true, recommendation: false, hasAction: true))
        XCTAssertFalse(CodaEmbeddedUIPolicy.showsReadingContextMenu(
            embedded: true, recommendation: true, hasAction: false))
    }
}
