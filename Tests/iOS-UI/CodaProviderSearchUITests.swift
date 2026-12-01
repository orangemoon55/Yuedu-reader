import XCTest
import UIKit

/// DEBUG-only, explicitly local layout fixtures. These tests never assert a
/// successful live provider request, login, playable URL or network result.
final class CodaProviderSearchUITests: XCTestCase {
    private let platforms = [
        (id: "netease", title: "网易云音乐"),
        (id: "qq", title: "QQ 音乐"),
        (id: "kugou", title: "酷狗音乐"),
        (id: "qishui", title: "汽水音乐")
    ]

    @MainActor
    func testFixedNativeHeaderWithHiddenAggregateControls() throws {
        let app = try launchMusicSearch()
        defer { app.terminate() }
        let field = app.textFields["codaSearch.keyword"].firstMatch
        let header = element("codaSearch.header", in: app)
        let results = element("codaSearch.resultsScroll", in: app)
        XCTAssertTrue(header.exists)
        XCTAssertTrue(app.navigationBars["搜索"].exists)
        XCTAssertFalse(app.buttons["codaSearch.settings"].exists,
                       "Embedded search has no settings-gear entry")
        XCTAssertFalse(app.buttons["codaSearch.book"].exists,
                       "Embedded search has no book entry")
        XCTAssertTrue(element("codaSearch.category", in: app).exists)
        XCTAssertFalse(app.buttons["codaSearch.scopeMenu"].exists)
        XCTAssertFalse(element("codaSearch.scopeExplanation", in: app).exists)
        XCTAssertFalse(app.staticTexts["全源聚合"].exists)
        let category = element("codaSearch.category", in: app)
        for title in ["单曲", "歌手", "歌单"] {
            XCTAssertTrue(category.buttons[title].exists)
            XCTAssertTrue(category.buttons[title].isEnabled)
        }
        XCTAssertEqual(category.buttons.count, 3)
        XCTAssertFalse(category.buttons["专辑"].exists)
        XCTAssertFalse(results.descendants(matching: .any)["codaSearch.keyword"].exists,
                       "Keyword field must be outside the scrolling result body")

        field.tap()
        field.typeText("Coda local UI fixture\n")
        XCTAssertTrue(element("codaSearch.localFixture", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("codaSearch.localFixture", in: app).label.contains("非网络结果"))
        let before = field.frame
        results.swipeUp()
        results.swipeUp()
        XCTAssertTrue(field.isHittable, app.debugDescription)
        XCTAssertEqual(field.frame.minY, before.minY, accuracy: 2,
                       "Search field scrolled with results")
        XCTAssertEqual(field.frame.height, before.height, accuracy: 2)
        XCTAssertTrue(header.isHittable)
        XCTAssertFalse(app.buttons["codaSearch.settings"].exists)
        if UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertTrue(app.buttons["mediaHub.close"].isHittable)
        }
        XCTAssertFalse(app.buttons["rootTab.explore"].isHittable,
                       "Reading chrome must not overlap Coda")
        XCTAssertFalse(app.buttons["codaHost.legacySources"].exists)
    }

    @MainActor
    func testAggregateKeepsAllFourLabeledNativeSongPanels() throws {
        let app = try launchMusicSearch()
        defer { app.terminate() }
        let field = app.textFields["codaSearch.keyword"].firstMatch
        field.tap()
        field.typeText("Coda local UI fixture\n")
        XCTAssertTrue(element("codaSearch.localFixture", in: app).waitForExistence(timeout: 10))
        let results = element("codaSearch.resultsScroll", in: app)
        for platform in platforms {
            let label = app.staticTexts["codaSearch.providerLabel.\(platform.id)"].firstMatch
            for _ in 0..<12 where !label.isHittable { results.swipeUp() }
            XCTAssertTrue(label.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(label.label, platform.title)
            let panel = element("codaSearch.results.\(platform.id)", in: app)
            XCTAssertTrue(panel.exists, app.debugDescription)
            XCTAssertFalse(app.buttons["codaSearch.switchProvider.\(platform.id)"].exists,
                           "Search must not expose a separate manual platform switch")
            XCTAssertFalse(panel.isHittable, "Local fixture rows must never be playable")
            let badges = panel.staticTexts.matching(identifier: "codaSearch.trackSourceBadge")
            XCTAssertGreaterThan(badges.count, 0,
                                 "Every row must expose its source badge")
            for index in 0..<badges.count {
                XCTAssertEqual(badges.element(boundBy: index).label, platform.title)
            }
            XCTAssertFalse(element("codaSearch.failure", in: app).exists)
            XCTAssertFalse(app.buttons["codaSearch.loadMore"].exists,
                           "Local layout fixtures must not claim real pagination")
        }
    }

    @MainActor
    func testThreeCategoriesRemainSelectableWithoutAggregateMenu() throws {
        let app = try launchMusicSearch()
        defer { app.terminate() }
        let field = app.textFields["codaSearch.keyword"].firstMatch
        field.tap()
        field.typeText("Coda local UI fixture\n")
        XCTAssertTrue(element("codaSearch.localFixture", in: app).waitForExistence(timeout: 10))
        let category = element("codaSearch.category", in: app)
        XCTAssertEqual(category.buttons.count, 3)
        for title in ["歌手", "歌单"] {
            let option = category.buttons[title]
            XCTAssertTrue(option.exists)
            XCTAssertTrue(option.isEnabled)
            option.tap()
            XCTAssertTrue(option.isSelected)
            // This explicit local fixture does not invoke entity network endpoints.
            XCTAssertTrue(element("codaSearch.empty", in: app).waitForExistence(timeout: 10))
            XCTAssertFalse(element("codaSearch.failure", in: app).exists)
            XCTAssertFalse(element("codaSearch.scopeMenu", in: app).exists)
        }
        category.buttons["单曲"].tap()
        XCTAssertTrue(element("codaSearch.localFixture", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(category.buttons["专辑"].exists)
    }

    @MainActor
    func testMyKeepsSettingsGearWithoutBookEntry() throws {
        let app = try launchMusicSearch()
        defer { app.terminate() }
        let my = UIDevice.current.userInterfaceIdiom == .pad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(my.waitForExistence(timeout: 10), app.debugDescription)
        my.tap()
        XCTAssertTrue(app.navigationBars["我的"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["codaLibrary.settings"].waitForExistence(timeout: 10),
                      "My keeps its settings gear")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "书")).count, 0,
                       "My must not expose the removed book entry")
        let localImport = app.buttons["coda.localAudio.import"].firstMatch
        for _ in 0..<6 where !localImport.exists { app.swipeUp() }
        XCTAssertTrue(localImport.exists, "My exposes native local audio import")
        app.buttons["codaLibrary.settings"].tap()
        let sourceImport = app.buttons["coda.customSource.import"].firstMatch
        for _ in 0..<6 where !sourceImport.exists { app.swipeUp() }
        XCTAssertTrue(sourceImport.waitForExistence(timeout: 5), "Settings exposes native LX script import")
    }

    @MainActor
    private func launchMusicSearch() throws -> XCUIApplication {
        continueAfterFailure = false
        _ = try StoreKitTestSessions.fresh(StoreKitTestSessions.yueduPro())
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-no-official-modules",
            "-yd_source_disclaimer_accepted", "YES", "-debug-force-pro",
            "-disclaimer.acceptedVersion", "3",
            "-yd_root_tab_visible_ids", "(explore, bookshelf, settings, search)",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-music.provider", "netease", "-coda-provider-search-ui-fixture"]
        app.launch()
        let reading = element("rootTab.explore", in: app)
        XCTAssertTrue(reading.waitForExistence(timeout: 30), app.debugDescription)
        reading.tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            let menu = app.buttons["rootTabMediaMenu.explore"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription)
            menu.tap()
        } else {
            reading.press(forDuration: 1)
        }
        let music = app.buttons["rootTabMedia.explore.music"].firstMatch
        XCTAssertTrue(music.waitForExistence(timeout: 5), app.debugDescription)
        music.tap()
        if UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertTrue(app.buttons["mediaHub.close"].firstMatch.waitForExistence(timeout: 20))
        }
        // On iPad the MainWindow sidebar owns navigation; its native 探索 row
        // selects the detail destination without a phone-only close toolbar item.
        let explore = app.buttons.matching(NSPredicate(format: "label == %@", "探索")).firstMatch
        XCTAssertTrue(explore.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(explore.isHittable)
        explore.tap()
        XCTAssertTrue(app.textFields["codaSearch.keyword"].firstMatch.waitForExistence(timeout: 10),
                      app.debugDescription)
        return app
    }

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

}
