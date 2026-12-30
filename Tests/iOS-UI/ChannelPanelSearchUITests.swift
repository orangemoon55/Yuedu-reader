import XCTest

/// Real app/sheet integration. Use a simulator with Connect Hardware Keyboard OFF.
/// Chinese nine-key candidate choice still needs the manual run described in CHANNEL-SEARCH-FIX.md.
@MainActor
final class ChannelPanelSearchUITests: XCTestCase {
    private func launchShortDrama() throws -> XCUIApplication {
        continueAfterFailure = false
        _ = try StoreKitTestSessions.fresh(StoreKitTestSessions.yueduPro())
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-no-official-modules",
            "-yd_source_disclaimer_accepted", "YES", "-debug-force-pro",
            "-yd_root_tab_visible_ids", "(explore, bookshelf, settings, search)",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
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
        return app
    }

    func testSingleScreenTapAfterOrdinarySearchAndAcrossSheetReopen() throws {
        let app = try launchShortDrama()
        defer { app.terminate() }
        let keyboard = app.keyboards.firstMatch
        app.buttons["home.search"].firstMatch.tap()
        let ordinary = app.textFields["search.input"].firstMatch
        XCTAssertTrue(ordinary.waitForExistence(timeout: 5))
        // A clean install without providers doesn't auto-focus ordinary search.
        if !keyboard.waitForExistence(timeout: 2) { ordinary.tap() }
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3), "Software keyboard required for this test")
        app.buttons["search.cancel"].firstMatch.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))

        let field = app.textFields["home.channelPanel.search"].firstMatch
        let results = app.scrollViews["home.channelPanel.results"].firstMatch
        for region in ["placeholder", "icon", "trailing"] {
            app.buttons["home.filter"].firstMatch.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertTrue(results.waitForExistence(timeout: 3))
            XCTAssertTrue(field.isHittable)
            let title = app.staticTexts["sheet.title"].firstMatch
            XCTAssertTrue(title.exists)
            XCTAssertLessThanOrEqual(title.frame.maxY, field.frame.minY)
            XCTAssertLessThanOrEqual(field.frame.maxY, results.frame.minY)
            XCTAssertFalse(keyboard.exists)
            XCTAssertEqual(field.frame.height, 46, accuracy: 1)
            XCTAssertEqual(field.frame.width, results.frame.width - 36, accuracy: 2)
            // Raw coordinates, not accessibility activation or typeText's focus
            // assistance. No repeat tap, including if the first keyboard flashes.
            let x: CGFloat = region == "icon" ? 20 : (region == "trailing" ? field.frame.width - 12 : 100)
            field.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                .withOffset(CGVector(dx: x, dy: 0)).tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 3), region)
            assertKeyboardStaysVisible(app, seconds: 1)
            field.typeText("zz999notachannel")
            XCTAssertEqual(field.value as? String, "zz999notachannel")
            if region == "placeholder" {
                let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
                assertKeyboardStaysVisible(app, seconds: 1)
                XCTAssertTrue(field.isHittable)
                results.swipeUp()
                XCTAssertTrue(app.staticTexts["没有匹配的频道或片源"].firstMatch.waitForExistence(timeout: 3))
                assertKeyboardStaysVisible(app, seconds: 0.5)
            }
            app.buttons["sheet.close"].firstMatch.tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 3))
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        }
    }

    func testCompactEditorSurvivesTypingClearScrollRotationAndClose() throws {
        let app = try launchShortDrama()
        defer { XCUIDevice.shared.orientation = .portrait; app.terminate() }
        let filter = app.buttons["home.filter"].firstMatch
        filter.tap()
        let search = app.textFields["home.channelPanel.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertGreaterThanOrEqual(search.frame.height, 44)
        XCTAssertLessThanOrEqual(search.frame.height, 48)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        search.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        assertKeyboardStaysVisible(app, seconds: 1.5)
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
        XCTAssertEqual(search.value as? String, "红果a")
        XCTAssertFalse(clear.exists)
        // Tap once where Clear used to be, without an accessibility activation.
        search.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        assertKeyboardStaysVisible(app, seconds: 1)
        XCTAssertEqual(search.value as? String, "红果a")
        app.buttons["sheet.close"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        filter.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Reopening must not auto-focus")
        XCTAssertEqual(search.value as? String, "搜索频道、片源或分组…")
        // A reopened sheet gets exactly one physical tap too; no stale first-
        // responder flag from the previous presentation may mask a cold-start miss.
        search.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        assertKeyboardStaysVisible(app, seconds: 1.5)
        search.typeText("again")
        XCTAssertEqual(search.value as? String, "again")
        let reopenedClear = app.buttons["home.channelPanel.search.clear"].firstMatch
        XCTAssertTrue(reopenedClear.waitForExistence(timeout: 2))
        reopenedClear.tap()
        assertKeyboardStaysVisible(app, seconds: 0.5)
        XCTAssertEqual(search.value as? String, "搜索频道、片源或分组…")
        search.typeText("retry")
        XCTAssertEqual(search.value as? String, "retry")
        assertKeyboardStaysVisible(app, seconds: 0.5)
        app.buttons["sheet.close"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    }

    private func assertKeyboardStaysVisible(_ app: XCUIApplication, seconds: TimeInterval) {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard flashed away without an explicit dismissal")
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        } while Date() < end
    }
}
