import XCTest
import UIKit

/// Readcc-host mirror of the Coda portrait-lyrics swipe UI regressions.
@MainActor
final class CodaNowPlayingLyricsTouchUITests: XCTestCase {
    private func launchPlayer(_ app: XCUIApplication) -> XCUIElement {
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        if !app.descendants(matching: .any)["portraitNowPlaying"].firstMatch.exists {
            let openerID = UIDevice.current.userInterfaceIdiom == .pad
                ? "iPadOpenNowPlaying" : "iPhoneOpenNowPlaying"
            let open = app.buttons[openerID].firstMatch
            XCTAssertTrue(open.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertFalse(open.label.localizedCaseInsensitiveContains("未在播放"),
                           "A real restored Coda track is required; this is not a green skip.")
            open.tap()
        }
        let poster = app.scrollViews["softMistArtworkPoster"].firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), app.debugDescription)
        return poster
    }

    func testPortraitLyricsSwipeRoundTripAndLiveControls() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        let edge = poster.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.52))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 104, dy: 5)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        let lyrics = app.scrollViews["portraitFullLyricsReadOnly"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["referenceLyricsPlayPause"].isHittable)
        XCTAssertTrue(app.buttons["referenceLyricsQueue"].isHittable)
        XCTAssertTrue(app.buttons["posterDownloadMenu"].isHittable)
        XCTAssertTrue(app.buttons["immersiveFavoriteButton"].isHittable)
        XCTAssertTrue(app.buttons["immersiveMoreMenu"].isHittable)
        add(XCTAttachment(screenshot: app.screenshot()))
        let center = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: -108, dy: 4)),
                     withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Left swipe returns to artwork.")
    }

    func testScrolledLyricsDownwardDragDoesNotDismissOrBlockControls() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        poster.swipeRight()
        let lyrics = app.scrollViews["portraitFullLyricsReadOnly"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5))
        lyrics.swipeUp()
        let start = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 5, dy: 150)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(lyrics.exists, "A downward drag while scrolled is a scroll, not dismissal.")
        XCTAssertTrue(app.buttons["referenceLyricsPlayPause"].isHittable)
    }

    func testFullLyricsMoreMenuQueueActionOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        poster.swipeRight()
        XCTAssertTrue(app.scrollViews["portraitFullLyricsReadOnly"].waitForExistence(timeout: 5),
                      app.debugDescription)
        let more = app.buttons["immersiveMoreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        more.tap()
        let queueAction = app.buttons.matching(
            NSPredicate(format: "label == %@", "播放列表")).firstMatch
        XCTAssertTrue(queueAction.waitForExistence(timeout: 5), app.debugDescription)
        queueAction.tap()
        XCTAssertTrue(app.descendants(matching: .any)["inlinePlaybackQueue"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    func testReferenceLyricsQueueButtonOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        poster.swipeRight()
        XCTAssertTrue(app.scrollViews["portraitFullLyricsReadOnly"].waitForExistence(timeout: 5),
                      app.debugDescription)
        let queue = app.buttons["referenceLyricsQueue"].firstMatch
        XCTAssertTrue(queue.isHittable)
        queue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["inlinePlaybackQueue"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }
}
