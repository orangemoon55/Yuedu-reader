import XCTest
import UIKit
import CoreGraphics

/// Readcc-host mirror of the Coda portrait-lyrics swipe UI regressions.
@MainActor
final class CodaNowPlayingLyricsTouchUITests: XCTestCase {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func playerSurface(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["portraitNowPlaying"].firstMatch
    }

    private func lyricsSurface(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews["portraitFullLyrics"].firstMatch
    }

    private func playPauseButton(_ app: XCUIApplication) -> XCUIElement {
        // Both idioms use the same persistent reference transport subtree.
        playerSurface(app).descendants(matching: .any)["posterTransportControls"]
            .buttons["iPadPlayPauseButton"].firstMatch
    }

    private func lyricsQueueButton(_ app: XCUIApplication) -> XCUIElement {
        playerSurface(app).buttons["portraitPlaybackQueueButton"].firstMatch
    }

    // Gesture starts at the documented blank upper region (about x=215,y=110
    // in 430x932 reference coordinates), clear of artist/badges and scrubber.
    private func upperSwipe(_ app: XCUIApplication, dx: CGFloat, dy: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.118))
        start.press(forDuration: 0.05,
                    thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    private func showLyrics(_ app: XCUIApplication) {
        XCTAssertTrue(playerSurface(app).descendants(matching: .any)["changyishouCoverPage"]
            .waitForExistence(timeout: 5), app.debugDescription)
        upperSwipe(app, dx: -108, dy: 2)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 8), app.debugDescription)
    }

    private func showCover(_ app: XCUIApplication) {
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5), app.debugDescription)
        upperSwipe(app, dx: 108, dy: 2)
        XCTAssertTrue(playerSurface(app).descendants(matching: .any)["changyishouCoverPage"]
            .waitForExistence(timeout: 8), app.debugDescription)
    }

    private func dismissPlayerFromCover(_ app: XCUIApplication) {
        if lyricsSurface(app).exists { showCover(app) }
        // Match the active policy: >120pt downward travel and 1.25x horizontal dominance.
        upperSwipe(app, dx: 0, dy: 150)
        XCTAssertTrue(waitUntilAbsent(playerSurface(app)),
                      "A real downward swipe from the upper blank area dismisses the player.")
    }

    private func launchPlayer(_ app: XCUIApplication) throws -> XCUIElement {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        // Keep localization only; the AppStorage preference is read and normalized
        // through the real iPad control below, never overridden by launch arguments.
        _ = try StoreKitTestSessions.fresh(StoreKitTestSessions.yueduPro())
        app.launchArguments = ["-onboarding.completed", "YES", "-no-official-modules",
            "-yd_source_disclaimer_accepted", "YES", "-debug-force-pro",
            "-disclaimer.acceptedVersion", "3",
            "-yd_root_tab_visible_ids", "(explore, bookshelf, settings, search)",
            "-coda-now-playing-ui-fixture",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let origin = app.buttons["rootTab.explore"].firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 30), app.debugDescription)
        // A home marker alone does not prove that the host entered Coda.
        // Follow the same real media-menu route as CodaBottomBarUITests.
        XCTAssertTrue(origin.isHittable, app.debugDescription)
        origin.tap()
        let menu = app.buttons["rootTabMediaMenu.explore"].firstMatch
        if isPad && menu.waitForExistence(timeout: 5) && menu.isHittable { menu.tap() }
        else { origin.press(forDuration: 1) }
        let music = app.buttons["rootTabMedia.explore.music"].firstMatch
        XCTAssertTrue(music.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(music.isHittable, app.debugDescription)
        music.tap()
        let home = app.buttons["codaTab.home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(home.isHittable, app.debugDescription)
        home.tap()
        XCTAssertFalse(origin.isHittable, "The host reading chrome must yield to Coda.")
        let openerID = isPad ? "iPadOpenNowPlaying" : "iPhoneOpenNowPlaying"
        var open = app.buttons[openerID].firstMatch
        if isPad && !open.waitForExistence(timeout: 5) {
            // MainWindow.compactBottomChrome uses IOSMiniPlayerBar on narrow iPad too.
            open = app.buttons["iPhoneOpenNowPlaying"].firstMatch
        }
        XCTAssertTrue(open.waitForExistence(timeout: 20), app.debugDescription)
        let seededTrack = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "exists == true AND hittable == true AND label CONTAINS %@",
            "CodaOfflineLyricsFixture"), object: open)
        XCTAssertEqual(XCTWaiter.wait(for: [seededTrack], timeout: 20), .completed,
                       "Wait for the real DEBUG WAV import/queue, not an empty or stale player.\n\(app.debugDescription)")
        XCTAssertFalse(open.label.localizedCaseInsensitiveContains("未在播放"),
                       "A real restored Coda track is required; this is not a green skip.")
        XCTAssertTrue(open.isHittable)
        open.tap()
        XCTAssertTrue(playerSurface(app).waitForExistence(timeout: 15), app.debugDescription)
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        let nativeReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = self.nativePlayback(native),
                  let item = state["item"] as? String,
                  let duration = state["duration"] as? Double else { return false }
            return !item.isEmpty && duration > 0
                && state["ready"] as? Bool == true
                && state["pending"] as? Bool == false
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [nativeReady], timeout: 20), .completed,
                       "The imported seed must reach the real native deck.\n\(app.debugDescription)")
        XCTAssertGreaterThan(app.frame.height, app.frame.width, "This suite exercises portrait layouts.")
        let poster = playerSurface(app).descendants(matching: .any)["changyishouCoverPage"].firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(playerSurface(app).descendants(matching: .any)["portraitArtwork"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["changyishouExpandedPlayer"].exists)
        // Pause with the real shared transport so assertions are not affected by
        // the iPad idle auto-hide; there is no page-tab preference to normalize.
        let transport = playPauseButton(app)
        XCTAssertTrue(transport.waitForExistence(timeout: 8), app.debugDescription)
        let ready = NSPredicate(format: "label == %@ OR label == %@", "播放", "暂停")
        let becameReady = XCTNSPredicateExpectation(predicate: ready, object: transport)
        XCTAssertEqual(XCTWaiter.wait(for: [becameReady], timeout: 15), .completed)
        if transport.label == "暂停" { transport.tap() }
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"),
                                               object: transport)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 5), .completed)
        return poster
    }

    func testPortraitLyricsSwipeRoundTripAndLiveControls() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        let lyrics = lyricsSurface(app)
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(playPauseButton(app).isHittable)
        XCTAssertTrue(lyricsQueueButton(app).isHittable)
        XCTAssertTrue(playerSurface(app).buttons["posterDownloadMenu"].isHittable)
        XCTAssertTrue(playerSurface(app).buttons["immersiveFavoriteButton"].isHittable)
        XCTAssertTrue(playerSurface(app).buttons["immersiveMoreMenu"].isHittable)
        add(XCTAttachment(screenshot: app.screenshot()))
        showCover(app)
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Return action restores artwork.")
        // iPad exposes downloads on artwork, not on its lyric-footer layout.
        XCTAssertTrue(playerSurface(app).buttons["posterDownloadMenu"].isHittable)
    }

    func testPhysicalReferencePagesCaptureRenderedGeometry() throws {
        let app = XCUIApplication()
        let coverPage = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        let artwork = playerSurface(app).descendants(matching: .any)["portraitArtwork"].firstMatch
        XCTAssertTrue(artwork.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(artwork.isHittable)
        let coverFrame = coverPage.frame
        let artworkFrame = artwork.frame // Capture before the artwork subtree disappears.
        let coverNative = try XCTUnwrap(nativePlayback(app.staticTexts["codaUITest.nativePlayback"].firstMatch))
        let coverControls = try sharedPhoneControlFrames(app)
        XCTAssertGreaterThan(coverFrame.width, 0)
        XCTAssertGreaterThan(artworkFrame.width, 0)
        let coverShot = XCTAttachment(screenshot: app.screenshot())
        coverShot.name = "Readcc-reference-cover-physical"
        coverShot.lifetime = .keepAlways
        add(coverShot)

        artwork.tap() // Exercise the real cover artwork action, not an obsolete toggle.
        let lyrics = lyricsSurface(app)
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(waitUntilAbsent(coverPage), "Artwork tap must replace the cover with full lyrics.")
        XCTAssertTrue(lyrics.isHittable, app.debugDescription)
        let footer = playerSurface(app).descendants(matching: .any)["portraitSharedPlaybackControls"].firstMatch
        let transport = footer.descendants(matching: .any)["posterTransportControls"].firstMatch
        XCTAssertTrue(footer.exists && transport.exists, app.debugDescription)
        let lyricShot = XCTAttachment(screenshot: app.screenshot())
        lyricShot.name = "Readcc-reference-lyrics-physical"
        lyricShot.lifetime = .keepAlways
        add(lyricShot)
        func rect(_ value: CGRect) -> String {
            String(format: "x=%.1f y=%.1f width=%.1f height=%.1f",
                   value.minX, value.minY, value.width, value.height)
        }
        let lyricsNative = try XCTUnwrap(nativePlayback(app.staticTexts["codaUITest.nativePlayback"].firstMatch))
        let lyricsControls = try sharedPhoneControlFrames(app)
        func nativeJSON(_ state: [String: Any]) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: state, options: [.sortedKeys])
            return try XCTUnwrap(String(data: data, encoding: .utf8))
        }
        let report = "device=\(isPad ? "iPad" : "iPhone")\n" +
            "app=\(rect(app.frame))\ncoverPage=\(rect(coverFrame))\n" +
            "portraitArtwork=\(rect(artworkFrame))\nlyrics=\(rect(lyrics.frame))\n" +
            "sharedFooter=\(rect(footer.frame))\ntransport=\(rect(transport.frame))\n" +
            "coverControls=\(coverControls)\nlyricsControls=\(lyricsControls)\n" +
            "coverNative=\(try nativeJSON(coverNative))\nlyricsNative=\(try nativeJSON(lyricsNative))\n" +
            "frames=XCUIElement.frame at runtime; no source constants substituted"
        let geometry = XCTAttachment(string: report)
        geometry.name = "Readcc-reference-rendered-frame-report"
        geometry.lifetime = .keepAlways
        add(geometry)
        try assertNativeUnchanged(app, from: before)
        showCover(app)
        try assertNativeUnchanged(app, from: before)
    }

    func testScrolledLyricsDownwardDragDoesNotDismissOrBlockControls() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        let lyrics = lyricsSurface(app)
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5))
        lyrics.swipeUp()
        let start = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 5, dy: 150)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(lyrics.exists, "A downward drag while scrolled is a scroll, not dismissal.")
        XCTAssertTrue(playPauseButton(app).isHittable)
    }

    func testFullLyricsMoreMenuQueueActionOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5),
                      app.debugDescription)
        let more = playerSurface(app).buttons["immersiveMoreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(more.isHittable)
        more.tap()
        // Both idioms now route this actual menu action through onShowQueue.
        let queueAction = app.buttons.matching(
            NSPredicate(format: "label == %@", "播放列表")).firstMatch
        XCTAssertTrue(queueAction.waitForExistence(timeout: 5), app.debugDescription)
        queueAction.tap()
        XCTAssertTrue(app.descendants(matching: .any)["referenceQueueSheet"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    func testReferenceLyricsQueueButtonOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5),
                      app.debugDescription)
        let queue = lyricsQueueButton(app)
        XCTAssertTrue(queue.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(queue.isHittable)
        queue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["referenceQueueSheet"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    func testLocalPlaylistToolsStayPinnedAndAcceptCornerTaps() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        dismissPlayerFromCover(app)
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let favorites = app.buttons["coda.localLibrary.favorites"].firstMatch
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        favorites.tap()
        let identifiers = ["coda.localDetail.sort", "coda.localDetail.select", "coda.localDetail.codes"]
        let controls = identifiers.map { app.buttons[$0].firstMatch }
        for control in controls {
            XCTAssertTrue(control.waitForExistence(timeout: 10))
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        let positions = controls.map { $0.frame.minY }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
        start.press(forDuration: 0.08, thenDragTo: end)
        for (control, y) in zip(controls, positions) {
            XCTAssertEqual(control.frame.minY, y, accuracy: 1, "List swipes must not move the pinned tools.")
            XCTAssertTrue(control.isHittable)
        }
        let select = controls[1]
        select.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "完成"), object: select)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        XCTAssertTrue(app.textFields["coda.localDetail.search"].firstMatch.isHittable)
        try nativeLocalBack(app).tap()
        XCTAssertTrue(waitUntilAbsent(localDetailMarker(app)))
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
    }

    func testLocalFavoritesNativeEdgeReturnStaysResponsiveAfterRepeatedReentry() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        dismissPlayerFromCover(app)
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let favorites = app.buttons["coda.localLibrary.favorites"].firstMatch
        let detail = localDetailMarker(app)
        var initialRowCount: Int?
        for iteration in 0..<5 {
            XCTAssertTrue(favorites.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(favorites.isHittable)
            favorites.tap()
            XCTAssertTrue(detail.waitForExistence(timeout: 10), "Reentry \(iteration) must actually push a responsive page")
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "coda.localDetail.song.")).count
            if let initialRowCount { XCTAssertEqual(rows, initialRowCount) }
            else { initialRowCount = rows }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.55))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
            // UIKit's real left-edge-to-right pop, NOT the removed full-page left swipe.
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
            XCTAssertTrue(waitUntilAbsent(detail), "Native return \(iteration) must settle")
            XCTAssertTrue(favorites.waitForExistence(timeout: 10))
            // Repeat the edge swipe at the root before another lifecycle refresh;
            // then demand an observable action, not just a cached exists flag.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
            let settings = app.buttons["codaLibrary.settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            let done = app.buttons["完成"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5), "Root must still accept taps after repeated edge swipes")
            done.tap()
            XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        }
    }

    private func localDetailMarker(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["coda.localDetail.fixedControls"].firstMatch
    }

    private func nativeLocalBack(_ app: XCUIApplication) throws -> XCUIElement {
        let detail = localDetailMarker(app)
        XCTAssertTrue(detail.waitForExistence(timeout: 5), app.debugDescription)
        let frame = detail.frame
        // Resolve the visible bar immediately above THIS detail column, not
        // another retained tab's bar or the sidebar's first button.
        let bars = app.navigationBars.allElementsBoundByIndex.filter { bar in
            let rect = bar.frame
            return bar.exists && bar.isHittable && rect.width > 0
                && abs(rect.midX - frame.midX) < frame.width * 0.25
                && rect.maxY <= frame.minY + 2
                && frame.minY - rect.maxY < max(CGFloat(64), rect.height)
        }
        let bar = try XCTUnwrap(bars.count == 1 ? bars.first : nil,
                               "Exactly one visible navigation bar must belong to the local detail")
        // Local native chrome has no leading toolbar items; its only leading
        // button must be UIKit's Back. Fail rather than tap an unrelated button.
        let leading = bar.buttons.allElementsBoundByIndex.filter { button in
            button.exists && button.isHittable && button.frame.midX < bar.frame.midX
        }
        return try XCTUnwrap(leading.count == 1 ? leading.first : nil,
                             "The local detail must expose exactly one native leading Back button")
    }

    private func assertLibraryRootResponds(_ app: XCUIApplication) {
        XCTAssertTrue(waitUntilAbsent(localDetailMarker(app)), "Must be the real root, not a retained detail")
        let settings = app.buttons["codaLibrary.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        let done = app.buttons["完成"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The root must actually open Settings")
        done.tap()
        XCTAssertTrue(waitUntilAbsent(done), "Settings must actually close")
        XCTAssertTrue(app.buttons["coda.localLibrary.favorites"].firstMatch.waitForExistence(timeout: 5))
    }

    func testLocalFavoritesCancelledNativeReturnThenTapBackKeepsRootInteractive() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        dismissPlayerFromCover(app)
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        for _ in 0..<5 {
            let favorites = app.buttons["coda.localLibrary.favorites"].firstMatch
            XCTAssertTrue(favorites.waitForExistence(timeout: 5))
            favorites.tap()
            XCTAssertTrue(localDetailMarker(app).waitForExistence(timeout: 5))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.55))
            let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.55))
            // End slowly below the completion threshold; the detail must remain.
            start.press(forDuration: 0.08, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.5)
            let select = app.buttons["coda.localDetail.select"].firstMatch
            XCTAssertTrue(select.waitForExistence(timeout: 5))
            XCTAssertTrue(select.isHittable)
            select.tap()
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "完成"), object: select)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
                           "Cancelled navigation must still allow a real selection change")
            try nativeLocalBack(app).tap()
            assertLibraryRootResponds(app)
        }
    }

    func testPhoneMyTabReselectClosesLocalValueRouteAndCanReenter() throws {
        guard !isPad else { throw XCTSkip("Phone custom-tab reselection; iPad uses its sidebar and native-back cases") }
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        dismissPlayerFromCover(app)
        let library = app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        for _ in 0..<5 {
            let favorites = app.buttons["coda.localLibrary.favorites"].firstMatch
            XCTAssertTrue(favorites.waitForExistence(timeout: 5))
            favorites.tap()
            XCTAssertTrue(localDetailMarker(app).waitForExistence(timeout: 5))
            library.tap() // Clears exactly the SAME libraryPath that owns this push.
            assertLibraryRootResponds(app)
        }
    }

    private func visibleLyricRows(_ app: XCUIApplication) -> XCUIElementQuery {
        let prefix = "portraitSeekLyric-"
        return app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    private func nativePlayback(_ element: XCUIElement) -> [String: Any]? {
        guard element.exists, let value = element.value as? String,
              let data = value.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return decoded
    }

    private func assertLyricRowsMove(_ app: XCUIApplication, direction: CGFloat,
                                     hold: TimeInterval = 0.05, gutterX: CGFloat = 0.5) throws {
        let surface = lyricsSurface(app)
        let viewport = surface.frame.insetBy(dx: 4, dy: 20)
        // A row must really be inside the viewport. VStack's off-screen rows
        // can exist in accessibility even when the ScrollView never moves.
        let row = try XCTUnwrap(visibleLyricRows(app).allElementsBoundByIndex.first {
            let frame = $0.frame
            // Rows own the full width; only their center must be inside the
            // horizontal safe inset. Keep the whole row visible vertically.
            return $0.isHittable
                && viewport.contains(CGPoint(x: frame.midX, y: frame.midY))
                && frame.minY >= viewport.minY
                && frame.maxY <= viewport.maxY
                && abs(frame.midY - viewport.midY) < viewport.height * 0.3
        }, "A real, fully visible lyric row is required for a physical vertical drag.")
        let originalY = row.frame.midY
        let distance = min(CGFloat(144), surface.frame.height * 0.24)
        XCTAssertGreaterThan(distance, 28)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: gutterX, dy: 0.5))
        start.press(forDuration: hold,
                    thenDragTo: start.withOffset(CGVector(dx: 0, dy: direction * distance)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard row.exists else { return false }
            let delta = row.frame.midY - originalY
            return delta * direction > 0 && abs(delta) >= min(CGFloat(24), distance * 0.35)
        }, object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 1.5), .completed,
                       "The lyric content itself must move in the drag direction; page existence alone is insufficient.")
        XCTAssertTrue(surface.exists, "A vertical scroll must not change the lyric page.")
    }

    func testVerticalLyricDragsMoveRowsWithoutSeeking() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10))
        try assertLyricRowsMove(app, direction: -1)
        try assertNativeUnchanged(app, from: before)
        try assertLyricRowsMove(app, direction: 1)
        try assertNativeUnchanged(app, from: before)
    }

    func testCoverHasNoLyricsAndArtworkOpensFullLyrics() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        XCTAssertFalse(app.descendants(matching: .any)["portraitLyricsPreview"].exists,
                       "The cover page must not render the removed three-line preview.")
        XCTAssertEqual(visibleLyricRows(app).count, 0,
                       "No lyric rows should remain hidden behind cover-page controls.")
        let artwork = playerSurface(app).descendants(matching: .any)["portraitArtwork"].firstMatch
        XCTAssertTrue(artwork.isHittable)
        artwork.tap()
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 8))
        XCTAssertTrue(visibleLyricRows(app).firstMatch.waitForExistence(timeout: 8))
        try assertLyricRowsMove(app, direction: -1)
        try assertNativeUnchanged(app, from: before)
    }

    func testHeldLyricGutterDragsMoveRowsWithoutSeeking() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        showLyrics(app)
        // Include a stationary hold below the 0.5s long-press threshold, then
        // drag from both full-row gutters. Both must move the actual content.
        try assertLyricRowsMove(app, direction: -1, hold: 0.30, gutterX: 0.02)
        try assertNativeUnchanged(app, from: before)
        try assertLyricRowsMove(app, direction: 1, hold: 0.30, gutterX: 0.98)
        try assertNativeUnchanged(app, from: before)
        XCTAssertFalse(app.descendants(matching: .any)["portraitLyricActions"].exists)
    }

    func testLongPressOpensLyricsActionsWithoutSeeking() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        showLyrics(app)
        let viewport = lyricsSurface(app).frame.insetBy(dx: 0, dy: 20)
        let row = try XCTUnwrap(visibleLyricRows(app).allElementsBoundByIndex.first {
            $0.isHittable && viewport.contains($0.frame)
        })
        row.press(forDuration: 0.65)
        XCTAssertTrue(app.descendants(matching: .any)["portraitLyricActions"]
            .waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.buttons["portraitCopyLyric"].exists)
        // A modal can hide the DEBUG observer from accessibility. Close it
        // before checking the unchanged real native item/time, not a UI label.
        let done = app.buttons["完成"].firstMatch
        XCTAssertTrue(done.isHittable)
        done.tap()
        XCTAssertTrue(waitUntilAbsent(app.descendants(matching: .any)["portraitLyricActions"].firstMatch))
        try assertNativeUnchanged(app, from: before)
    }

    func testBrowseThenSingleTapSeeksTheRenderedNativeItem() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.5, dy: 0.5), browseFirst: true)
    }

    func testActualLyricLineTapSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.5, dy: 0.5))
    }

    func testLyricUpperLeftGutterSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.02, dy: 0.10))
    }

    func testLyricLowerRightGutterSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.98, dy: 0.90))
    }

    private func verifyLyricTap(normalizedPoint: CGVector, browseFirst: Bool = false) throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10), app.debugDescription)
        let transport = playPauseButton(app)
        XCTAssertTrue(transport.waitForExistence(timeout: 8), app.debugDescription)
        if transport.label == "暂停" {
            transport.tap()
            let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"), object: transport)
            XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 8), .completed,
                           "Pause the real player before choosing a lyric row so playback cannot advance into the target.")
        }
        let rows = visibleLyricRows(app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15),
                      "The authored local-WAV fixture must render lyric rows before capturing its current request identity.\n\(app.debugDescription)")
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        XCTAssertTrue(native.waitForExistence(timeout: 8), "The explicit DEBUG fixture must expose read-only native deck state.")
        let before = try XCTUnwrap(nativePlayback(native))
        let oldItem = try XCTUnwrap(before["item"] as? String)
        let oldRequest = try XCTUnwrap(before["request"] as? String)
        let oldGeneration = try XCTUnwrap(before["generation"] as? Int)
        let oldTime = try XCTUnwrap(before["time"] as? Double)
        let offset = try XCTUnwrap(before["offset"] as? Double)
        let duration = try XCTUnwrap(before["duration"] as? Double)
        XCTAssertFalse(oldItem.isEmpty)
        XCTAssertEqual(before["ready"] as? Bool, true)
        XCTAssertEqual(before["pending"] as? Bool, false)
        if browseFirst {
            try assertLyricRowsMove(app, direction: -1)
            // Check immediately, then issue a fresh single tap during the browse
            // hold. Scrolling alone must not move native audio time or identity.
            let afterScroll = try XCTUnwrap(nativePlayback(native))
            XCTAssertEqual(afterScroll["item"] as? String, oldItem)
            XCTAssertEqual(afterScroll["request"] as? String, oldRequest)
            XCTAssertEqual(afterScroll["generation"] as? Int, oldGeneration)
            XCTAssertEqual(afterScroll["ready"] as? Bool, true)
            XCTAssertEqual(afterScroll["pending"] as? Bool, false)
            XCTAssertEqual(try XCTUnwrap(afterScroll["time"] as? Double), oldTime, accuracy: 0.35)
        }
        let target = rows.allElementsBoundByIndex.first { row in
            guard row.isHittable,
                  lyricsSurface(app).frame.insetBy(dx: 0, dy: 8).contains(row.frame),
                  let index = row.identifier.split(separator: "-").last.flatMap({ Int($0) }) else { return false }
            let expected = Double(index * 3) - offset // authored fixture LRC, not a UI-selected time
            guard expected.isFinite, expected >= 0, expected < duration,
                  abs(expected - oldTime) > 1 else { return false }
            return (row.value as? String) != "当前歌词"
        }
        guard let target else {
            XCTFail("The real lyric fixture must expose a hittable, non-current line to seek.\n\(app.debugDescription)")
            return
        }
        let identifier = target.identifier
        let lineIndex = try XCTUnwrap(identifier.split(separator: "-").last.flatMap { Int($0) })
        let expectedTime = Double(lineIndex * 3) - offset
        let referenceScale = min(app.frame.width / 430, app.frame.height / 932)
        XCTAssertGreaterThan(referenceScale, 0)
        XCTAssertGreaterThanOrEqual(target.frame.height, 46 * referenceScale - 1,
                                    "The real reference row must retain its scaled 46pt full-row/gutter hit area.")
        XCTAssertGreaterThanOrEqual(target.frame.width, lyricsSurface(app).frame.width - 4,
                                    "Both side gutters must be part of the native lyric button.")
        target.coordinate(withNormalizedOffset: normalizedPoint).tap()

        let soughtRow = app.descendants(matching: .any)[identifier].firstMatch
        let active = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "当前歌词"),
            object: soughtRow)
        XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 12), .completed,
                       "A real lyric-row tap must seek playback until the tapped row becomes current.\n\(app.debugDescription)")
        let nativeSeek = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let observed = self.nativePlayback(native),
                  let time = observed["time"] as? Double else { return false }
            return observed["item"] as? String == oldItem
                && observed["request"] as? String == oldRequest
                && observed["generation"] as? Int == oldGeneration
                && observed["ready"] as? Bool == true
                && observed["pending"] as? Bool == false
                && abs(time - expectedTime) <= 0.35
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [nativeSeek], timeout: 12), .completed,
                       "Row highlighting alone is insufficient: the same native item must finish seeking to the authored timestamp.")
    }

    private func pauseNativePlayer(_ app: XCUIApplication) throws -> [String: Any] {
        let transport = playPauseButton(app)
        XCTAssertTrue(transport.waitForExistence(timeout: 8), app.debugDescription)
        if transport.label == "暂停" { transport.tap() }
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"), object: transport)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 8), .completed)
        let state = try XCTUnwrap(nativePlayback(app.staticTexts["codaUITest.nativePlayback"].firstMatch))
        XCTAssertEqual(state["ready"] as? Bool, true)
        XCTAssertEqual(state["pending"] as? Bool, false)
        XCTAssertFalse(try XCTUnwrap(state["item"] as? String).isEmpty)
        XCTAssertFalse(try XCTUnwrap(state["request"] as? String).isEmpty)
        _ = try XCTUnwrap(state["generation"] as? Int)
        XCTAssertTrue(try XCTUnwrap(state["time"] as? Double).isFinite)
        return state
    }

    private func assertNativeUnchanged(_ app: XCUIApplication, from before: [String: Any]) throws {
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        let time = try XCTUnwrap(before["time"] as? Double)
        let unexpected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let after = self.nativePlayback(native), let current = after["time"] as? Double else { return true }
            return after["item"] as? String != before["item"] as? String
                || after["request"] as? String != before["request"] as? String
                || after["generation"] as? Int != before["generation"] as? Int
                || after["pending"] as? Bool != false || after["ready"] as? Bool != true
                || abs(current - time) > 0.35
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [unexpected], timeout: 0.8), .timedOut,
                       "Gestures must not seek or replace the paused real native playback instance.")
    }

    private func sharedPhoneControlFrames(_ app: XCUIApplication) throws -> [String: CGRect] {
        let root = playerSurface(app)
        let shared = root.descendants(matching: .any)["portraitSharedPlaybackControls"].firstMatch
        XCTAssertTrue(shared.waitForExistence(timeout: 5), app.debugDescription)
        let transport = shared.descendants(matching: .any)["posterTransportControls"].firstMatch
        XCTAssertTrue(transport.exists)
        let queue = transport.buttons["portraitPlaybackQueueButton"].firstMatch
        let previous = transport.buttons.matching(NSPredicate(format: "label == %@", "上一首")).firstMatch
        let play = playPauseButton(app)
        let next = transport.buttons.matching(NSPredicate(format: "label == %@", "下一首")).firstMatch
        let repeatButton = transport.buttons["posterRepeatModeButton"].firstMatch
        XCTAssertEqual(repeatButton.label, "播放模式")
        let ordered = [repeatButton, previous, play, next, queue]
        XCTAssertEqual(transport.buttons.count, 5, "Reference-compatible mode/previous/play/next/queue transport has exactly five buttons.")
        XCTAssertEqual(root.buttons.matching(identifier: "portraitPlaybackQueueButton").count, 1)
        XCTAssertFalse(root.buttons.matching(NSPredicate(format: "label == %@", "随机播放")).firstMatch.exists)
        XCTAssertFalse(root.descendants(matching: .any)["referenceLyricsPlayPause"].firstMatch.exists)
        XCTAssertFalse(root.descendants(matching: .any)["referenceLyricsControls"].firstMatch.exists)
        for button in ordered {
            XCTAssertTrue(button.isHittable, button.debugDescription)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        for pair in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThan(pair.0.frame.midX, pair.1.frame.midX)
            XCTAssertEqual(pair.0.frame.midY, pair.1.frame.midY, accuracy: 1)
        }
        var result: [String: CGRect] = ["shared": shared.frame, "transport": transport.frame]
        for (name, element) in zip(["repeat", "previous", "play", "next", "queue"], ordered) { result[name] = element.frame }
        let retained: [(String, XCUIElement)] = [
            ("scrubber", shared.descendants(matching: .any)["nowPlayingProgress"].firstMatch),
            ("utility", shared.descendants(matching: .any)["changyishouUtilityControls"].firstMatch),
            ("comments", shared.buttons["changyishouCommentsButton"].firstMatch),
            ("airPlay", shared.buttons.matching(NSPredicate(format: "label == %@", "隔空播放")).firstMatch),
            ("download", shared.buttons["posterDownloadMenu"].firstMatch),
            ("favorite", shared.buttons["immersiveFavoriteButton"].firstMatch),
            ("more", root.buttons["immersiveMoreMenu"].firstMatch)]
        for (name, element) in retained {
            XCTAssertTrue(element.exists, "Retain \(name) on both pages.")
            XCTAssertTrue(element.isHittable, "Retain live \(name) hit target.")
            result[name] = element.frame
        }
        return result
    }

    func testIPhoneEitherSwipeDirectionFromEitherPageKeepsIdenticalControlsAndNativeTime() throws {
        // Both idioms use the same root and must exercise every direction pair.
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        let baseline = try sharedPhoneControlFrames(app)
        func assertSharedFrames() throws {
            let actual = try sharedPhoneControlFrames(app)
            XCTAssertEqual(Set(actual.keys), Set(baseline.keys))
            for key in baseline.keys {
                let lhs = try XCTUnwrap(baseline[key]), rhs = try XCTUnwrap(actual[key])
                XCTAssertEqual(lhs.minX, rhs.minX, accuracy: 1, key)
                XCTAssertEqual(lhs.minY, rhs.minY, accuracy: 1, key)
                XCTAssertEqual(lhs.width, rhs.width, accuracy: 1, key)
                XCTAssertEqual(lhs.height, rhs.height, accuracy: 1, key)
            }
        }
        // No recovery gesture: a failed transition must fail its own direction pair.
        for opening: CGFloat in [-108, 108] {
            for closing: CGFloat in [-108, 108] {
                XCTAssertTrue(poster.waitForExistence(timeout: 5), app.debugDescription)
                XCTAssertFalse(lyricsSurface(app).exists)
                upperSwipe(app, dx: opening, dy: 2)
                XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5),
                              "Opening dx=\(opening), closing dx=\(closing)\n\(app.debugDescription)")
                XCTAssertTrue(waitUntilAbsent(poster), "Opening swipe must remove the cover page.")
                try assertSharedFrames()
                try assertNativeUnchanged(app, from: before)
                upperSwipe(app, dx: closing, dy: 2)
                XCTAssertTrue(poster.waitForExistence(timeout: 5),
                              "Return dx=\(closing) after opening dx=\(opening)\n\(app.debugDescription)")
                XCTAssertTrue(waitUntilAbsent(lyricsSurface(app)), "Closing swipe must remove full lyrics.")
                try assertSharedFrames()
                try assertNativeUnchanged(app, from: before)
            }
        }
    }

    func testIPhoneSubthresholdDiagonalAndLyricScrollNeverSeekOrChangePage() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        for expanded in [false, true] {
            if expanded { showLyrics(app) } else if lyricsSurface(app).exists { showCover(app) }
            let surface = expanded ? lyricsSurface(app) : poster
            XCTAssertTrue(surface.waitForExistence(timeout: 5))
            for vector in [CGVector(dx: -40, dy: 0), CGVector(dx: 40, dy: 0),
                           CGVector(dx: 70, dy: 60), CGVector(dx: -70, dy: -60),
                           CGVector(dx: 0, dy: -100)] {
                let start = expanded
                    ? surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60))
                    : app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.118))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(vector),
                            withVelocity: .slow, thenHoldForDuration: 0.1)
                XCTAssertTrue(surface.exists, "Non-page drags must preserve the current page.")
                XCTAssertEqual(lyricsSurface(app).exists, expanded)
                try assertNativeUnchanged(app, from: before)
            }
        }
    }

    func testDraggingAnActualTimestampedRowNeverSeeks() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10))
        let before = try pauseNativePlayer(app)
        for vector in [CGVector(dx: 0, dy: -85), CGVector(dx: 40, dy: 0),
                       CGVector(dx: -40, dy: 0), CGVector(dx: 70, dy: 60)] {
            let row = try XCTUnwrap(visibleLyricRows(app).allElementsBoundByIndex.first { $0.isHittable })
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(vector),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
            XCTAssertTrue(lyricsSurface(app).exists, "A row drag is not a page toggle or a seek tap.")
            try assertNativeUnchanged(app, from: before)
        }
    }

    func testEveryAuthoredTimestampedLyricRowSingleTapSeeksNativeItem() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10))
        let before = try pauseNativePlayer(app)
        let item = try XCTUnwrap(before["item"] as? String)
        let request = try XCTUnwrap(before["request"] as? String)
        let generation = try XCTUnwrap(before["generation"] as? Int)
        let offset = try XCTUnwrap(before["offset"] as? Double)
        let duration = try XCTUnwrap(before["duration"] as? Double)
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        // The production DEBUG fixture authors exactly forty LRC rows at i * 3s.
        // Visit row 1 before row 0 so even the first authored timestamp must
        // move native time, rather than passing because playback already starts at zero.
        for index in [1, 0] + Array(2..<40) {
            let identifier = "portraitSeekLyric-" + String(index)
            let row = app.descendants(matching: .any)[identifier].firstMatch
            let viewport = lyricsSurface(app)
            let beforeScroll = try XCTUnwrap(nativePlayback(native))
            func fullyClickable(_ candidate: XCUIElement) -> Bool {
                guard candidate.exists, candidate.isHittable else { return false }
                let bounds = viewport.frame.intersection(app.frame).insetBy(dx: 0, dy: 8)
                let frame = candidate.frame
                return !bounds.isEmpty && frame.width > 0 && frame.height > 0
                    && bounds.contains(frame)
            }
            // Bound every attempt and never mistake an accessible off-screen row
            // (including VStack's eagerly exposed children) for a visible row.
            for _ in 0..<20 {
                if fullyClickable(row) { break }
                let bounds = viewport.frame.intersection(app.frame).insetBy(dx: 0, dy: 8)
                let direction: CGFloat
                if row.exists && row.frame.height > 0 && row.frame.minY < bounds.minY {
                    direction = 1
                } else if row.exists && row.frame.height > 0 && row.frame.maxY > bounds.maxY {
                    direction = -1
                } else {
                    let visibleIndices = visibleLyricRows(app).allElementsBoundByIndex
                        .filter { fullyClickable($0) }
                        .compactMap { Int($0.identifier.split(separator: "-").last ?? "") }
                        .sorted()
                    guard let first = visibleIndices.first, let last = visibleIndices.last else {
                        XCTFail("No fully clickable lyric rows in the real viewport while reaching \(identifier).")
                        return
                    }
                    if index < first { direction = 1 }
                    else if index > last { direction = -1 }
                    else {
                        XCTFail("\(identifier) lies within visible indices but is not fully clickable.")
                        return
                    }
                }
                let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                let distance = min(CGFloat(220), bounds.height * 0.45)
                XCTAssertGreaterThan(distance, 28)
                start.press(forDuration: 0.05,
                            thenDragTo: start.withOffset(CGVector(dx: 0, dy: direction * distance)),
                            withVelocity: .slow, thenHoldForDuration: 0.1)
                XCTAssertTrue(viewport.exists, "Reachability scrolling must retain the lyrics page.")
                try assertNativeUnchanged(app, from: beforeScroll)
            }
            guard fullyClickable(row) else {
                XCTFail("Every authored row must be fully clickable within 20 bidirectional drags: \(identifier)")
                return
            }
            try assertNativeUnchanged(app, from: beforeScroll)
            let expected = Double(index * 3) - offset
            XCTAssertGreaterThanOrEqual(expected, 0)
            XCTAssertLessThanOrEqual(expected, duration)
            row.tap() // Exactly one native tap; no double-tap or long-press acceptance.
            let completed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let state = self.nativePlayback(native), let time = state["time"] as? Double else { return false }
                return state["item"] as? String == item && state["request"] as? String == request
                    && state["generation"] as? Int == generation && state["ready"] as? Bool == true
                    && state["pending"] as? Bool == false && abs(time - expected) <= 0.35
            }, object: native)
            XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 12), .completed,
                           "\(identifier) must seek the actual native audio item to its authored time.")
            let current = XCTNSPredicateExpectation(predicate:
                NSPredicate(format: "value == %@", "当前歌词"), object: row)
            XCTAssertEqual(XCTWaiter.wait(for: [current], timeout: 5), .completed)
        }
    }

    private func openPlaylistEditor(_ app: XCUIApplication) {
        let more = playerSurface(app).buttons["immersiveMoreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(more.isHittable, app.debugDescription)
        more.tap()
        let add = app.buttons["posterAddToPlaylist"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(add.isHittable, app.debugDescription)
        add.tap()
        XCTAssertTrue(app.buttons["关闭添加歌单"].firstMatch
            .waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.textFields["搜索歌单"].firstMatch.exists, app.debugDescription)
    }

    private func waitUntilAbsent(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func closePlaylistEditor(_ app: XCUIApplication) {
        let close = app.buttons["关闭添加歌单"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(close.isHittable, app.debugDescription)
        close.tap()
        let panel = app.buttons["关闭添加歌单"].firstMatch
        XCTAssertTrue(waitUntilAbsent(panel), "The playlist editor must dismiss before it is reopened.")
    }

    private func cleanupCreatedPlaylist(_ app: XCUIApplication, named name: String) {
        closePlaylistEditor(app)
        guard playerSurface(app).exists else {
            XCTFail("The created playlist cannot be cleaned up because the real player was not dismissible.")
            return
        }
        dismissPlayerFromCover(app)
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        guard library.waitForExistence(timeout: 10), library.isHittable else {
            XCTFail("The real local-library route is required for test cleanup.")
            return
        }
        library.tap()
        XCTAssertTrue(app.navigationBars["我的"].waitForExistence(timeout: 10), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "coda.localLibrary.playlist.", name)).firstMatch
        for _ in 0..<6 {
            if row.exists && row.isHittable { break }
            app.swipeUp()
        }
        guard row.waitForExistence(timeout: 10), row.isHittable else {
            XCTFail("The newly created local playlist was not reachable for cleanup: \(name)")
            return
        }
        row.press(forDuration: 1.0)
        let delete = app.buttons["删除本机歌单"].firstMatch
        guard delete.waitForExistence(timeout: 8), delete.isHittable else {
            XCTFail("The local playlist context menu did not expose its delete action.")
            return
        }
        delete.tap()
        XCTAssertTrue(waitUntilAbsent(row), "The created local playlist must be deleted during test cleanup.")
    }

    func testCreateAndAddPlaylistThroughPresentedKeyboard() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        showLyrics(app)
        openPlaylistEditor(app)

        let create = app.buttons["新建歌单"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(create.isHittable, app.debugDescription)
        create.tap()
        let nameField = app.textFields["newPlaylistName"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8),
                      "The native software keyboard must actually be presented.")
        XCTAssertTrue(nameField.isHittable, app.debugDescription)
        let playlistName = "NativeAcceptance-\(UUID().uuidString.prefix(8))"
        defer { cleanupCreatedPlaylist(app, named: playlistName) }
        nameField.typeText(playlistName)
        XCTAssertEqual(nameField.value as? String, playlistName,
                       "Text must enter through the presented native keyboard.")

        let save = app.buttons["创建歌单并添加"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(save.isHittable, app.debugDescription)
        save.tap()

        let panel = app.buttons["关闭添加歌单"].firstMatch
        XCTAssertTrue(waitUntilAbsent(panel),
                      "The create action must dismiss the presented playlist editor before reopening it.")
        openPlaylistEditor(app)
        let search = app.textFields["搜索歌单"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(search.isHittable, app.debugDescription)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8),
                      "Reopen and search using the actual native keyboard.")
        search.typeText(playlistName)
        let added = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", playlistName)).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(added.value as? String, "已包含这首歌",
                       "The newly created local playlist must contain the current track after save.")
    }
}
