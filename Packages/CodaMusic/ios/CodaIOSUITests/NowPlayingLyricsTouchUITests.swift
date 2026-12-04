import XCTest
import UIKit

/// Native device/simulator acceptance. Uses the app's persisted real song/queue;
/// does not fabricate lyric text, issue network calls, or press seek controls.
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
        let poster = app.descendants(matching: .any)["changyishouCoverPage"].firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), app.debugDescription)
        return poster
    }

    func testPortraitReferenceControlsAndHorizontalRoundTrip() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        let edge = poster.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.52))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 104, dy: 5)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        let lyrics = app.scrollViews["portraitFullLyrics"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["changyishouExpandedPlayer"].exists)
        let transport = app.descendants(matching: .any)["posterTransportControls"].firstMatch
        XCTAssertTrue(transport.exists)
        XCTAssertEqual(transport.buttons.count, 5)
        XCTAssertTrue(app.buttons["iPadPlayPauseButton"].isHittable)
        XCTAssertTrue(app.buttons["portraitPlaybackQueueButton"].isHittable)
        XCTAssertTrue(app.buttons["posterDownloadMenu"].isHittable)
        XCTAssertTrue(app.buttons["immersiveFavoriteButton"].isHittable)
        XCTAssertTrue(app.buttons["immersiveMoreMenu"].isHittable)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Coda portrait full lyrics live controls"
        image.lifetime = .keepAlways
        add(image)
        let center = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: -108, dy: 4)),
                     withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Left swipe returns to the artwork page.")
    }

    func testDownwardIntentOnScrolledLyricsNeverDismissesOrHitsFooter() throws {
        let app = XCUIApplication()
        let poster = launchPlayer(app)
        poster.swipeRight()
        let lyrics = app.scrollViews["portraitFullLyrics"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5))
        lyrics.swipeUp()
        let start = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.28))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 5, dy: 150)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(lyrics.exists, "A downward drag while lyrics are scrolled is a scroll, not dismissal.")
        XCTAssertTrue(app.buttons["iPadPlayPauseButton"].isHittable,
                      "Lyrics gesture must leave live footer actions accessible.")
    }
}
