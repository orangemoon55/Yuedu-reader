import XCTest

/// Real touches to the production Discover page. The fixture is a local data-URI book source,
/// not a mocked view: category parsing, caching, book links and native navigation all execute.
final class DiscoveryFiveCategoryUITests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("discovery-glass-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    @MainActor
    private func launch(bookCount: Int = 12, alternate: Bool = false,
                        displayLayout: String? = nil) throws -> XCUIApplication {
        let names = ["月票榜單", "榜單", "男頻", "女頻", "出版", "全部新書", "更多分類"]
        let categories: [[String: String]] = try names.enumerated().map { index, name in
            let answer: [String: Any] = ["books": (1...bookCount).map { number in
                ["name": "分類\(index)-作品\(number)", "author": "測試作者", "kind": "小說 · 連載中",
                 "intro": "測試簡介：這一行應在作者下方。", "cover": "", "url": "https://discovery.fixture/\(index)/\(number)"]
            }]
            let data = try JSONSerialization.data(withJSONObject: answer)
            return ["title": name, "url": "data:application/json;base64," + data.base64EncodedString()]
        }
        let filters: [[String: Any]] = [
            ["title": "性別", "type": "select", "chars": ["男頻", "女頻"], "default": "男頻"],
            ["title": "模式", "type": "select", "chars": ["小說", "漫畫"], "default": "小說"],
            ["title": "段評圖標", "type": "select", "chars": ["開啟", "關閉"], "default": "開啟"],
            ["title": "來源", "type": "select",
             "chars": ["MissAV 超長聚合线路名称需完整滚动显示而不覆盖其他分类", "备用线路"],
             "default": "MissAV 超长聚合线路名称需完整滚动显示而不覆盖其他分类"]
        ]
        let categoryData = try JSONSerialization.data(withJSONObject: categories.map { $0 as [String: Any] } + filters)
        let searchRules = ["bookList": "$.books[*]", "name": "$.name", "author": "$.author", "bookUrl": "$.url"]
        func offlineSearch(_ host: String, title: String) throws -> String {
            let body = ["books": [["name": title, "author": "Test author", "url": "\(host)/matched"]]]
            return "data:application/json;base64," + (try JSONSerialization.data(withJSONObject: body)).base64EncodedString()
        }
        let source: [String: Any] = [
            "id": "D413D0C1-0C00-4C00-8000-123456789012", "bookSourceName": "五分類離線測試",
            "bookSourceUrl": "https://discovery.fixture", "enabled": true, "enabledExplore": true,
            "bookSourceType": 0, "loginUrl": "https://discovery.fixture/login",
            "searchUrl": try offlineSearch("https://discovery.fixture", title: "Witness A"), "ruleSearch": searchRules,
            "exploreUrl": String(decoding: categoryData, as: UTF8.self),
            "ruleExplore": ["bookList": "$.books[*]", "name": "$.name", "author": "$.author",
                            "bookUrl": "$.url", "coverUrl": "$.cover", "kind": "$.kind", "intro": "$.intro"]
        ]
        let sources = directory.appendingPathComponent("sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        let alternateCategories = try ["B-Short", "B-Wuxia"].map { title in
            let feed = ["books": [["name": "\(title)-book", "author": "B author", "kind": "小說",
                                   "cover": "", "url": "https://other.fixture/\(title)"]]]
            let data = try JSONSerialization.data(withJSONObject: feed)
            return ["title": title, "url": "data:application/json;base64," + data.base64EncodedString()]
        }
        let alternateData = try JSONSerialization.data(withJSONObject: alternateCategories)
        let other: [String: Any] = [
            "id": "D413D0C1-0C00-4C00-8000-123456789013", "bookSourceName": "另一來源",
            "bookSourceUrl": "https://other.fixture", "enabled": true, "enabledExplore": alternate, "bookSourceType": 0,
            "exploreUrl": String(decoding: alternateData, as: UTF8.self),
            "searchUrl": try offlineSearch("https://other.fixture", title: "Witness B"), "ruleSearch": searchRules,
            "ruleExplore": source["ruleExplore"]!
        ]
        try JSONSerialization.data(withJSONObject: [source, other]).write(to: sources.appendingPathComponent("book_sources.json"))
        let home = directory.appendingPathComponent("home.json")
        try JSONSerialization.data(withJSONObject: ["schemaVersion": 3, "sections": [], "configurations": []]).write(to: home)
        let app = XCUIApplication()
        var arguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-onboarding.completed", "YES", "-yd_source_disclaimer_accepted", "YES",
            "-book-source-store-dir", sources.path, "-reset-explore-home",
            "-explore-home-file", home.path,
            "-explore.mode", "sources", "-yd_discovery_five_categories.v1", "",
            "-yd_root_tab_visible_ids", "(explore,bookshelf,settings,search)", "-yd_root_tab_order_ids", "()"]
        if let displayLayout {
            arguments += ["-explore.sourcePageLayout", displayLayout]
        }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func openSearch(_ app: XCUIApplication) {
        // The iOS 27.3 tree exposes the grouped floating-tab identifier on its
        // container; its actual Button still exposes the localized title.
        let tab = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "rootTab.search", "搜索"
        )).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), app.debugDescription)
        tab.tap()
    }

    @MainActor
    func testBookSourceSearchRemovesGenreBarAndClosesItsLayoutGap() throws {
        let app = try launch(alternate: true)
        openSearch(app)
        let entry = app.textFields["search.keywordField"].firstMatch
        let more = app.buttons["discovery.source.more"].firstMatch
        let change = app.buttons["discovery.category.change"].firstMatch
        let feed = app.scrollViews["discovery.magazine.layout"].firstMatch
        let firstBook = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "分類0-作品1")).firstMatch
        for item in [entry, more, change, feed, firstBook] {
            XCTAssertTrue(item.waitForExistence(timeout: 20), app.debugDescription)
        }
        func assertCompactHeader() {
            XCTAssertFalse(app.scrollViews["discovery.category.bar"].exists,
                           "Remove the genre shortcut view, not just its labels")
            XCTAssertGreaterThanOrEqual(more.frame.width, 44)
            XCTAssertGreaterThanOrEqual(change.frame.height, 44)
            let controlsBottom = max(more.frame.maxY, change.frame.maxY)
            XCTAssertGreaterThanOrEqual(feed.frame.minY, controlsBottom - 1)
            XCTAssertLessThanOrEqual(feed.frame.minY - controlsBottom, 8,
                                     "No reserved genre-height band may remain above the feed")
        }
        assertCompactHeader()
        XCTAssertLessThanOrEqual(entry.frame.maxY, more.frame.minY + 1)
        entry.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        assertCompactHeader()
        feed.swipeUp(velocity: .slow)
        let keyboardGone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.firstMatch)
        wait(for: [keyboardGone], timeout: 10)
        change.tap()
        let other = app.buttons["discovery.source.choose.https://other.fixture"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 10), app.debugDescription)
        other.tap()
        let otherBook = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "B-Short-book")).firstMatch
        XCTAssertTrue(otherBook.waitForExistence(timeout: 20), app.debugDescription)
        assertCompactHeader()
        more.tap()
        let settings = app.buttons["发现页设置"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), app.debugDescription)
        settings.tap()
        let close = app.buttons["discover.settings.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
        close.tap()
        assertCompactHeader()
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "book-source-search-no-genre-bar-natural-flow"
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    func testSearchFeedUsesCompactRankRows() throws {
        let app = try launch()
        openSearch(app)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "分類0-作品1")).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "分類0-作品2")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(second.waitForExistence(timeout: 10), app.debugDescription)
        let stride = second.frame.minY - first.frame.minY
        XCTAssertGreaterThan(stride, 90, "Keep space for the 78pt cover and vertical padding")
        XCTAssertLessThan(stride, 104, "Do not use the old 108pt cover plus row padding")
        XCTAssertTrue(first.label.contains("測試作者"), first.label)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "native-search-compact-rank-rows"
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    func testSearchListDoesNotReturnToFirstBookAfterRepeatedUpwardScrolls() throws {
        let app = try launch(bookCount: 48)
        openSearch(app)
        let list = app.scrollViews["discovery.magazine.layout"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 20), app.debugDescription)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "分類0-作品1")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), app.debugDescription)
        assertSourceControlsMeetFeed(app)
        XCTAssertLessThanOrEqual(first.frame.minY - list.frame.minY, 100,
                                 "Only the feed's own section title and normal padding precede its first book")
        // Exercise real native inertia/layout, without tapping categories or pulling down.
        // Page 2 repeats this fixture's page 1: deduplication must stop pagination normally.
        for _ in 0..<5 { list.swipeUp(velocity: .slow) }
        XCTAssertFalse(first.isHittable, "Upward scrolling must not bring page 1 back to the top")
        let reset = expectation(for: NSPredicate { _, _ in first.isHittable }, evaluatedWith: app)
        reset.isInverted = true
        wait(for: [reset], timeout: 3)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "search-list-after-repeated-scroll-no-reset"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The feed follows real source controls without a hidden category-height slot.
    @MainActor
    private func assertSourceControlsMeetFeed(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let more = app.buttons["discovery.source.more"].firstMatch
        let change = app.buttons["discovery.category.change"].firstMatch
        let feed = app.scrollViews["discovery.magazine.layout"].firstMatch
        for item in [more, change, feed] {
            XCTAssertTrue(item.waitForExistence(timeout: 20), app.debugDescription, file: file, line: line)
        }
        XCTAssertFalse(app.scrollViews["discovery.category.bar"].exists, file: file, line: line)
        let sourceBottom = max(more.frame.maxY, change.frame.maxY)
        XCTAssertGreaterThanOrEqual(feed.frame.minY, sourceBottom - 1, file: file, line: line)
        XCTAssertLessThanOrEqual(feed.frame.minY - sourceBottom, 8,
                                 "No blank category spacer may remain", file: file, line: line)
    }

    @MainActor
    // Legacy selector retained; source controls now meet the feed with no category row.
    func testAggregateFiltersStayBelowCategoriesWithAndWithoutKeyboard() throws {
        let app = try launch()
        openSearch(app)
        assertSourceControlsMeetFeed(app)
        let entry = app.textFields["search.keywordField"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), app.debugDescription)
        entry.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        assertSourceControlsMeetFeed(app)
    }

    @MainActor
    func testTopFieldSubmitsCurrentSourceQueryWithoutSecondEntry() throws {
        let app = try launch(alternate: true)
        openSearch(app)
        let switcher = app.buttons["discovery.category.change"].firstMatch
        XCTAssertTrue(switcher.waitForExistence(timeout: 20), app.debugDescription)
        switcher.tap()
        let source = app.buttons["discovery.source.choose.https://other.fixture"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10), app.debugDescription)
        source.tap()

        let entry = app.textFields["search.keywordField"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), app.debugDescription)
        let ready = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: entry)
        wait(for: [ready], timeout: 10)
        entry.tap()
        entry.typeText("  Witness  ")
        XCTAssertTrue(entry.exists, "Tapping the field must not navigate to a second empty search form")
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let keyboardSearch = app.keyboards.buttons["搜索"].firstMatch
        if keyboardSearch.exists { keyboardSearch.tap() } else { entry.typeText("\n") }

        let result = app.staticTexts["Witness B"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Witness A"].exists, "Do not query the other imported source")
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "Witness")
        let scope = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "已选 1 个来源配置")).firstMatch
        XCTAssertTrue(scope.exists, app.debugDescription)
    }

    @MainActor
    func testSwitchSourceReplacesFeedWithoutRestoringGenreShortcuts() throws {
        let app = try launch(alternate: true)
        openSearch(app)
        let switcher = app.buttons["discovery.category.change"].firstMatch
        XCTAssertTrue(switcher.waitForExistence(timeout: 20), app.debugDescription)
        func pick(_ url: String) {
            switcher.tap()
            let bar = app.navigationBars["来源配置"].firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertFalse(bar.buttons["设置五个分类"].exists)
            let source = app.buttons["discovery.source.choose.\(url)"].firstMatch
            XCTAssertTrue(source.waitForExistence(timeout: 10), app.debugDescription)
            source.tap()
        }
        func expectBook(_ title: String) {
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(book.waitForExistence(timeout: 20), app.debugDescription)
            assertSourceControlsMeetFeed(app)
        }
        expectBook("分類0-作品1")
        pick("https://other.fixture")
        expectBook("B-Short-book")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "分類0-作品1")).firstMatch.exists)
        pick("https://discovery.fixture")
        expectBook("分類0-作品1")
    }

    @MainActor
    func testSourceSettingsAndExploreRemainAvailableWithoutGenreBar() throws {
        let app = try launch()
        XCTAssertTrue(app.buttons["explore.more"].waitForExistence(timeout: 15), app.debugDescription)
        openSearch(app)
        assertSourceControlsMeetFeed(app)
        XCTAssertTrue(app.textFields["search.keywordField"].exists)
        app.buttons["discovery.source.more"].tap()
        XCTAssertTrue(app.buttons["发现页设置"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["登录"].exists, app.debugDescription)
        app.buttons["发现页设置"].tap()
        let close = app.buttons["discover.settings.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
        close.tap()
        assertSourceControlsMeetFeed(app)
        app.buttons["rootTab.explore"].tap()
        XCTAssertTrue(app.buttons["explore.more"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.scrollViews["discovery.category.bar"].exists)
    }

    @MainActor
    func testUnlimitedCategoriesAndSettingsApply() throws {
        let app = try launch()
        openSearch(app)
        assertSourceControlsMeetFeed(app)

        func settings() {
            let more = app.buttons["discovery.source.more"].firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
            more.tap()
            app.buttons["发现页设置"].firstMatch.tap()
            XCTAssertTrue(app.buttons["discover.settings.showAll"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        }
        settings()
        let picked = app.buttons["discover.settings.category.更多分類"].firstMatch
        for _ in 0..<5 where !picked.isHittable { app.swipeUp() }
        XCTAssertTrue(picked.isHittable, app.debugDescription)
        picked.tap()
        app.buttons["discover.settings.close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["更多分類"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["月票榜單"].exists, "Settings must affect the Search catalogue, not only an unused model")
        settings()
        XCTAssertTrue(app.buttons["discover.settings.category.更多分類"].firstMatch.isSelected)
        app.buttons["discover.settings.showAll"].firstMatch.tap()
        app.buttons["discover.settings.close"].firstMatch.tap()
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "月票榜單")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), app.debugDescription)
        assertSourceControlsMeetFeed(app)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "search-unlimited-source-categories-and-effective-custom-settings"
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    func testSourcePickerPinAndReopen() throws {
        let app = try launch(alternate: true)
        openSearch(app)
        func openPicker() {
            let button = app.buttons["discovery.category.change"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 20), app.debugDescription)
            button.tap()
        }
        openPicker()
        let b = app.buttons["discovery.source.choose.https://other.fixture"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), app.debugDescription)
        b.swipeLeft()
        app.buttons["置顶"].firstMatch.tap()
        let a = app.buttons["discovery.source.choose.https://discovery.fixture"].firstMatch
        XCTAssertLessThan(b.frame.minY, a.frame.minY)
        app.buttons["discovery.source.close"].firstMatch.tap()
        openPicker()
        XCTAssertLessThan(b.frame.minY, a.frame.minY)
        XCTAssertEqual(b.value as? String, "已置顶")
        b.swipeLeft()
        app.buttons["取消置顶"].firstMatch.tap()
        XCTAssertLessThan(a.frame.minY, b.frame.minY)
        app.buttons["discovery.source.close"].firstMatch.tap()
    }


    @MainActor
    // Keep this selector for existing regression suites; genre shortcuts are now absent.
    func testCompactHeaderKeepsEqualReferenceButtonsAndSeparateFilterRow() throws {
        let app = try launch()
        openSearch(app)
        assertSourceControlsMeetFeed(app)
        let more = app.buttons["discovery.source.more"].firstMatch
        let change = app.buttons["discovery.category.change"].firstMatch
        // Only the redundant genre row disappears; real source targets stay tappable.
        XCTAssertEqual(more.frame.width, change.frame.width, accuracy: 1)
        XCTAssertEqual(more.frame.height, change.frame.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(more.frame.width, 44)
        XCTAssertGreaterThanOrEqual(change.frame.height, 44)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "native-compact-search-no-genre-row-equal-buttons"
        image.lifetime = .keepAlways
        add(image)
    }
    @MainActor
    func testSearchSourceHonorsSavedListLayout() throws {
        let app = try launch(displayLayout: "list")
        openSearch(app)
        let list = app.descendants(matching: .any).matching(identifier: "discovery.list.layout").firstMatch
        let magazine = app.descendants(matching: .any).matching(identifier: "discovery.magazine.layout").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(magazine.exists)
    }

}
