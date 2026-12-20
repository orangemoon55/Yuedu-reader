import XCTest

/// Real app/sheet integration. Use a simulator with Connect Hardware Keyboard OFF.
/// Chinese nine-key candidate choice still needs the manual run described in CHANNEL-SEARCH-FIX.md.
@MainActor
final class ChannelPanelSearchUITests: XCTestCase {
    func testCompactEditorSurvivesTypingClearScrollRotationAndClose() throws {
        continueAfterFailure = false
        _ = try StoreKitTestSessions.fresh(StoreKitTestSessions.yueduPro())
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-no-official-modules",
            "-yd_source_disclaimer_accepted", "YES", "-debug-force-pro",
            "-yd_root_tab_visible_ids", "(explore, bookshelf, settings, search)",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait; app.terminate() }
        let home = app.buttons["rootTab.explore"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 30), app.debugDescription)
        home.press(forDuration: 1)
        let drama = app.buttons["rootTabMedia.explore.shortDrama"].firstMatch
        XCTAssertTrue(drama.waitForExistence(timeout: 5), app.debugDescription)
        drama.tap()
        let filter = app.buttons["home.filter"].firstMatch
        // A fresh IDJ suite may present its own onboarding. Close it explicitly.
        if !filter.waitForExistence(timeout: 5) || !filter.isHittable {
            let close = app.buttons["sheet.close"].firstMatch
            if close.waitForExistence(timeout: 5) { close.tap() }
        }
        XCTAssertTrue(filter.waitForExistence(timeout: 20), app.debugDescription)
        filter.tap()
        let search = app.textFields["home.channelPanel.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertGreaterThanOrEqual(search.frame.height, 44)
        XCTAssertLessThanOrEqual(search.frame.height, 48)
        search.tap() // Only tap once; no retry/refocus can hide the original regression.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        for character in ["h", "o", "n", "g"] {
            search.typeText(character)
            assertKeyboardStaysVisible(app, seconds: 0.4)
        }
        XCTAssertEqual(search.value as? String, "hong")
        let clear = app.buttons["home.channelPanel.search.clear"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 2))
        clear.tap()
        assertKeyboardStaysVisible(app, seconds: 1)
        search.typeText("红果") // Committed Unicode, NOT a nine-key composition test.
        XCTAssertEqual(search.value as? String, "红果")
        let results = app.scrollViews["home.channelPanel.results"].firstMatch
        results.swipeUp(velocity: .slow)
        assertKeyboardStaysVisible(app, seconds: 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        assertKeyboardStaysVisible(app, seconds: 1)
        XCUIDevice.shared.orientation = .portrait
        assertKeyboardStaysVisible(app, seconds: 1)
        search.typeText("a")
        XCTAssertEqual(search.value as? String, "红果a")
        let done = app.keyboards.buttons.matching(NSPredicate(format: "label IN %@", ["完成", "Done", "done"])).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.buttons["sheet.close"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        filter.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Reopening must not auto-focus")
        XCTAssertEqual(search.value as? String, "搜索频道、片源或分组…")
    }

    private func assertKeyboardStaysVisible(_ app: XCUIApplication, seconds: TimeInterval) {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard flashed away without an explicit dismissal")
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        } while Date() < end
    }
}
